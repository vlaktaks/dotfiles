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

# ip shim: wired link "up" only after $FAKE_WIRED_UP_AT link-polls (default: 1).
# - "ip link ..." increments the poll counter; prints state UP when the
#   counter reached FAKE_WIRED_UP_AT.
# - "ip -4 -o addr ..." reads the counter; prints an inet line when the
#   counter reached FAKE_WIRED_UP_AT.
cat > "$SHIM/ip" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "link" ]; then
  n="$(cat "$FAKE_WIRED_COUNT" 2>/dev/null || echo 0)"
  n=$((n + 1)); echo "$n" > "$FAKE_WIRED_COUNT"
  if [ "$n" -ge "${FAKE_WIRED_UP_AT:-1}" ]; then
    echo "2: enp42s0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc fq state UP"
  fi
else
  n="$(cat "$FAKE_WIRED_COUNT" 2>/dev/null || echo 0)"
  if [ "$n" -ge "${FAKE_WIRED_UP_AT:-1}" ]; then
    echo "2: enp42s0    inet 192.168.1.35/24 scope global dynamic noprefixroute enp42s0"
  fi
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
if [ "${FAKE_SSH_MARKER_DEL:-0}" = 1 ]; then
  # simulate a manual pihole-off that lands while the probe is in flight
  g="$HOME/.config/pihole-dns/guard"
  [ -f "$g" ] && sed -i '/^rolled_back_at=/d' "$g"
fi
if [ "${FAKE_SSH_HOSTKEY:-0}" = 1 ]; then
  echo "@@@@@ REMOTE HOST IDENTIFICATION HAS CHANGED! @@@@@"
  echo "Host key verification failed." >&2
  exit 255
fi
if [ "${FAKE_SSH_EXIT:-0}" = 0 ]; then
  echo 'container: running (health healthy), image pihole/pihole@sha256:test'
fi
exit "${FAKE_SSH_EXIT:-0}"
EOF
# Fake pihole-on / pihole-off (the guard resolves them via PATH). They mimic
# the marker contract of the real scripts: a successful pihole-on clears the
# pending rolled_back_at marker; pihole-off clears it too, EXCEPT when the
# guard performs its own rollback (PIHOLE_GUARD_ROLLBACK=1). Both log the
# guard flags they were invoked with, so tests can assert the lock contract.
cat > "$TMP/bin/pihole-off" <<'EOF'
#!/usr/bin/env bash
echo "pihole-off-called flag=${PIHOLE_GUARD_ROLLBACK:-none}" >> "$LOGF"
if [ "${FAKE_PIHOLE_OFF_FAIL:-0}" = 1 ]; then exit 1; fi
rm -f "$HOME/.config/pihole-dns/state"
if [ "${PIHOLE_GUARD_ROLLBACK:-}" != 1 ]; then
  g="$HOME/.config/pihole-dns/guard"
  if [ -f "$g" ]; then
    tmp="$(mktemp)"; grep -v '^rolled_back_at=' "$g" > "$tmp" 2>/dev/null || true
    mv "$tmp" "$g"
  fi
fi
exit 0
EOF
cat > "$TMP/bin/pihole-on" <<'EOF'
#!/usr/bin/env bash
echo "pihole-on-called flag=${PIHOLE_GUARD_REENABLE:-none}" >> "$LOGF"
mkdir -p "$HOME/.config/pihole-dns"
printf 'enabled_at=test\n' > "$HOME/.config/pihole-dns/state"
g="$HOME/.config/pihole-dns/guard"
if [ -f "$g" ]; then
  tmp="$(mktemp)"; grep -v '^rolled_back_at=' "$g" > "$tmp" 2>/dev/null || true
  mv "$tmp" "$g"
fi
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
[ "$rc" = 0 ] && [ -f "$H/.config/pihole-dns/state" ] && ! logged pihole-off-called \
  && ok "enabled + filtering works → exit 0, no rollback" \
  || bad "happy path (rc=$rc, state=$( [ -f "$H/.config/pihole-dns/state" ] && echo yes || echo no))"

