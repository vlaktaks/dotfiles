#!/usr/bin/env bash
# Regression tests for install/pihole/pihole-dns-guard — run WITHOUT sudo,
# with PATH shims that intercept resolvectl/ip/sudo/notify-send/logger/ssh and
# fake pihole-on/pihole-off binaries.
#   bash install/test-pihole-guard.sh
# Covers: happy path, the boot race (link comes up during the readiness
# wait), transient failures absorbed by retries, persistent failure →
# rollback + marker + throttled notification, manual pihole-off never
# overridden, cooldown gating, SSH-probe-gated auto re-enable, and marker
# cleanup after a manual re-enable.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$REPO_ROOT/install/pihole/pihole-dns-guard"
[ -f "$GUARD" ] || { echo "missing $GUARD" >&2; exit 2; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "  ok:   $*"; PASS=$((PASS+1)); }
bad() { echo "  FAIL: $*"; FAIL=$((FAIL+1)); }

SHIM="$TMP/shim"; LOGF="$TMP/log"; mkdir -p "$SHIM" "$TMP/bin"
: > "$LOGF"
export LOGF # the shims append to it

# resolvectl shim:
#   status          → prints nothing, exit 0 (no ~. claim → no drift heal)
#   query <domain>  → reads the outcome from $RESOLVE_DIR/<domain>
#                     (file present: print its content, exit 0 — "1.2.3.4"
#                     resolves, "0.0.0.0"/"not found" is a block marker;
#                     file absent: exit 1 = query failure)
#   flush-caches    → exit 0
cat > "$SHIM/resolvectl" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  status) exit 0 ;;
  query)
    for d in "$@"; do
      case "$d" in
        *.*)
          if [ -f "$RESOLVE_DIR/$d" ]; then
            cat "$RESOLVE_DIR/$d"
            exit 0
          fi
          ;;
      esac
    done
    exit 1 ;;
  *) exit 0 ;;
esac
EOF

# ip shim: wired link "up" only after $FAKE_WIRED_UP_AT calls (default: 1).
# The call counter also lets tests assert how many polls the guard made.
cat > "$SHIM/ip" <<'EOF'
#!/usr/bin/env bash
n="$(cat "$FAKE_WIRED_COUNT" 2>/dev/null || echo 0)"
n=$((n + 1)); echo "$n" > "$FAKE_WIRED_COUNT"
if [ "$n" -ge "${FAKE_WIRED_UP_AT:-1}" ]; then
  echo "2: enp42s0    inet 192.168.1.35/24 scope global dynamic noprefixroute enp42s0"
fi
exit 0
EOF

