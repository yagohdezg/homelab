"""Per-user Gmail MCP server for LibreChat, as an OAuth 2.1 server.

LibreChat connects to ``/mcp`` and, with no token, receives a ``401`` carrying
resource metadata. It then discovers this server as the authorization server,
dynamically registers a client, and opens ``/authorize`` in the user's browser.
There the user signs in to Google; we keep that user's Google refresh token and
issue our own OAuth tokens back to LibreChat. Every tool call arrives with
``Authorization: Bearer <our access token>``, which we map back to the linked
Google account. Each user links their own mailbox — there is no shared account.

Scopes are limited to ``gmail.readonly`` and ``gmail.compose``. The compose
scope is what permits sending (including attachments), so no extra scope is
requested. There is deliberately no modify or delete.

Attachments are supplied as inline base64. LibreChat does not forward
chat-attached files to MCP tools, so the bytes have to reach the server
explicitly, and the model must never inline large files.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import secrets
import sqlite3
import time
from contextlib import closing
from email.message import EmailMessage
from urllib.parse import urlencode

import anyio
import requests
import uvicorn
from fastmcp import FastMCP
from fastmcp.server.dependencies import get_http_request
from google.auth.transport.requests import Request as GoogleAuthRequest
from google.oauth2.credentials import Credentials
from googleapiclient.discovery import build
from pydantic import BaseModel
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.requests import Request
from starlette.responses import HTMLResponse, JSONResponse, RedirectResponse

GOOGLE_CLIENT_ID = os.environ["GMAIL_MCP_CLIENT_ID"]
GOOGLE_CLIENT_SECRET = os.environ["GMAIL_MCP_CLIENT_SECRET"]
PUBLIC_URL = os.environ.get("GMAIL_MCP_PUBLIC_URL", "http://localhost:8787").rstrip("/")
DB_PATH = os.environ.get("GMAIL_MCP_DB", "/data/gmail-mcp.db")
PORT = int(os.environ.get("PORT", "8787"))

GOOGLE_AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
GOOGLE_TOKEN_URL = "https://oauth2.googleapis.com/token"
GOOGLE_USERINFO_URL = "https://openidconnect.googleapis.com/v1/userinfo"
GMAIL_SCOPES = [
    "https://www.googleapis.com/auth/gmail.readonly",
    "https://www.googleapis.com/auth/gmail.compose",
]
GOOGLE_REDIRECT_URI = f"{PUBLIC_URL}/oauth/callback"

OAUTH_SCOPE = "gmail"
TXN_TTL = 900
AUTH_CODE_TTL = 300
ACCESS_TOKEN_TTL = 3600
REFRESH_TOKEN_TTL = 30 * 24 * 3600
MCP_PATH = "/mcp"

# Gmail caps a message at 25 MB; leave room for base64 expansion.
MAX_ATTACHMENT_BYTES = 18 * 1024 * 1024

mcp = FastMCP("gmail")


# --- storage ---------------------------------------------------------------


def _connect() -> sqlite3.Connection:
    conn = sqlite3.connect(DB_PATH, timeout=10)
    conn.row_factory = sqlite3.Row
    return conn


def init_db() -> None:
    os.makedirs(os.path.dirname(DB_PATH) or ".", exist_ok=True)
    with closing(_connect()) as conn:
        conn.executescript(
            """
            CREATE TABLE IF NOT EXISTS clients (
                client_id     TEXT PRIMARY KEY,
                client_secret TEXT,
                redirect_uris TEXT NOT NULL,
                created_at    REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS txns (
                txn_id     TEXT PRIMARY KEY,
                payload    TEXT NOT NULL,
                created_at REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS links (
                link_id       TEXT PRIMARY KEY,
                email         TEXT,
                refresh_token TEXT NOT NULL,
                created_at    REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS codes (
                token_hash     TEXT PRIMARY KEY,
                link_id        TEXT NOT NULL,
                client_id      TEXT NOT NULL,
                redirect_uri   TEXT NOT NULL,
                code_challenge TEXT NOT NULL,
                scope          TEXT NOT NULL,
                expires_at     REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS access_tokens (
                token_hash TEXT PRIMARY KEY,
                link_id    TEXT NOT NULL,
                client_id  TEXT NOT NULL,
                scope      TEXT NOT NULL,
                expires_at REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS refresh_tokens (
                token_hash TEXT PRIMARY KEY,
                link_id    TEXT NOT NULL,
                client_id  TEXT NOT NULL,
                scope      TEXT NOT NULL,
                expires_at REAL NOT NULL
            );
            """
        )
        conn.commit()


def _hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def save_client(client_id: str, client_secret: str, redirect_uris: list[str]) -> None:
    with closing(_connect()) as conn:
        conn.execute(
            "INSERT INTO clients (client_id, client_secret, redirect_uris, created_at) VALUES (?, ?, ?, ?)",
            (client_id, client_secret, json.dumps(redirect_uris), time.time()),
        )
        conn.commit()


def get_client(client_id: str) -> dict | None:
    with closing(_connect()) as conn:
        row = conn.execute("SELECT * FROM clients WHERE client_id = ?", (client_id,)).fetchone()
    if row is None:
        return None
    return {
        "client_id": row["client_id"],
        "client_secret": row["client_secret"],
        "redirect_uris": json.loads(row["redirect_uris"]),
    }


def save_txn(txn_id: str, payload: dict) -> None:
    with closing(_connect()) as conn:
        conn.execute(
            "INSERT INTO txns (txn_id, payload, created_at) VALUES (?, ?, ?)",
            (txn_id, json.dumps(payload), time.time()),
        )
        conn.commit()


def consume_txn(txn_id: str) -> dict | None:
    if not txn_id:
        return None
    with closing(_connect()) as conn:
        row = conn.execute("SELECT payload, created_at FROM txns WHERE txn_id = ?", (txn_id,)).fetchone()
        conn.execute("DELETE FROM txns WHERE txn_id = ?", (txn_id,))
        conn.commit()
    if row is None or time.time() - row["created_at"] > TXN_TTL:
        return None
    return json.loads(row["payload"])


def create_link(email: str | None, refresh_token: str) -> str:
    link_id = secrets.token_urlsafe(24)
    with closing(_connect()) as conn:
        conn.execute(
            "INSERT INTO links (link_id, email, refresh_token, created_at) VALUES (?, ?, ?, ?)",
            (link_id, email, refresh_token, time.time()),
        )
        conn.commit()
    return link_id


def get_link(link_id: str) -> dict | None:
    with closing(_connect()) as conn:
        row = conn.execute("SELECT email, refresh_token FROM links WHERE link_id = ?", (link_id,)).fetchone()
    return dict(row) if row else None


def save_code(code: str, link_id: str, client_id: str, redirect_uri: str, code_challenge: str, scope: str) -> None:
    with closing(_connect()) as conn:
        conn.execute(
            """INSERT INTO codes (token_hash, link_id, client_id, redirect_uri, code_challenge, scope, expires_at)
               VALUES (?, ?, ?, ?, ?, ?, ?)""",
            (_hash(code), link_id, client_id, redirect_uri, code_challenge, scope, time.time() + AUTH_CODE_TTL),
        )
        conn.commit()


def consume_code(code: str) -> dict | None:
    if not code:
        return None
    with closing(_connect()) as conn:
        row = conn.execute("SELECT * FROM codes WHERE token_hash = ?", (_hash(code),)).fetchone()
        conn.execute("DELETE FROM codes WHERE token_hash = ?", (_hash(code),))
        conn.commit()
    if row is None or row["expires_at"] < time.time():
        return None
    return dict(row)


def save_access_token(token: str, link_id: str, client_id: str, scope: str) -> None:
    with closing(_connect()) as conn:
        conn.execute(
            "INSERT INTO access_tokens (token_hash, link_id, client_id, scope, expires_at) VALUES (?, ?, ?, ?, ?)",
            (_hash(token), link_id, client_id, scope, time.time() + ACCESS_TOKEN_TTL),
        )
        conn.commit()


def get_access_token(token: str) -> dict | None:
    if not token:
        return None
    with closing(_connect()) as conn:
        row = conn.execute("SELECT * FROM access_tokens WHERE token_hash = ?", (_hash(token),)).fetchone()
    if row is None or row["expires_at"] < time.time():
        return None
    return dict(row)


def save_refresh_token(token: str, link_id: str, client_id: str, scope: str) -> None:
    with closing(_connect()) as conn:
        conn.execute(
            "INSERT INTO refresh_tokens (token_hash, link_id, client_id, scope, expires_at) VALUES (?, ?, ?, ?, ?)",
            (_hash(token), link_id, client_id, scope, time.time() + REFRESH_TOKEN_TTL),
        )
        conn.commit()


def get_refresh_token(token: str) -> dict | None:
    if not token:
        return None
    with closing(_connect()) as conn:
        row = conn.execute("SELECT * FROM refresh_tokens WHERE token_hash = ?", (_hash(token),)).fetchone()
    if row is None or row["expires_at"] < time.time():
        return None
    return dict(row)


# --- request helpers -------------------------------------------------------


def _base_url(request: Request) -> str:
    return str(request.base_url).rstrip("/")


def _bearer(request: Request) -> str | None:
    header = request.headers.get("authorization", "")
    if header.lower().startswith("bearer "):
        return header[7:].strip()
    return None


def _caller_link_id() -> str:
    request = get_http_request()
    token = _bearer(request)
    row = get_access_token(token) if token else None
    if row is None:
        raise ValueError(
            "Not authenticated. Connect the Gmail integration from the MCP settings "
            "panel, then retry."
        )
    return row["link_id"]


def _pkce_ok(verifier: str, challenge: str) -> bool:
    if not verifier or not challenge:
        return False
    digest = hashlib.sha256(verifier.encode()).digest()
    expected = base64.urlsafe_b64encode(digest).rstrip(b"=").decode()
    return hmac.compare_digest(expected, challenge)


class BearerAuthMiddleware(BaseHTTPMiddleware):
    """Reject unauthenticated requests to the MCP endpoint with a 401 challenge."""

    async def dispatch(self, request: Request, call_next):
        if request.url.path.rstrip("/") == MCP_PATH:
            token = _bearer(request)
            if token is None or get_access_token(token) is None:
                base = _base_url(request)
                challenge = (
                    'Bearer error="invalid_token", '
                    'error_description="Authentication required", '
                    f'resource_metadata="{base}/.well-known/oauth-protected-resource"'
                )
                return JSONResponse(
                    {"error": "invalid_token", "error_description": "Authentication required"},
                    status_code=401,
                    headers={"WWW-Authenticate": challenge},
                )
        return await call_next(request)


# --- Gmail helpers ---------------------------------------------------------


def _credentials(link_id: str) -> Credentials:
    link = get_link(link_id)
    if link is None:
        raise ValueError("This Gmail account is no longer linked. Reconnect it.")
    creds = Credentials(
        token=None,
        refresh_token=link["refresh_token"],
        token_uri=GOOGLE_TOKEN_URL,
        client_id=GOOGLE_CLIENT_ID,
        client_secret=GOOGLE_CLIENT_SECRET,
        scopes=GMAIL_SCOPES,
    )
    creds.refresh(GoogleAuthRequest())
    return creds


def _gmail(link_id: str):
    return build("gmail", "v1", credentials=_credentials(link_id), cache_discovery=False)


def _decode(data: str) -> str:
    return base64.urlsafe_b64decode(data + "=" * (-len(data) % 4)).decode("utf-8", "replace")


def _headers(payload: dict) -> dict[str, str]:
    return {h["name"]: h["value"] for h in payload.get("headers", [])}


def _body_text(payload: dict) -> str:
    if payload.get("body", {}).get("data"):
        return _decode(payload["body"]["data"])
    parts = payload.get("parts") or []
    for part in parts:
        if part.get("mimeType") == "text/plain" and part.get("body", {}).get("data"):
            return _decode(part["body"]["data"])
    for part in parts:
        text = _body_text(part)
        if text:
            return text
    return ""


def _message_line(service, message_id: str) -> str:
    msg = (
        service.users()
        .messages()
        .get(
            userId="me",
            id=message_id,
            format="metadata",
            metadataHeaders=["From", "To", "Subject", "Date"],
        )
        .execute()
    )
    h = _headers(msg.get("payload", {}))
    return (
        f"- id={message_id} | {h.get('Date', '')} | {h.get('From', '')} | "
        f"{h.get('Subject', '')}"
    )


def _status(link_id: str) -> str:
    link = get_link(link_id)
    if link is None:
        return "Gmail is not linked. Reconnect the integration."
    return f"Gmail is connected as {link['email'] or 'the linked account'}."


def _search(link_id: str, query: str, max_results: int) -> str:
    service = _gmail(link_id)
    limit = max(1, min(int(max_results), 50))
    resp = service.users().messages().list(userId="me", q=query, maxResults=limit).execute()
    ids = [m["id"] for m in resp.get("messages", [])]
    if not ids:
        return "No messages matched that query."
    return "\n".join(_message_line(service, mid) for mid in ids)


def _get_message(link_id: str, message_id: str) -> str:
    message = (
        _gmail(link_id).users().messages().get(userId="me", id=message_id, format="full").execute()
    )
    payload = message.get("payload", {})
    h = _headers(payload)
    return (
        f"From: {h.get('From', '')}\n"
        f"To: {h.get('To', '')}\n"
        f"Subject: {h.get('Subject', '')}\n"
        f"Date: {h.get('Date', '')}\n\n"
        f"{_body_text(payload)}"
    )


def _get_thread(link_id: str, thread_id: str) -> str:
    thread = (
        _gmail(link_id).users().threads().get(userId="me", id=thread_id, format="full").execute()
    )
    blocks = []
    for message in thread.get("messages", []):
        payload = message.get("payload", {})
        h = _headers(payload)
        blocks.append(
            f"From: {h.get('From', '')}\n"
            f"Date: {h.get('Date', '')}\n"
            f"Subject: {h.get('Subject', '')}\n\n"
            f"{_body_text(payload)}"
        )
    return "\n\n---\n\n".join(blocks) if blocks else "Empty thread."


class Attachment(BaseModel):
    """An email attachment, supplied as inline base64."""

    content_base64: str | None = None
    filename: str | None = None
    content_type: str | None = None


def _resolve_attachments(
    attachments: list[Attachment] | None,
) -> list[tuple[str, str, bytes]]:
    resolved: list[tuple[str, str, bytes]] = []
    total = 0
    for item in attachments or []:
        if item.content_base64:
            try:
                data = base64.b64decode(item.content_base64, validate=True)
            except ValueError as exc:
                raise ValueError("attachment content_base64 is not valid base64") from exc
            filename = item.filename or "attachment"
            content_type = item.content_type or "application/octet-stream"
        else:
            raise ValueError("each attachment needs 'content_base64'")
        if item.filename:
            filename = item.filename
        if item.content_type:
            content_type = item.content_type
        total += len(data)
        if total > MAX_ATTACHMENT_BYTES:
            raise ValueError("attachments exceed the size limit")
        resolved.append((filename, content_type, data))
    return resolved


def _build_message(
    to: list[str],
    subject: str,
    body: str,
    cc: list[str] | None,
    bcc: list[str] | None,
    attachments: list[tuple[str, str, bytes]] | None = None,
) -> str:
    message = EmailMessage()
    message["To"] = ", ".join(to)
    message["Subject"] = subject
    if cc:
        message["Cc"] = ", ".join(cc)
    if bcc:
        message["Bcc"] = ", ".join(bcc)
    message.set_content(body)
    for filename, content_type, data in attachments or []:
        maintype, _, subtype = content_type.partition("/")
        if not maintype or not subtype:
            maintype, subtype = "application", "octet-stream"
        message.add_attachment(data, maintype=maintype, subtype=subtype, filename=filename)
    return base64.urlsafe_b64encode(message.as_bytes()).decode()


def _create_draft(
    link_id: str,
    to: list[str],
    subject: str,
    body: str,
    cc: list[str] | None,
    bcc: list[str] | None,
    attachments: list[Attachment] | None,
) -> str:
    raw = _build_message(to, subject, body, cc, bcc, _resolve_attachments(attachments))
    draft = (
        _gmail(link_id)
        .users()
        .drafts()
        .create(userId="me", body={"message": {"raw": raw}})
        .execute()
    )
    return (
        f"Draft created (id={draft.get('id', '?')}). It is not sent; review and send "
        "it in Gmail."
    )


def _send(
    link_id: str,
    to: list[str],
    subject: str,
    body: str,
    cc: list[str] | None,
    bcc: list[str] | None,
    attachments: list[Attachment] | None,
) -> str:
    resolved = _resolve_attachments(attachments)
    raw = _build_message(to, subject, body, cc, bcc, resolved)
    sent = _gmail(link_id).users().messages().send(userId="me", body={"raw": raw}).execute()
    extra = f" with {len(resolved)} attachment(s)" if resolved else ""
    return f"Email sent to {', '.join(to)}{extra} (id={sent.get('id', '?')})."


def _list_labels(link_id: str) -> str:
    resp = _gmail(link_id).users().labels().list(userId="me").execute()
    labels = resp.get("labels", [])
    if not labels:
        return "No labels."
    return "\n".join(f"- {label['name']} (id={label['id']})" for label in labels)


async def _run(func, *args) -> str:
    try:
        return await anyio.to_thread.run_sync(func, *args)
    except Exception as exc:  # noqa: BLE001 - surfaced to the model as text
        return f"Error: {exc}"


# --- tools -----------------------------------------------------------------


@mcp.tool()
async def gmail_status() -> str:
    """Report whether the caller's Gmail account is linked and which address."""
    link_id = _caller_link_id()
    return await _run(_status, link_id)


@mcp.tool()
async def gmail_search(query: str, max_results: int = 10) -> str:
    """Search the caller's mailbox with Gmail query syntax.

    Examples: "from:alice@example.com", "is:unread", "has:attachment after:2024/01/01".
    """
    link_id = _caller_link_id()
    return await _run(_search, link_id, query, max_results)


@mcp.tool()
async def gmail_get_message(message_id: str) -> str:
    """Fetch one message by id, including headers and plain-text body."""
    link_id = _caller_link_id()
    return await _run(_get_message, link_id, message_id)


@mcp.tool()
async def gmail_get_thread(thread_id: str) -> str:
    """Fetch every message in a thread by thread id."""
    link_id = _caller_link_id()
    return await _run(_get_thread, link_id, thread_id)


@mcp.tool()
async def gmail_create_draft(
    to: list[str],
    subject: str,
    body: str,
    cc: list[str] | None = None,
    bcc: list[str] | None = None,
    attachments: list[Attachment] | None = None,
) -> str:
    """Create a draft (never sends). The user reviews and sends it in Gmail.

    Attachments are supplied as "content_base64"; "filename" and "content_type"
    are optional overrides.
    """
    link_id = _caller_link_id()
    return await _run(_create_draft, link_id, to, subject, body, cc, bcc, attachments)


@mcp.tool()
async def gmail_send(
    to: list[str],
    subject: str,
    body: str,
    cc: list[str] | None = None,
    bcc: list[str] | None = None,
    attachments: list[Attachment] | None = None,
) -> str:
    """Send an email immediately from the caller's mailbox.

    Only call this when the user has explicitly asked to send. To let the user
    review first, use gmail_create_draft instead. Attachments are supplied as
    "content_base64"; "filename" and "content_type" are optional overrides.
    """
    link_id = _caller_link_id()
    return await _run(_send, link_id, to, subject, body, cc, bcc, attachments)


@mcp.tool()
async def gmail_list_labels() -> str:
    """List the labels in the caller's mailbox."""
    link_id = _caller_link_id()
    return await _run(_list_labels, link_id)


# --- OAuth: metadata, registration, authorization, token -------------------


@mcp.custom_route("/healthz", methods=["GET"])
async def healthz(_request: Request) -> JSONResponse:
    return JSONResponse({"ok": True})


@mcp.custom_route("/.well-known/oauth-protected-resource", methods=["GET"])
async def protected_resource_metadata(request: Request) -> JSONResponse:
    base = _base_url(request)
    return JSONResponse(
        {
            "resource": f"{base}{MCP_PATH}",
            "authorization_servers": [base],
            "scopes_supported": [OAUTH_SCOPE],
            "bearer_methods_supported": ["header"],
        }
    )


@mcp.custom_route("/.well-known/oauth-authorization-server", methods=["GET"])
async def authorization_server_metadata(request: Request) -> JSONResponse:
    base = _base_url(request)
    return JSONResponse(
        {
            "issuer": base,
            "authorization_endpoint": f"{PUBLIC_URL}/authorize",
            "token_endpoint": f"{base}/token",
            "registration_endpoint": f"{base}/register",
            "scopes_supported": [OAUTH_SCOPE],
            "response_types_supported": ["code"],
            "grant_types_supported": ["authorization_code", "refresh_token"],
            "token_endpoint_auth_methods_supported": ["client_secret_basic", "client_secret_post"],
            "code_challenge_methods_supported": ["S256"],
        }
    )


@mcp.custom_route("/register", methods=["POST"])
async def register(request: Request) -> JSONResponse:
    try:
        data = await request.json()
    except Exception:
        return JSONResponse({"error": "invalid_client_metadata"}, status_code=400)
    redirect_uris = data.get("redirect_uris")
    if not isinstance(redirect_uris, list) or not all(isinstance(u, str) for u in redirect_uris):
        return JSONResponse({"error": "invalid_redirect_uri"}, status_code=400)
    client_id = "gmail-mcp-" + secrets.token_hex(8)
    client_secret = secrets.token_urlsafe(32)
    save_client(client_id, client_secret, redirect_uris)
    return JSONResponse(
        {
            "client_id": client_id,
            "client_secret": client_secret,
            "client_id_issued_at": int(time.time()),
            "redirect_uris": redirect_uris,
            "token_endpoint_auth_method": "client_secret_post",
            "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"],
        }
    )


def _redirect_error(redirect_uri: str, state: str, error: str) -> RedirectResponse:
    sep = "&" if "?" in redirect_uri else "?"
    return RedirectResponse(
        f"{redirect_uri}{sep}{urlencode({'error': error, 'state': state})}", status_code=302
    )


@mcp.custom_route("/authorize", methods=["GET"])
async def authorize(request: Request) -> HTMLResponse | RedirectResponse:
    q = request.query_params
    client = get_client(q.get("client_id") or "")
    redirect_uri = q.get("redirect_uri") or ""
    state = q.get("state") or ""
    if client is None or redirect_uri not in client["redirect_uris"]:
        return HTMLResponse("Unknown client or unregistered redirect_uri.", status_code=400)
    if q.get("response_type") != "code" or not q.get("code_challenge"):
        return _redirect_error(redirect_uri, state, "invalid_request")
    if q.get("code_challenge_method", "S256") != "S256":
        return _redirect_error(redirect_uri, state, "invalid_request")

    txn_id = secrets.token_urlsafe(24)
    save_txn(
        txn_id,
        {
            "client_id": client["client_id"],
            "redirect_uri": redirect_uri,
            "code_challenge": q["code_challenge"],
            "scope": q.get("scope") or OAUTH_SCOPE,
            "state": state,
        },
    )
    google_params = {
        "client_id": GOOGLE_CLIENT_ID,
        "redirect_uri": GOOGLE_REDIRECT_URI,
        "response_type": "code",
        "scope": " ".join(GMAIL_SCOPES),
        "access_type": "offline",
        "prompt": "consent",
        "include_granted_scopes": "true",
        "state": txn_id,
    }
    return RedirectResponse(f"{GOOGLE_AUTH_URL}?{urlencode(google_params)}", status_code=302)


@mcp.custom_route("/oauth/callback", methods=["GET"])
async def google_callback(request: Request) -> HTMLResponse | RedirectResponse:
    q = request.query_params
    if q.get("error"):
        return HTMLResponse(f"Google returned an error: {q.get('error')}", status_code=400)

    txn = consume_txn(q.get("state") or "")
    if txn is None:
        return HTMLResponse("Unknown or expired authorization session. Start again.", status_code=400)

    code = q.get("code")
    if not code:
        return HTMLResponse("Missing authorization code from Google.", status_code=400)

    token_resp = requests.post(
        GOOGLE_TOKEN_URL,
        data={
            "code": code,
            "client_id": GOOGLE_CLIENT_ID,
            "client_secret": GOOGLE_CLIENT_SECRET,
            "redirect_uri": GOOGLE_REDIRECT_URI,
            "grant_type": "authorization_code",
        },
        timeout=30,
    )
    if not token_resp.ok:
        return HTMLResponse(
            f"Google token exchange failed (HTTP {token_resp.status_code}).", status_code=502
        )

    tokens = token_resp.json()
    refresh_token = tokens.get("refresh_token")
    if not refresh_token:
        return HTMLResponse(
            "Google did not return a refresh token. Revoke this app's access at "
            "https://myaccount.google.com/permissions and try again.",
            status_code=400,
        )

    email = None
    access_token = tokens.get("access_token")
    if access_token:
        userinfo = requests.get(
            GOOGLE_USERINFO_URL,
            headers={"Authorization": f"Bearer {access_token}"},
            timeout=30,
        )
        if userinfo.ok:
            email = userinfo.json().get("email")

    link_id = create_link(email, refresh_token)
    auth_code = secrets.token_urlsafe(32)
    save_code(auth_code, link_id, txn["client_id"], txn["redirect_uri"], txn["code_challenge"], txn["scope"])

    sep = "&" if "?" in txn["redirect_uri"] else "?"
    return RedirectResponse(
        f"{txn['redirect_uri']}{sep}{urlencode({'code': auth_code, 'state': txn['state']})}",
        status_code=302,
    )


async def _client_auth(request: Request, form) -> tuple[str, str]:
    header = request.headers.get("authorization", "")
    if header.lower().startswith("basic "):
        try:
            decoded = base64.b64decode(header[6:]).decode()
        except Exception:
            return "", ""
        client_id, _, client_secret = decoded.partition(":")
        return client_id, client_secret
    return form.get("client_id") or "", form.get("client_secret") or ""


def _issue_tokens(link_id: str, client_id: str, scope: str) -> JSONResponse:
    access_token = secrets.token_urlsafe(32)
    refresh_token = secrets.token_urlsafe(32)
    save_access_token(access_token, link_id, client_id, scope)
    save_refresh_token(refresh_token, link_id, client_id, scope)
    return JSONResponse(
        {
            "access_token": access_token,
            "token_type": "Bearer",
            "expires_in": ACCESS_TOKEN_TTL,
            "refresh_token": refresh_token,
            "scope": scope,
        }
    )


@mcp.custom_route("/token", methods=["POST"])
async def token(request: Request) -> JSONResponse:
    form = await request.form()
    client_id, client_secret = await _client_auth(request, form)
    client = get_client(client_id)
    if client is None:
        return JSONResponse({"error": "invalid_client"}, status_code=401)
    if client["client_secret"] and not hmac.compare_digest(client["client_secret"], client_secret):
        return JSONResponse({"error": "invalid_client"}, status_code=401)

    grant = form.get("grant_type")
    if grant == "authorization_code":
        data = consume_code(form.get("code") or "")
        if data is None or data["client_id"] != client_id:
            return JSONResponse({"error": "invalid_grant"}, status_code=400)
        if not _pkce_ok(form.get("code_verifier") or "", data["code_challenge"]):
            return JSONResponse({"error": "invalid_grant"}, status_code=400)
        return _issue_tokens(data["link_id"], client_id, data["scope"])

    if grant == "refresh_token":
        row = get_refresh_token(form.get("refresh_token") or "")
        if row is None or row["client_id"] != client_id:
            return JSONResponse({"error": "invalid_grant"}, status_code=400)
        return _issue_tokens(row["link_id"], client_id, row["scope"])

    return JSONResponse({"error": "unsupported_grant_type"}, status_code=400)


def main() -> None:
    init_db()
    app = mcp.http_app(path=MCP_PATH)
    app.add_middleware(BearerAuthMiddleware)
    uvicorn.run(app, host="0.0.0.0", port=PORT, log_level="info")


if __name__ == "__main__":
    main()