# --- 2. boot race: link comes up during the readiness wait -----------------------
newhome; enable_state; resolvable github.com "1.2.3.4"; resolvable doubleclick.net "0.0.0.0"
FAKE_WIRED_UP_AT=2 PIHOLE_GUARD_READY_POLL=0 PIHOLE_GUARD_READY_TIMEOUT=2 \
  HOME="$H" RESOLVE_DIR="$H/resolve" FAKE_WIRED_COUNT="$H/ipcount" \
  bash "$GUARD" >/dev/null 2>&1; rc=$?
polls=$(cat "$H/ipcount")
[ "$rc" = 0 ] && [ "$polls" -ge 2 ] && ! logged pihole-off-called \
  && ok "boot race: waited for the link instead of rolling back ($polls polls)" \
  || bad "boot race (rc=$rc, polls=$polls)"

# --- 3. transient failure absorbed by retries ------------------------------------
newhome; enable_state; resolvable github.com "1.2.3.4"; resolvable doubleclick.net "0.0.0.0"
# resolvectl answers only from its 3rd call on (a verification = 2 queries):
# the first verification fails (calls 1-2), the second succeeds (calls 3-4)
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
[ "$rc" = 0 ] && [ -f "$H/.config/pihole-dns/state" ] && ! logged pihole-off-called \
  && ok "transient failure: retries absorb it, no rollback" \
  || bad "transient failure (rc=$rc)"

# --- 4. persistent failure → rollback + marker + notification --------------------
newhome; enable_state # nothing resolvable: every query fails
rc=$(run_guard)
[ "$rc" = 1 ] && ! [ -f "$H/.config/pihole-dns/state" ] && logged pihole-off-called \
  && [ -n "$(awk -F= '$1=="rolled_back_at"{print $2}' "$H/.config/pihole-dns/guard")" ] \
  && logged "notify-send -a pihole-dns" \
  && ok "persistent failure → rollback, marker, notification, exit 1" \
  || bad "persistent failure (rc=$rc)"

# --- 5. manual pihole-off (no state, no marker) → silent no-op -------------------
newhome
rc=$(run_guard)
[ "$rc" = 0 ] && ! logged pihole-on-called && ! logged ssh \
  && ok "manual off: never auto re-enabled" \
  || bad "manual off (rc=$rc)"

# --- 6. guard rollback + cooldown not elapsed → quiet ----------------------------
newhome
guard_file "rolled_back_at=$(date +%s)"
rc=$(run_guard)
[ "$rc" = 0 ] && ! logged pihole-on-called && ! logged ssh \
  && ok "cooldown: no probe, no re-enable yet" \
  || bad "cooldown (rc=$rc)"

# --- 7. guard rollback + Pi healthy → auto re-enable ------------------------------
newhome
guard_file "rolled_back_at=$(( $(date +%s) - 100 ))"
rc=$(run_guard)
[ "$rc" = 0 ] && logged ssh && logged pihole-on-called && [ -f "$H/.config/pihole-dns/state" ] \
  && ! grep -q '^rolled_back_at=' "$H/.config/pihole-dns/guard" \
  && logged "notify-send -a pihole-dns Pi-hole DNS re-enabled automatically" \
  && ok "auto re-enable: SSH probe → pihole-on → marker cleared, notification" \
  || bad "auto re-enable (rc=$rc)"

# --- 8. guard rollback + Pi still down → no re-enable, cooldown refreshed ---------
newhome
guard_file "rolled_back_at=$(( $(date +%s) - 100 ))"
before=$(awk -F= '$1=="rolled_back_at"{print $2}' "$H/.config/pihole-dns/guard")
export FAKE_SSH_EXIT=1
rc=$(run_guard)
unset FAKE_SSH_EXIT
after=$(awk -F= '$1=="rolled_back_at"{print $2}' "$H/.config/pihole-dns/guard")
[ "$rc" = 0 ] && ! logged pihole-on-called \
  && [ "${after:-0}" -gt "$before" ] \
  && ok "Pi down: re-enable skipped, cooldown refreshed ($before → $after)" \
  || bad "Pi down (rc=$rc, before=$before after=$after)"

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
  [ "$rc2" = 0 ] && ! logged pihole-on-called && ! logged ssh \
    && ok "manual re-enable clears the marker; later manual pihole-off stays off" \
    || bad "manual off after marker cleanup (rc2=$rc2)"
