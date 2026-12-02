COLD_MOUNT="${COLD_MOUNT:?}"
read -ra DISK_ROOTS <<< "${DISK_ROOTS:?}"
read -ra REL_TARGETS <<< "${REL_TARGETS:?}"
STATE_DIR="${STATE_DIR:?}"
WORK_DB="$STATE_DIR/work.duckdb"
PUBLISHED_DB="$STATE_DIR/inventory.duckdb"
PENDING_FILE="$STATE_DIR/pending_updates.tsv"
PROBE_WORKERS="${PROBE_WORKERS:-4}"

WORK_TMP=$(mktemp -d)
DISK_STATE="$WORK_TMP/disk_state.tsv"
TO_PROBE="$WORK_TMP/to_probe.tsv"
VIDEO_PROBE="$WORK_TMP/video_probe.tsv"
trap 'rm -rf "$WORK_TMP"' EXIT

TSV="DELIMITER '\t', HEADER false, QUOTE '', ESCAPE ''"

SCHEMA="CREATE TABLE IF NOT EXISTS file_inventory (
    path VARCHAR PRIMARY KEY, inode UBIGINT, size BIGINT, owner VARCHAR, owner_group VARCHAR,
    permissions VARCHAR, mtime TIMESTAMP, codec VARCHAR, resolution VARCHAR,
    duration FLOAT, bitrate BIGINT
);"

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

find_pids=()
find_chunks=()
idx=0
for disk in "${DISK_ROOTS[@]}"; do
    if [ ! -d "$disk" ]; then
        echo "Disk root missing: $disk" >&2
        exit 1
    fi

    disk_dirs=()
    shopt -s nullglob
    for rel in "${REL_TARGETS[@]}"; do
        # shellcheck disable=SC2206
        matches=( "$disk"/$rel )
        for dir in "${matches[@]}"; do
            if [ -d "$dir" ]; then disk_dirs+=("$dir"); fi
        done
    done
    shopt -u nullglob

    if [ ${#disk_dirs[@]} -eq 0 ]; then
        continue
    fi

    chunk="$WORK_TMP/find.$idx.tsv"
    find_chunks+=("$chunk")
    (
        set -o pipefail
        find "${disk_dirs[@]}" -type f -printf '%p\t%i\t%s\t%u\t%g\t%m\t%TF %TT\n' \
            | awk -v prefix="$disk" -v repl="$COLD_MOUNT" 'BEGIN { FS=OFS="\t"; n=length(prefix) }
                substr($1, 1, n) == prefix { $1 = repl substr($1, n + 1) }
                { print }' > "$chunk"
    ) &
    find_pids+=("$!")
    idx=$((idx + 1))
done

[ ${#find_chunks[@]} -gt 0 ] || { echo "No target directory exists under any disk root" >&2; exit 1; }

walk_failed=0
for pid in "${find_pids[@]}"; do
    if ! wait "$pid"; then
        walk_failed=1
    fi
done
cat "${find_chunks[@]}" > "$DISK_STATE"

if [ "$walk_failed" -eq 0 ]; then
    DELETE_SQL="DELETE FROM file_inventory WHERE path NOT IN (SELECT path FROM disk_state);"
else
    echo "One or more disk walks reported errors; skipping deletion of missing paths to preserve inventory" >&2
    DELETE_SQL=""
fi

duckdb "$WORK_DB" <<EOF
$SCHEMA
CREATE TEMP TABLE raw_disk_state (
    path VARCHAR, inode UBIGINT, size BIGINT, owner VARCHAR, owner_group VARCHAR,
    permissions VARCHAR, mtime TIMESTAMP
);
COPY raw_disk_state FROM '$DISK_STATE' ($TSV);
CREATE TEMP TABLE disk_state AS
SELECT path, inode, size, owner, owner_group, permissions, mtime
FROM raw_disk_state
QUALIFY row_number() OVER (PARTITION BY path ORDER BY mtime DESC) = 1;
$DELETE_SQL
UPDATE file_inventory AS f
SET inode = d.inode, owner = d.owner, owner_group = d.owner_group, permissions = d.permissions
FROM disk_state AS d
WHERE f.path = d.path AND d.mtime = f.mtime AND d.size = f.size
  AND (f.inode <> d.inode OR f.owner <> d.owner OR f.owner_group <> d.owner_group OR f.permissions <> d.permissions);
COPY (
    SELECT d.*
    FROM disk_state d
    LEFT JOIN file_inventory f ON d.path = f.path
    WHERE f.path IS NULL OR d.mtime <> f.mtime OR d.size <> f.size
) TO '$TO_PROBE' ($TSV);
EOF

total=$(wc -l < "$TO_PROBE")

if [ "$total" -gt 0 ]; then
    awk -F'\t' 'BEGIN { IGNORECASE = 1; OFS = "\t" }
        $1 ~ /\.(mp4|mkv|avi|mov|webm|flv|wmv|m4v|ts)$/ { print > vfile; next }
        { print $0, "none", "none", 0, 0 >> pfile }
    ' vfile="$VIDEO_PROBE" pfile="$PENDING_FILE" "$TO_PROBE"

    if [ -s "$VIDEO_PROBE" ]; then
        video_total=$(wc -l < "$VIDEO_PROBE")
        echo "Probing $video_total video file(s) with $PROBE_WORKERS workers (out of $total changed)..." >&2

        awk -v n="$PROBE_WORKERS" -v dir="$WORK_TMP" \
            '{ print > (dir "/chunk." ((NR - 1) % n) ".tsv") }' "$VIDEO_PROBE"

        probe_chunk() {
            local in_file="$1"
            local out_file="$2"
            local path inode size owner group perms mtime
            local codec resolution duration bitrate codec_name width height key value
            while IFS=$'\t' read -r path inode size owner group perms mtime; do
                codec="none"; resolution="none"; duration=0; bitrate=0
                codec_name=""; width=""; height=""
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
                printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
                    "$path" "$inode" "$size" "$owner" "$group" "$perms" "$mtime" \
                    "$codec" "$resolution" "$duration" "$bitrate" >> "$out_file"
            done < "$in_file"
        }

        probe_pids=()
        out_chunks=()
        shopt -s nullglob
        for chunk in "$WORK_TMP"/chunk.*.tsv; do
            out="${chunk%.tsv}.out.tsv"
            out_chunks+=("$out")
            probe_chunk "$chunk" "$out" &
            probe_pids+=("$!")
        done
        shopt -u nullglob

        for pid in "${probe_pids[@]}"; do
            wait "$pid"
        done
        if [ ${#out_chunks[@]} -gt 0 ]; then
            cat "${out_chunks[@]}" >> "$PENDING_FILE"
        fi
    fi
fi

flush_pending

cp "$WORK_DB" "$PUBLISHED_DB.tmp"
chmod 0644 "$PUBLISHED_DB.tmp"
mv "$PUBLISHED_DB.tmp" "$PUBLISHED_DB"
echo "Inventory published: $PUBLISHED_DB ($total probed)" >&2
