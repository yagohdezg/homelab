---
name: obsidian
description: Save notes, drafts, plans, research or summaries into the user's Obsidian vault ("life"). Use when the user says send/save/put/file this to Obsidian, the vault, or "my notes".
---

The vault is plain Markdown, synced by Nextcloud. Write files directly; Obsidian
does not need to be running.

Vault root (WSL): `/mnt/c/Users/yagohdezg/Nextcloud/Documents/life`

## Where things go

| Content | Folder |
| - | - |
| Unsorted, unsure, quick captures (default) | `_landing/` |
| Homelab, NixOS, servers, self-hosting | `themes/homelab/` |
| Video / content ideas and scripts | `themes/entrepreneurship/videos/ideas/` |
| Work (by employer/client) | `themes/work/<name>/` |
| Uni / study | `themes/study/<subject>/<topic>/` |
| Places | `themes/places/` |
| Generic tech snippets (one tool, one trick) | `notes/` |

List the folder before writing and match the existing layout. Create a new
subfolder only under an existing theme. When nothing clearly fits, use `_landing/`.

## Note format

```markdown
---
date: YYYY-MM-DD
theme: "[[<hub note or topic>]]"
tags:
  - <topic>
  - draft
source: agent
---
# <Title>

<body>
```

- `date` is today. Tag everything an agent writes with `draft` and `source: agent`.
- `theme` is optional; use it when an obvious hub note exists.
- Link related vault notes with `[[Note name]]` (by name, no path). Do not create
  empty notes just to make a link resolve.
- Filename: `<Title>.md`, human-readable, spaces allowed, no `/ \ : * ? " < > |`.

## Rules

- Never overwrite, rename, move or delete an existing note unless the user asks.
  If the filename is taken, append to the user's request instead or pick
  `<Title> 2.md` — ask which when unsure.
- Never write secrets (passwords, tokens, API keys, private IPs from configs,
  pairing links) into the vault: it syncs to Nextcloud and other devices.
- Keep `.obsidian/` untouched.
- Long material (multi-part plans, scripts) can be one note per part plus an index
  note linking them; ask if the split is not obvious.
- After writing, report the vault-relative path of every file created.