else
  bad "marker cleanup after manual re-enable (rc=$rc)"
fi

# --- 11. corrupt rollback marker → silent no-op (no probe, no re-enable) ----------
newhome
guard_file "rolled_back_at=not-a-number"
rc=$(run_guard)
[ "$rc" = 0 ] && ! logged pihole-on-called && ! logged ssh \
  && ok "corrupt marker: ignored, no re-enable attempt" \
  || bad "corrupt marker (rc=$rc)"

# --- 12. wired link never comes up → defer, no rollback ---------------------------
newhome; enable_state; resolvable github.com "1.2.3.4"; resolvable doubleclick.net "0.0.0.0"
export FAKE_WIRED_UP_AT=999
rc=$(run_guard)
unset FAKE_WIRED_UP_AT
[ "$rc" = 0 ] && [ -f "$H/.config/pihole-dns/state" ] && ! logged pihole-off-called \
  && ! grep -q '^rolled_back_at=' "$H/.config/pihole-dns/guard" 2>/dev/null \
  && ok "link never up: judgment deferred, state + no marker untouched" \
  || bad "link never up (rc=$rc)"

# --- 13. manual pihole-off during the retry window → no rollback, no marker --------
newhome; enable_state # nothing resolvable: verification fails
rm -f "$TMP/prefix/resolvectl" # replace the test-3 symlink, not its target
cat > "$TMP/prefix/resolvectl" <<EOF
#!/usr/bin/env bash
rm -f "$H/.config/pihole-dns/state"   # the user runs pihole-off mid-retries
exit 1
EOF
chmod 755 "$TMP/prefix/resolvectl"
PATH="$TMP/prefix:$PATH" HOME="$H" RESOLVE_DIR="$H/resolve" FAKE_WIRED_COUNT="$H/ipcount" \
  bash "$GUARD" >/dev/null 2>&1; rc=$?
[ "$rc" = 0 ] && ! logged pihole-off-called \
  && ! grep -q '^rolled_back_at=' "$H/.config/pihole-dns/guard" 2>/dev/null \
  && ok "manual off during retries: state re-checked, rollback skipped" \
  || bad "manual off during retries (rc=$rc)"

# --- 14. manual pihole-off cancels a pending auto re-enable ------------------------
newhome
guard_file "rolled_back_at=$(( $(date +%s) - 100 ))"
HOME="$H" pihole-off # the user explicitly disables while the marker is pending
rc=$(run_guard)
[ "$rc" = 0 ] && ! logged ssh && ! logged pihole-on-called \
  && ok "manual off cancels the pending re-enable (guard stays quiet)" \
  || bad "manual off cancel (rc=$rc)"

# --- 15. manual pihole-on clears the marker; a later manual off stays off ----------
newhome
guard_file "rolled_back_at=$(( $(date +%s) - 100 ))"
HOME="$H" pihole-on # manual enable while the marker lingers
! grep -q '^rolled_back_at=' "$H/.config/pihole-dns/guard" \
  && ok "manual pihole-on clears the marker" \
  || bad "manual pihole-on marker cleanup"
rm -f "$H/.config/pihole-dns/state" # then the user disables manually…
rm -f "$LOGF"; : > "$LOGF"          # fresh log: only the guard run counts now
rc=$(run_guard)
[ "$rc" = 0 ] && ! logged ssh && ! logged pihole-on-called \
  && ok "…and the guard never re-enables a manual off" \
  || bad "manual off after manual on (rc=$rc)"

# --- 16. manual pihole-off lands during the SSH probe → no re-enable --------------
newhome
guard_file "rolled_back_at=$(( $(date +%s) - 100 ))"
export FAKE_SSH_MARKER_DEL=1
rc=$(run_guard)
unset FAKE_SSH_MARKER_DEL
[ "$rc" = 0 ] && ! logged "pihole-on-called" \
  && ok "manual off during probe: marker re-checked under the lock, re-enable skipped" \
  || bad "manual off during probe (rc=$rc)"

