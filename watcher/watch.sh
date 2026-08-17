#!/bin/bash
# Self-service manager for medichaser appointment watchers.
# Usage:
#   ./watch.sh specialties [query]           - search specialty names -> IDs
#   ./watch.sh regions [query]               - search region/city names -> IDs
#   ./watch.sh add <name> <specialty> <region> <days> [interval_minutes]
#                                             - specialty/region can be a numeric ID
#                                               or a text search (must match exactly one)
#                                             - interval_minutes defaults to 15 if omitted
#   ./watch.sh list                          - show all configured watchers + status
#   ./watch.sh logs <name>                   - tail logs for a watcher
#   ./watch.sh remove <name>                 - stop and delete a watcher
set -e
cd "$HOME/medichaser"
# Put uv on PATH regardless of caller (systemd services don't source ~/.bashrc).
source "$HOME/.local/bin/env"

lookup() {
  # $1 = "specialties" or "regions", $2 = query (id or text)
  local field="$1" query="$2"
  if [[ "$query" =~ ^[0-9]+$ ]]; then
    echo "$query"
    return
  fi
  # COLUMNS=300 stops medichaser's logger from wrapping/truncating long
  # names, which would otherwise break the grep below.
  # The grep parses medichaser's own log line format ("... - INFO - ID -
  # name ... medichaser.py:LINE") to pull out "ID - name" pairs. This is
  # coupled to medichaser's internals, not a stable interface - if a
  # future upstream pull changes its logging format, this silently stops
  # matching (you'll see "no results", not an error).
  local matches
  matches=$(COLUMNS=300 uv run medichaser.py list-filters "$field" 2>/dev/null \
    | grep -oP 'medichaser - INFO - \K\d+ - .+?(?=\s+medichaser\.py:)' \
    | grep -i -- "$query" || true)
  local count
  count=$(echo "$matches" | grep -c . || true)
  if [[ -z "$matches" ]]; then
    echo "ERROR: no results for '$query' in $field" >&2
    exit 1
  elif [[ "$count" -gt 1 ]]; then
    echo "ERROR: '$query' is ambiguous, found:" >&2
    echo "$matches" >&2
    echo "Use a specific ID from the list above." >&2
    exit 1
  fi
  echo "$matches" | cut -d' ' -f1
}

# Same log-parsing approach as lookup() above, see the comment there.
cmd_specialties() {
  COLUMNS=300 uv run medichaser.py list-filters specialties 2>/dev/null \
    | grep -oP 'medichaser - INFO - \K\d+ - .+?(?=\s+medichaser\.py:)' \
    | { if [[ -n "$1" ]]; then grep -i -- "$1"; else cat; fi; }
}

cmd_regions() {
  COLUMNS=300 uv run medichaser.py list-filters regions 2>/dev/null \
    | grep -oP 'medichaser - INFO - \K\d+ - .+?(?=\s+medichaser\.py:)' \
    | { if [[ -n "$1" ]]; then grep -i -- "$1"; else cat; fi; }
}

