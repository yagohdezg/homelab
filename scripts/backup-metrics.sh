set -euo pipefail

JOB="${1:?missing backup job name}"
RESULT="${SERVICE_RESULT:-unknown}"
OUT_DIR="${TEXTFILE_DIR:-/var/lib/prometheus-node-exporter-textfile}"
OUT_FILE="${OUT_DIR}/backup_${JOB}.prom"
TMP_FILE="${OUT_FILE}.tmp.$$"

mkdir -p "$OUT_DIR"

now="$(date +%s)"
success=0
if [ "$RESULT" = "success" ]; then
    success=1
fi

prev_success_ts=""
if [ -f "$OUT_FILE" ]; then
    prev_success_ts="$(awk -v job="$JOB" '$1 ~ "^homelab_backup_last_success_timestamp_seconds\\{backup=\"" job "\"\\}$" { print $2; exit }' "$OUT_FILE" || true)"
fi

if [ "$success" -eq 1 ]; then
    last_success_ts="$now"
else
    last_success_ts="$prev_success_ts"
fi

{
    echo "# HELP homelab_backup_last_run_timestamp_seconds Unix timestamp of the last restic backup attempt."
    echo "# TYPE homelab_backup_last_run_timestamp_seconds gauge"
    echo "homelab_backup_last_run_timestamp_seconds{backup=\"${JOB}\"} ${now}"
    echo "# HELP homelab_backup_last_success Whether the last restic backup run succeeded (1=success, 0=failed)."
    echo "# TYPE homelab_backup_last_success gauge"
    echo "homelab_backup_last_success{backup=\"${JOB}\"} ${success}"
    if [ -n "$last_success_ts" ]; then
        echo "# HELP homelab_backup_last_success_timestamp_seconds Unix timestamp of the last successful restic backup."
        echo "# TYPE homelab_backup_last_success_timestamp_seconds gauge"
        echo "homelab_backup_last_success_timestamp_seconds{backup=\"${JOB}\"} ${last_success_ts}"
    fi
} > "$TMP_FILE"

chmod 0644 "$TMP_FILE"
mv "$TMP_FILE" "$OUT_FILE"