# --- 17. guard/script lock contract: flags hand the critical section over ----------
newhome; enable_state # nothing resolvable → rollback path
rc=$(run_guard)
[ "$rc" = 1 ] && logged "pihole-off-called flag=1" \
  && ok "rollback runs pihole-off with PIHOLE_GUARD_ROLLBACK=1 (inside the lock)" \
  || bad "rollback flag (rc=$rc)"
newhome
guard_file "rolled_back_at=$(( $(date +%s) - 100 ))"
rc=$(run_guard)
[ "$rc" = 0 ] && logged "pihole-on-called flag=1" \
  && ok "re-enable runs pihole-on with PIHOLE_GUARD_REENABLE=1 (inside the lock)" \
  || bad "re-enable flag (rc=$rc)"

# --- 18. host-key mismatch: fail-closed with a throttled notification ---------------
newhome
guard_file "rolled_back_at=$(( $(date +%s) - 100 ))"
export FAKE_SSH_HOSTKEY=1
rc=$(run_guard)
unset FAKE_SSH_HOSTKEY
[ "$rc" = 0 ] && ! logged "pihole-on-called" \
  && logged "notify-send -a pihole-dns Pi-hole: SSH host key changed" \
  && ok "host-key mismatch: no re-enable, one actionable notification" \
  || bad "host-key mismatch (rc=$rc)"
sed -i "s/^rolled_back_at=.*/rolled_back_at=$(( $(date +%s) - 100 ))/" "$H/.config/pihole-dns/guard"
rm -f "$LOGF"; : > "$LOGF"
export FAKE_SSH_HOSTKEY=1
rc=$(run_guard)
unset FAKE_SSH_HOSTKEY
n=$(count_log "notify-send -a pihole-dns Pi-hole: SSH host key changed")
[ "$n" = 0 ] && ok "host-key notification is throttled (1/hour)" \
  || bad "host-key throttle (count=$n)"

# --- 19. stale verification: a newer manual pihole-on during retries wins -------
newhome; enable_state # nothing resolvable: verification will fail
cat > "$TMP/prefix/resolvectl" <<EOF
#!/usr/bin/env bash
if [ "\${1:-}" = query ]; then
  printf 'enabled_at=manual\n' > "$H/.config/pihole-dns/state"  # user re-enables mid-retries
fi
exit 1
EOF
chmod 755 "$TMP/prefix/resolvectl"
PATH="$TMP/prefix:$PATH" HOME="$H" RESOLVE_DIR="$H/resolve" FAKE_WIRED_COUNT="$H/ipcount" \
  bash "$GUARD" >/dev/null 2>&1; rc=$?
[ "$rc" = 0 ] && ! logged "pihole-off-called" \
  && ! grep -q '^rolled_back_at=' "$H/.config/pihole-dns/guard" 2>/dev/null \
  && [ -f "$H/.config/pihole-dns/state" ] \
  && ok "manual pihole-on during retries: stale verdict skipped, newer state kept" \
  || bad "stale verification (rc=$rc)"

# --- 20. rollback failure is notified (worst outcome = most visible) --------------
newhome; enable_state
export FAKE_PIHOLE_OFF_FAIL=1
rc=$(run_guard)
unset FAKE_PIHOLE_OFF_FAIL
[ "$rc" = 1 ] \
  && logged "notify-send -a pihole-dns Pi-hole: automatic rollback FAILED" \
  && ok "rollback failure: explicit desktop notification" \
  || bad "rollback-failure notify (rc=$rc)"

# --- 21. notification timestamps live in a separate file (marker resurrection) ---
newhome; enable_state # nothing resolvable → rollback
rc=$(run_guard)
if [ "$rc" = 1 ] \
   && grep -q '^rolled_back_at=' "$H/.config/pihole-dns/guard" \
   && ! grep -q '^notified_' "$H/.config/pihole-dns/guard" \
   && grep -q '^notified_rollback_at=' "$H/.config/pihole-dns/notify"; then
  ok "notify state separated: guard file holds transition state only"
else
  bad "notify state separation (guard=$(cat "$H/.config/pihole-dns/guard" 2>/dev/null))"
fi

echo
echo "passed=$PASS failed=$FAIL"
exit "$FAIL"