cat > "$SHIM/sudo" <<'EOF'
#!/usr/bin/env bash
echo "sudo $*" >> "$LOGF"
exit 0
EOF
cat > "$SHIM/notify-send" <<'EOF'
#!/usr/bin/env bash
echo "notify-send $*" >> "$LOGF"
exit 0
EOF
cat > "$SHIM/logger" <<'EOF'
#!/usr/bin/env bash
echo "logger $*" >> "$LOGF"
exit 0
EOF
cat > "$SHIM/ssh" <<'EOF'
#!/usr/bin/env bash
echo "ssh $*" >> "$LOGF"
exit "${FAKE_SSH_EXIT:-0}"
EOF
# Fake pihole-on / pihole-off (the guard resolves them via PATH).
cat > "$TMP/bin/pihole-off" <<'EOF'
#!/usr/bin/env bash
echo "pihole-off" >> "$LOGF"
rm -f "$HOME/.config/pihole-dns/state"
exit 0
EOF
cat > "$TMP/bin/pihole-on" <<'EOF'
#!/usr/bin/env bash
echo "pihole-on" >> "$LOGF"
mkdir -p "$HOME/.config/pihole-dns"
printf 'enabled_at=test\n' > "$HOME/.config/pihole-dns/state"
exit 0
EOF
chmod 755 "$SHIM"/* "$TMP/bin"/*
export PATH="$SHIM:$TMP/bin:$PATH"

# Fast, deterministic defaults; individual tests override where they need
# different timing or the counting shim behavior.
export PIHOLE_GUARD_MAX_RETRIES=2
export PIHOLE_GUARD_RETRY_INTERVAL=0
export PIHOLE_GUARD_READY_POLL=1
export PIHOLE_GUARD_READY_TIMEOUT=1
export PIHOLE_GUARD_REENABLE_COOLDOWN=1
export PIHOLE_GUARD_NOTIFY_THROTTLE=3600

newhome() { # fresh HOME + resolve dir per test
  H="$TMP/h$((TESTN = TESTN + 1))"
  mkdir -p "$H/.config/pihole-dns" "$H/resolve"
  rm -f "$LOGF"
  : > "$LOGF"
}
enable_state() { printf 'enabled_at=test\n' > "$H/.config/pihole-dns/state"; }
resolvable() { # $1=domain $2=content
  printf '%s\n' "$2" > "$H/resolve/$1"
}
guard_file() { # $1=content
  printf '%s\n' "$1" > "$H/.config/pihole-dns/guard"
}
run_guard() { # returns the exit code
  HOME="$H" RESOLVE_DIR="$H/resolve" FAKE_WIRED_COUNT="$H/ipcount" \
    bash "$GUARD" >/dev/null 2>&1
  echo $?
}
logged() { grep -q "$1" "$LOGF"; }
count_log() { grep -c "$1" "$LOGF" || true; }

TESTN=0

# --- 1. happy path: enabled + everything resolves --------------------------------
newhome; enable_state; resolvable github.com "1.2.3.4"; resolvable doubleclick.net "0.0.0.0"
rc=$(run_guard)
[ "$rc" = 0 ] && [ -f "$H/.config/pihole-dns/state" ] && ! logged pihole-off \
  && ok "enabled + filtering works → exit 0, no rollback" \
  || bad "happy path (rc=$rc, state=$( [ -f "$H/.config/pihole-dns/state" ] && echo yes || echo no))"

# --- 2. boot race: link comes up during the readiness wait -----------------------
newhome; enable_state; resolvable github.com "1.2.3.4"; resolvable doubleclick.net "0.0.0.0"
FAKE_WIRED_UP_AT=2 PIHOLE_GUARD_READY_POLL=0 PIHOLE_GUARD_READY_TIMEOUT=2 \
  HOME="$H" RESOLVE_DIR="$H/resolve" FAKE_WIRED_COUNT="$H/ipcount" \
  bash "$GUARD" >/dev/null 2>&1; rc=$?
polls=$(cat "$H/ipcount")
[ "$rc" = 0 ] && [ "$polls" -ge 2 ] && ! logged pihole-off \
  && ok "boot race: waited for the link instead of rolling back ($polls polls)" \
  || bad "boot race (rc=$rc, polls=$polls)"

# --- 3. transient failure absorbed by retries ------------------------------------
newhome; enable_state; resolvable github.com "1.2.3.4"; resolvable doubleclick.net "0.0.0.0"
# resolvectl answers only from call 3 on: first two verifies fail, third passes
: > "$H/resolve-calls"
mkdir -p "$SHIM"
cat > "$SHIM/resolvectl2" <<EOF
#!/usr/bin/env bash
n="\$(cat "$H/resolve-calls")"; n=\$((n+1)); echo "\$n" > "$H/resolve-calls"
if [ "\$n" -lt 3 ]; then exit 1; fi
case "\${1:-}" in query)
  for d in "\$@"; do case "\$d" in *.*) [ -f "$H/resolve/\$d" ] && { cat "$H/resolve/\$d"; exit 0; };; esac; done
  exit 1;; *) exit 0;; esac
EOF
chmod 755 "$SHIM/resolvectl2"
# temporarily shadow resolvectl via a wrapper dir ahead in PATH
mkdir -p "$TMP/prefix"; ln -sf "$SHIM/resolvectl2" "$TMP/prefix/resolvectl"
PIHOLE_GUARD_MAX_RETRIES=3 PIHOLE_GUARD_RETRY_INTERVAL=0 PATH="$TMP/prefix:$PATH" \
  HOME="$H" RESOLVE_DIR="$H/resolve" FAKE_WIRED_COUNT="$H/ipcount" \
  bash "$GUARD" >/dev/null 2>&1; rc=$?
[ "$rc" = 0 ] && [ -f "$H/.config/pihole-dns/state" ] && ! logged pihole-off \
  && ok "transient failure: retries absorb it, no rollback" \
  || bad "transient failure (rc=$rc)"

# --- 4. persistent failure → rollback + marker + notification --------------------
newhome; enable_state # nothing resolvable: every query fails
rc=$(run_guard)
[ "$rc" = 1 ] && ! [ -f "$H/.config/pihole-dns/state" ] && logged pihole-off \
  && [ -n "$(awk -F= '$1=="rolled_back_at"{print $2}' "$H/.config/pihole-dns/guard")" ] \
  && logged "notify-send -a pihole-dns" \
  && ok "persistent failure → rollback, marker, notification, exit 1" \
  || bad "persistent failure (rc=$rc)"

# --- 5. manual pihole-off (no state, no marker) → silent no-op -------------------
newhome
rc=$(run_guard)
[ "$rc" = 0 ] && ! logged pihole-on && ! logged ssh \
  && ok "manual off: never auto re-enabled" \
  || bad "manual off (rc=$rc)"

# --- 6. guard rollback + cooldown not elapsed → quiet ----------------------------
newhome
guard_file "rolled_back_at=$(date +%s)"
rc=$(run_guard)
[ "$rc" = 0 ] && ! logged pihole-on && ! logged ssh \
  && ok "cooldown: no probe, no re-enable yet" \
  || bad "cooldown (rc=$rc)"

# --- 7. guard rollback + Pi healthy → auto re-enable ------------------------------
newhome
guard_file "rolled_back_at=$(( $(date +%s) - 100 ))"
rc=$(run_guard)
[ "$rc" = 0 ] && logged ssh && logged pihole-on && [ -f "$H/.config/pihole-dns/state" ] \
  && ! grep -q '^rolled_back_at=' "$H/.config/pihole-dns/guard" \
  && logged "notify-send -a pihole-dns Pi-hole DNS re-enabled automatically" \
  && ok "auto re-enable: SSH probe → pihole-on → marker cleared, notification" \
  || bad "auto re-enable (rc=$rc)"

# --- 8. guard rollback + Pi still down → no re-enable, cooldown refreshed ---------
newhome
guard_file "rolled_back_at=$(( $(date +%s) - 100 ))"
export FAKE_SSH_EXIT=1
rc=$(run_guard)
unset FAKE_SSH_EXIT
[ "$rc" = 0 ] && ! logged pihole-on \
  && [ "$(awk -F= '$1=="rolled_back_at"{print $2}' "$H/.config/pihole-dns/guard")" -gt 0 ] \
  && ok "Pi down: re-enable skipped, cooldown refreshed" \
  || bad "Pi down (rc=$rc)"

# --- 9. notification throttle: one rollback notification per hour ----------------
newhome; enable_state
rc=$(run_guard) # rollback + notification #1
enable_state    # user manually re-enables; marker is cleared by the next run…
run_guard >/dev/null # …which rolls back again (Pi still down): no new notification
enable_state
rc2=$(run_guard) # third rollback: still throttled
n=$(count_log "notify-send -a pihole-dns Pi-hole DNS disabled")
[ "$rc2" = 1 ] && [ "$n" = 1 ] \
  && ok "throttle: second rollback within the hour does not re-notify" \
  || bad "throttle (rc2=$rc2, rollback notifications=$n)"

# --- 10. manual re-enable clears the pending rollback marker ----------------------
newhome
guard_file "rolled_back_at=$(( $(date +%s) - 100 ))"
resolvable github.com "1.2.3.4"; resolvable doubleclick.net "0.0.0.0"
enable_state # user ran pihole-on manually while the marker lingered
rc=$(run_guard)
if [ "$rc" = 0 ] && ! grep -q '^rolled_back_at=' "$H/.config/pihole-dns/guard"; then
  rm -f "$H/.config/pihole-dns/state" # the user then runs pihole-off manually
  rc2=$(run_guard)
  [ "$rc2" = 0 ] && ! logged pihole-on && ! logged ssh \
    && ok "manual re-enable clears the marker; later manual pihole-off stays off" \
    || bad "manual off after marker cleanup (rc2=$rc2)"
else
  bad "marker cleanup after manual re-enable (rc=$rc)"
fi

# --- 11. corrupt rollback marker → silent no-op (no probe, no re-enable) ----------
newhome
guard_file "rolled_back_at=not-a-number"
rc=$(run_guard)
[ "$rc" = 0 ] && ! logged pihole-on && ! logged ssh \
  && ok "corrupt marker: ignored, no re-enable attempt" \
  || bad "corrupt marker (rc=$rc)"

echo
echo "passed=$PASS failed=$FAIL"
exit "$FAIL"
