set -euo pipefail

OUT_DIR="${TEXTFILE_DIR:-/var/lib/prometheus-node-exporter-textfile}"
OUT_FILE="${OUT_DIR}/fail2ban.prom"
TMP_FILE="${OUT_FILE}.tmp.$$"

mkdir -p "$OUT_DIR"

jails_line="$(fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:[[:space:]]*//p' || true)"

{
    echo "# HELP homelab_fail2ban_banned_current Currently banned IPs per fail2ban jail."
    echo "# TYPE homelab_fail2ban_banned_current gauge"
    echo "# HELP homelab_fail2ban_banned_total Total banned IPs per fail2ban jail."
    echo "# TYPE homelab_fail2ban_banned_total gauge"
    echo "# HELP homelab_fail2ban_failed_current Currently failed attempts per fail2ban jail."
    echo "# TYPE homelab_fail2ban_failed_current gauge"

    if [ -n "$jails_line" ]; then
        IFS=',' read -ra jails <<< "$jails_line"
        for raw_jail in "${jails[@]}"; do
            jail="$(echo "$raw_jail" | xargs)"
            [ -n "$jail" ] || continue
            status_out="$(fail2ban-client status "$jail" 2>/dev/null || true)"
            cur_banned="$(echo "$status_out" | sed -n 's/.*Currently banned:[[:space:]]*//p' | head -n1)"
            tot_banned="$(echo "$status_out" | sed -n 's/.*Total banned:[[:space:]]*//p' | head -n1)"
            cur_failed="$(echo "$status_out" | sed -n 's/.*Currently failed:[[:space:]]*//p' | head -n1)"
            echo "homelab_fail2ban_banned_current{jail=\"${jail}\"} ${cur_banned:-0}"
            echo "homelab_fail2ban_banned_total{jail=\"${jail}\"} ${tot_banned:-0}"
            echo "homelab_fail2ban_failed_current{jail=\"${jail}\"} ${cur_failed:-0}"
        done
    fi
} > "$TMP_FILE"

chmod 0644 "$TMP_FILE"
mv "$TMP_FILE" "$OUT_FILE"