cmd_add() {
  local name="$1" specialty_q="$2" region_q="$3" days="$4" interval="${5:-15}"
  if [[ -z "$name" || -z "$specialty_q" || -z "$region_q" || -z "$days" ]]; then
    echo "Usage: ./watch.sh add <name> <specialty> <region> <days> [interval_minutes]" >&2
    exit 1
  fi
  # name ends up in file paths and systemd unit names; days ends up
  # unquoted inside the generated wrapper script's `date` call. Both need
  # to be restricted, or a stray character breaks or escapes the generated
  # script instead of producing a clear error.
  if ! [[ "$name" =~ ^[a-zA-Z0-9_-]+$ ]]; then
    echo "ERROR: name must contain only letters, digits, '_' or '-' (got: '$name')" >&2
    exit 1
  fi
  if ! [[ "$days" =~ ^[0-9]+$ ]]; then
    echo "ERROR: days must be a number (got: '$days')" >&2
    exit 1
  fi
  if ! [[ "$interval" =~ ^[0-9]+$ ]]; then
    echo "ERROR: interval must be a number of minutes (got: '$interval')" >&2
    exit 1
  fi
  local specialty_id region_id
  specialty_id=$(lookup specialties "$specialty_q")
  region_id=$(lookup regions "$region_q")

  local script_path="$HOME/medichaser/run_${name}.sh"
  cat > "$script_path" <<EOF
#!/bin/bash
set -e
source "\$HOME/.local/bin/env"
cd "\$HOME/medichaser"
START=\$(date +%F)
END=\$(date -d '+${days} days' +%F)
exec uv run medichaser.py find-appointment \\
  -r ${region_id} \\
  -s ${specialty_id} \\
  -f "\$START" \\
  -e "\$END" \\
  -i ${interval} \\
  -n gotify \\
  -t "${name}"
EOF
  chmod +x "$script_path"

  sudo tee "/etc/systemd/system/medichaser-${name}.service" > /dev/null <<EOF
[Unit]
Description=Medichaser watcher: ${name}
After=network-online.target
Wants=network-online.target
# If the Medicover refresh token expires, medichaser can't complete the
# interactive MFA login without a terminal and crashes - cap the restart
# storm here instead of hammering Medicover's login endpoint every 30s
# forever. The daily restart timer below still gets one clean attempt/day.
StartLimitIntervalSec=600
StartLimitBurst=5

[Service]
Type=simple
User=${USER}
WorkingDirectory=${HOME}/medichaser
ExecStart=${script_path}
Restart=always
RestartSec=30

[Install]
WantedBy=multi-user.target
EOF

  sudo tee "/etc/systemd/system/medichaser-${name}-restart.service" > /dev/null <<EOF
[Unit]
Description=Daily restart of medichaser watcher: ${name}

[Service]
Type=oneshot
# reset-failed first in case the watcher hit StartLimitBurst since the last
# restart - otherwise a plain "restart" on a start-limit-hit unit is a no-op.
ExecStart=-/usr/bin/systemctl reset-failed medichaser-${name}.service
ExecStart=/usr/bin/systemctl restart medichaser-${name}.service
EOF

  sudo tee "/etc/systemd/system/medichaser-${name}-restart.timer" > /dev/null <<EOF
[Unit]
Description=Daily restart of medichaser watcher: ${name}

[Timer]
OnCalendar=*-*-* 08:00:00
Persistent=true

[Install]
WantedBy=timers.target
EOF

  sudo systemctl daemon-reload
  sudo systemctl enable --now "medichaser-${name}.service"
  sudo systemctl enable --now "medichaser-${name}-restart.timer"

  echo "Done. Watcher '${name}': specialty ID ${specialty_id}, region ID ${region_id}, ${days} days ahead, checking every ${interval} min."
  echo "Check: ./watch.sh logs ${name}"
}

cmd_list() {
  systemctl list-units 'medichaser-*.service' --all --no-legend --no-pager 2>/dev/null \
    | grep -v -- '-restart.service' || echo "(no watchers configured)"
}

cmd_logs() {
  local name="$1"
  [[ -z "$name" ]] && { echo "Usage: ./watch.sh logs <name>" >&2; exit 1; }
  journalctl -u "medichaser-${name}.service" --no-pager -n 40
}

cmd_remove() {
  local name="$1"
  [[ -z "$name" ]] && { echo "Usage: ./watch.sh remove <name>" >&2; exit 1; }
  sudo systemctl disable --now "medichaser-${name}.service" 2>/dev/null || true
  sudo systemctl disable --now "medichaser-${name}-restart.timer" 2>/dev/null || true
  sudo rm -f "/etc/systemd/system/medichaser-${name}.service" \
             "/etc/systemd/system/medichaser-${name}-restart.service" \
             "/etc/systemd/system/medichaser-${name}-restart.timer"
  rm -f "$HOME/medichaser/run_${name}.sh"
  sudo systemctl daemon-reload
  # stop kills the process with SIGTERM, which usually exits non-zero and
  # leaves the now-deleted unit stuck in systemd's "failed" list forever.
  sudo systemctl reset-failed "medichaser-${name}.service" 2>/dev/null || true
  echo "Removed watcher '${name}'."
}

case "$1" in
  specialties) shift; cmd_specialties "$1" ;;
  regions) shift; cmd_regions "$1" ;;
  add) shift; cmd_add "$1" "$2" "$3" "$4" "$5" ;;
  list) cmd_list ;;
  logs) shift; cmd_logs "$1" ;;
  remove) shift; cmd_remove "$1" ;;
  *)
    cat >&2 <<'USAGE'
Usage:
  ./watch.sh specialties [name fragment]    - search specialties
  ./watch.sh regions [name fragment]        - search cities/regions
  ./watch.sh add <name> <specialty> <region> <days> [interval_minutes]
  ./watch.sh list                           - list active watchers
  ./watch.sh logs <name>                    - recent logs for a watcher
  ./watch.sh remove <name>                  - remove a watcher
USAGE
    exit 1
    ;;
esac
