# Incremental inventory of storage trees into DuckDB (path, inode, size, codec...).
# Packaged by modules/storage-inventory.nix with writeShellApplication, which adds
# the shebang, `set -euo pipefail` and the runtime PATH (duckdb, ffprobe, find).
#
# Work happens on $STATE_DIR/work.duckdb; when a run finishes, the result is
# copied and atomically renamed to $STATE_DIR/inventory.duckdb, so readers
# (scp/cat from another host) never see a half-written file.

# Space-separated glob patterns; target paths must not contain whitespace.
read -ra TARGET_DIRS <<< "${TARGET_DIRS:?}"
STATE_DIR="${STATE_DIR:?}"
WORK_DB="$STATE_DIR/work.duckdb"
PUBLISHED_DB="$STATE_DIR/inventory.duckdb"
PENDING_FILE="$STATE_DIR/pending_updates.tsv"

DISK_STATE=$(mktemp)
TO_PROBE=$(mktemp)
trap 'rm -f "$DISK_STATE" "$TO_PROBE"' EXIT

# No quoting: paths may contain double quotes; tabs/newlines in paths are not supported.
TSV="DELIMITER '\t', HEADER false, QUOTE '', ESCAPE ''"

SCHEMA="CREATE TABLE IF NOT EXISTS file_inventory (
    path VARCHAR PRIMARY KEY, inode UBIGINT, size BIGINT, owner VARCHAR, owner_group VARCHAR,
    permissions VARCHAR, mtime TIMESTAMP, codec VARCHAR, resolution VARCHAR,
    duration FLOAT, bitrate BIGINT
);"

# Load (and then clear) the probe queue; also recovers an interrupted run.
flush_pending() {
    [ -s "$PENDING_FILE" ] || return 0
    echo "Flushing $(wc -l < "$PENDING_FILE") pending updates..." >&2
    duckdb "$WORK_DB" <<EOF
$SCHEMA
CREATE TEMP TABLE new_data AS SELECT * FROM file_inventory LIMIT 0;
COPY new_data FROM '$PENDING_FILE' ($TSV);
DELETE FROM file_inventory WHERE path IN (SELECT path FROM new_data);
INSERT INTO file_inventory SELECT * FROM new_data;
EOF
    : > "$PENDING_FILE"
}

flush_pending

existing=()
shopt -s nullglob
for pattern in "${TARGET_DIRS[@]}"; do
    found=0
    # Unquoted on purpose: the pattern must glob-expand. (compgen is missing from
    # the non-interactive bash that writeShellApplication uses.)
    # shellcheck disable=SC2206
    matches=( $pattern )
    for dir in "${matches[@]}"; do
        if [ -d "$dir" ]; then existing+=("$dir"); found=1; fi
    done
    [ "$found" = 1 ] || echo "Skipping $pattern: no matching directory" >&2
done
shopt -u nullglob
[ ${#existing[@]} -gt 0 ] || { echo "No target directory exists" >&2; exit 1; }

# Files deleted mid-walk (e.g. a Nextcloud user removing files) make find exit
# non-zero; that must not abort the run. Rows of a target that no longer matches
# are dropped below.
find "${existing[@]}" -type f -printf '%p\t%i\t%s\t%u\t%g\t%m\t%TF %TT\n' > "$DISK_STATE" \
    || echo "find reported errors; continuing with what it listed" >&2

# Re-probe new paths, and paths whose mtime, inode or size changed: an *arr
# upgrade can swap a path to a different (hardlinked) inode with an older mtime.
duckdb "$WORK_DB" <<EOF
$SCHEMA
CREATE TEMP TABLE disk_state (
    path VARCHAR, inode UBIGINT, size BIGINT, owner VARCHAR, owner_group VARCHAR,
    permissions VARCHAR, mtime TIMESTAMP
);
COPY disk_state FROM '$DISK_STATE' ($TSV);
DELETE FROM file_inventory WHERE path NOT IN (SELECT path FROM disk_state);
COPY (
    SELECT d.*
    FROM disk_state d
    LEFT JOIN file_inventory f ON d.path = f.path
    WHERE f.path IS NULL OR d.mtime > f.mtime OR d.inode <> f.inode OR d.size <> f.size
) TO '$TO_PROBE' ($TSV);
EOF

total=$(wc -l < "$TO_PROBE")
current=0
shopt -s nocasematch
while IFS=$'\t' read -r path inode size owner group perms mtime; do
    current=$((current + 1))
    (( current % 100 == 0 || current == total )) && echo "Probed $current of $total" >&2

    codec="none"; resolution="none"; duration=0; bitrate=0
    if [[ "$path" =~ \.(mp4|mkv|avi|mov|webm|flv|wmv|m4v|ts)$ ]]; then
        codec_name=""; width=""; height=""
        # Parsed as key=value lines (never eval'd: values come from untrusted files).
        while IFS='=' read -r key value; do
            [[ "$value" == "N/A" ]] && continue
            case "$key" in
                codec_name) codec_name="$value" ;;
                width) width="$value" ;;
                height) height="$value" ;;
                duration) [[ "$value" =~ ^[0-9.]+$ ]] && duration="$value" ;;
                bit_rate) [[ "$value" =~ ^[0-9]+$ ]] && bitrate="$value" ;;
            esac
        done < <(ffprobe -v error -select_streams v:0 \
                    -show_entries stream=codec_name,width,height:format=duration,bit_rate \
                    -of default=noprint_wrappers=1 "$path" </dev/null 2>/dev/null || true)
        [[ -n "$codec_name" ]] && codec="$codec_name"
        [[ -n "$width" && -n "$height" ]] && resolution="${width}x${height}"
    fi

    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$path" "$inode" "$size" "$owner" "$group" "$perms" "$mtime" \
        "$codec" "$resolution" "$duration" "$bitrate" >> "$PENDING_FILE"
done < "$TO_PROBE"

flush_pending

# Publish an atomic snapshot (rename within the same directory).
cp "$WORK_DB" "$PUBLISHED_DB.tmp"
chmod 0644 "$PUBLISHED_DB.tmp"
mv "$PUBLISHED_DB.tmp" "$PUBLISHED_DB"
echo "Inventory published: $PUBLISHED_DB ($total probed)" >&2
