set -euo pipefail

DB_PATH="${1:-/var/lib/storage-inventory/inventory.duckdb}"
COLD_MOUNT="${COLD_MOUNT:-/storage}"
OUT_DIR="${TEXTFILE_DIR:-/var/lib/prometheus-node-exporter-textfile}"
OUT_FILE="${OUT_DIR}/storage_inventory.prom"
TMP_FILE="${OUT_FILE}.tmp.$$"

[ -f "$DB_PATH" ] || exit 0
mkdir -p "$OUT_DIR"

now="$(date +%s)"

{
    echo "# HELP homelab_storage_inventory_last_run_timestamp_seconds Unix timestamp of the last storage inventory export."
    echo "# TYPE homelab_storage_inventory_last_run_timestamp_seconds gauge"
    echo "homelab_storage_inventory_last_run_timestamp_seconds ${now}"

    echo "# HELP homelab_storage_inventory_bytes Total bytes tracked in storage inventory per dataset."
    echo "# TYPE homelab_storage_inventory_bytes gauge"
    echo "# HELP homelab_storage_inventory_files Total files tracked in storage inventory per dataset."
    echo "# TYPE homelab_storage_inventory_files gauge"
    duckdb -readonly -noheader -csv "$DB_PATH" "
        SELECT
            CASE
                WHEN starts_with(path, '${COLD_MOUNT}/media/') THEN 'media'
                WHEN starts_with(path, '${COLD_MOUNT}/immich/') THEN 'immich'
                WHEN starts_with(path, '${COLD_MOUNT}/nextcloud/') THEN 'nextcloud'
                ELSE 'other'
            END AS dataset,
            COALESCE(SUM(size), 0) AS total_bytes,
            COUNT(*) AS total_files
        FROM file_inventory
        GROUP BY 1
        ORDER BY 1;
    " | while IFS=',' read -r dataset total_bytes total_files; do
        [ -n "$dataset" ] || continue
        echo "homelab_storage_inventory_bytes{dataset=\"${dataset}\"} ${total_bytes}"
        echo "homelab_storage_inventory_files{dataset=\"${dataset}\"} ${total_files}"
    done

    echo "# HELP homelab_storage_inventory_video_files Video file count by codec and resolution bucket."
    echo "# TYPE homelab_storage_inventory_video_files gauge"
    echo "# HELP homelab_storage_inventory_video_bytes Video total bytes by codec and resolution bucket."
    echo "# TYPE homelab_storage_inventory_video_bytes gauge"
    duckdb -readonly -noheader -csv "$DB_PATH" "
        SELECT
            COALESCE(NULLIF(codec, ''), 'unknown') AS codec,
            CASE
                WHEN resolution LIKE '%x%' AND TRY_CAST(split_part(resolution, 'x', 2) AS INTEGER) >= 2000 THEN '4K'
                WHEN resolution LIKE '%x%' AND TRY_CAST(split_part(resolution, 'x', 2) AS INTEGER) >= 1000 THEN '1080p'
                WHEN resolution LIKE '%x%' AND TRY_CAST(split_part(resolution, 'x', 2) AS INTEGER) >= 700 THEN '720p'
                WHEN resolution LIKE '%x%' AND TRY_CAST(split_part(resolution, 'x', 2) AS INTEGER) > 0 THEN 'SD'
                ELSE 'other'
            END AS res_bucket,
            COUNT(*) AS cnt,
            COALESCE(SUM(size), 0) AS total_bytes
        FROM file_inventory
        WHERE codec IS NOT NULL AND codec <> 'none'
        GROUP BY 1, 2
        ORDER BY 1, 2;
    " | while IFS=',' read -r codec res_bucket cnt total_bytes; do
        [ -n "$codec" ] || continue
        codec_clean="${codec//\"/}"
        echo "homelab_storage_inventory_video_files{codec=\"${codec_clean}\",resolution=\"${res_bucket}\"} ${cnt}"
        echo "homelab_storage_inventory_video_bytes{codec=\"${codec_clean}\",resolution=\"${res_bucket}\"} ${total_bytes}"
    done
} > "$TMP_FILE"

chmod 0644 "$TMP_FILE"
mv "$TMP_FILE" "$OUT_FILE"
