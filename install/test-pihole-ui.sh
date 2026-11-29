#!/usr/bin/env bash
# Regression tests for install/pihole/pihole-ui and the supervised tunnel
# unit — run WITHOUT sudo, with PATH shims for systemctl/curl/xdg-open.
#   bash install/test-pihole-ui.sh
# Covers: --status reporting, --close stopping the service, the open flow
# (enable --now + HTTPS wait + browser launch), bounded failure when HTTPS
# never answers, the local-CA fallback for TLS validation, and the static
# contract of the tunnel unit template (loopback-only forwarding, supervised
# restart, auto-enable).
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UI="$REPO_ROOT/install/pihole/pihole-ui"
UNIT_TMPL="$REPO_ROOT/install/pihole/systemd/pihole-ui-tunnel.service"
[ -f "$UI" ] || { echo "missing $UI" >&2; exit 2; }
[ -f "$UNIT_TMPL" ] || { echo "missing $UNIT_TMPL" >&2; exit 2; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "  ok:   $*"; PASS=$((PASS+1)); }
bad() { echo "  FAIL: $*"; FAIL=$((FAIL+1)); }

SHIM="$TMP/shim"; LOGF="$TMP/log"; mkdir -p "$SHIM"
: > "$LOGF"
export LOGF

# systemctl shim: records calls; the verb follows "--user", so match it
# anywhere in the arguments. is-active mirrors systemd's "inactive" + exit 3
# (or FAKE_SYSTEMCTL_FAIL=1 → no output + exit 1, like a broken user manager);
# start/stop flip FAKE_SVC_ACTIVE (stop fails when FAKE_SYSTEMCTL_FAIL=1).
cat > "$SHIM/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >> "$LOGF"
if [ "${FAKE_SYSTEMCTL_FAIL:-0}" = 1 ]; then exit 1; fi
case " $* " in
  *" is-active "*)
    if [ "${FAKE_SVC_ACTIVE:-0}" = 1 ]; then echo active; exit 0; fi
    echo inactive; exit 3 ;;
  *" stop "*) FAKE_SVC_ACTIVE=0 ;;
  *" start "*) FAKE_SVC_ACTIVE=1 ;;
esac
exit 0
EOF
# curl shim: succeeds when FAKE_HTTPS_OK=1, or for --cacert calls when
# FAKE_CACERT_OK=1; otherwise exits 22 like a TLS/connection failure.
cat > "$SHIM/curl" <<'EOF'
#!/usr/bin/env bash
echo "curl $*" >> "$LOGF"
if [ "${FAKE_HTTPS_OK:-0}" = 1 ]; then exit 0; fi
case " $* " in *" --cacert "*) [ "${FAKE_CACERT_OK:-0}" = 1 ] && exit 0 ;; esac
exit 22
EOF
cat > "$SHIM/xdg-open" <<'EOF'
#!/usr/bin/env bash
echo "xdg-open $*" >> "$LOGF"
exit 0
EOF
# sleep shim: the HTTPS wait loop must not slow the tests down.
cat > "$SHIM/sleep" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
# journalctl shim: FAKE_JOURNAL_HOSTKEY=1 reports a host-key mismatch in the
# tunnel's recent log (as a real changed key would).
cat > "$SHIM/journalctl" <<'EOF'
#!/usr/bin/env bash
if [ "${FAKE_JOURNAL_HOSTKEY:-0}" = 1 ]; then
  echo "REMOTE HOST IDENTIFICATION HAS CHANGED!"
  echo "Host key verification failed."
fi
exit 0
EOF
chmod 755 "$SHIM"/*
export PATH="$SHIM:$PATH"
H="$TMP/home"; mkdir -p "$H/.local/share/pihole"
touch "$H/.local/share/pihole/ca.crt" # fetched-CA fixture for the TLS fallback
export PIHOLE_UI_WAIT_SECONDS=2       # bounded wait; sleep is shimmed
export FAKE_HTTPS_OK=0
run() { HOME="$H" bash "$UI" "$@" >"$TMP/out" 2>&1; echo $?; }
logged() { grep -q "$1" "$LOGF"; }

# --- 1. --status: inactive service + unreachable dashboard ------------------------
rm -f "$LOGF"; : > "$LOGF"
rc=$(run --status)
[ "$rc" = 0 ] && grep -q "tunnel service: inactive" "$TMP/out" \
  && grep -q "NOT reachable" "$TMP/out" \
  && ok "--status: reports inactive service and unreachable dashboard" \
  || bad "--status inactive (rc=$rc, out=$(cat "$TMP/out"))"

# --- 2. --close stops the service -------------------------------------------------
rm -f "$LOGF"; : > "$LOGF"
rc=$(run --close)
[ "$rc" = 0 ] && logged "systemctl --user stop pihole-ui-tunnel.service" \
  && ok "--close: stops the tunnel service" \
  || bad "--close (rc=$rc)"

# --- 3. open flow: enable --now, HTTPS wait, browser launch ------------------------
rm -f "$LOGF"; : > "$LOGF"
export FAKE_HTTPS_OK=1
rc=$(run)
unset FAKE_HTTPS_OK
[ "$rc" = 0 ] && logged "systemctl --user enable --now pihole-ui-tunnel.service" \
  && logged "xdg-open https://127.0.0.1:18080/admin/" \
  && ok "open: enables the service, verifies HTTPS, launches the browser" \
  || bad "open flow (rc=$rc, out=$(cat "$TMP/out"))"

# --- 4. open flow with HTTPS never answering → bounded error ----------------------
rm -f "$LOGF"; : > "$LOGF"
export FAKE_HTTPS_OK=0
# 20 x 1 s waits make the test slow — override via the shim: fail fast but
# still exercise the bounded loop by capping curl's sleep inside the shim.
rc=$(run)
[ "$rc" = 1 ] && grep -q "dashboard not reachable" "$TMP/out" \
  && ! logged "xdg-open" \
  && ok "open: bounded failure instead of hanging when HTTPS never answers" \
  || bad "open bounded failure (rc=$rc, out=$(cat "$TMP/out"))"

# --- 5. TLS validation falls back to the local CA copy ----------------------------
rm -f "$LOGF"; : > "$LOGF"
export FAKE_HTTPS_OK=0 FAKE_CACERT_OK=1
rc=$(run)
unset FAKE_HTTPS_OK FAKE_CACERT_OK
[ "$rc" = 0 ] && grep -q -- "--cacert $H/.local/share/pihole/ca.crt" "$LOGF" \
  && ok "TLS check uses the fetched CA copy when the store fails" \
  || bad "CA fallback (rc=$rc, out=$(cat "$TMP/out"))"

# --- 6. tunnel unit template contract ----------------------------------------------
grep -q -- '-L 127.0.0.1:@LOCAL_PORT@:127.0.0.1:@REMOTE_PORT@' "$UNIT_TMPL" \
  && ok "unit: both ends of the forward bind loopback only" || bad "unit: loopback forward"
grep -q -- '@SSH_HOST@' "$UNIT_TMPL" \
  && ok "unit: SSH target substituted by the installer (single source of truth)" \
  || bad "unit: ssh target"
grep -q 'Restart=always' "$UNIT_TMPL" && grep -q 'RestartSec=8' "$UNIT_TMPL" \
  && grep -q 'RestartMaxDelaySec=60' "$UNIT_TMPL" && grep -q 'RestartSteps=2' "$UNIT_TMPL" \
  && ok "unit: supervised restart with bounded backoff" || bad "unit: restart policy"
sed -n '/^\[Unit\]/,/^\[Service\]/p' "$UNIT_TMPL" | grep -q 'StartLimitIntervalSec=0' \
  && ! sed -n '/^\[Service\]/,/^\[Install\]/p' "$UNIT_TMPL" | grep -q 'StartLimitIntervalSec' \
  && ok "unit: start-rate limit disabled in [Unit] (where systemd honors it)" \
  || bad "unit: StartLimitIntervalSec section"
grep -q 'WantedBy=default.target' "$UNIT_TMPL" \
  && ok "unit: starts at login" || bad "unit: enable target"
grep -q 'ServerAliveInterval=15' "$UNIT_TMPL" && grep -q 'ServerAliveCountMax=3' "$UNIT_TMPL" \
  && ok "unit: dead-peer detection (Pi reboot noticed in ~45 s)" || bad "unit: keepalive"
grep -q 'ExitOnForwardFailure=yes' "$UNIT_TMPL" && grep -q 'BatchMode=yes' "$UNIT_TMPL" \
  && ok "unit: no silent half-open tunnel, no interactive prompts" || bad "unit: ssh options"

# --- 7. broken user manager: status, close and open all report the failure --------
rm -f "$LOGF"; : > "$LOGF"
export FAKE_SYSTEMCTL_FAIL=1 FAKE_HTTPS_OK=0
rc=$(run --status)
unset FAKE_SYSTEMCTL_FAIL FAKE_HTTPS_OK
grep -q "tunnel service: unknown (systemctl failed" "$TMP/out" \
  && ok "--status: reports a broken systemctl instead of pretending" \
  || bad "--status systemctl failure (out=$(cat "$TMP/out"))"
rm -f "$LOGF"; : > "$LOGF"
export FAKE_SYSTEMCTL_FAIL=1
rc=$(run --close)
unset FAKE_SYSTEMCTL_FAIL
[ "$rc" = 1 ] && grep -q "could not stop" "$TMP/out" \
  && ok "--close: non-zero exit + message when stop fails" \
  || bad "--close systemctl failure (rc=$rc)"
rm -f "$LOGF"; : > "$LOGF"
export FAKE_SYSTEMCTL_FAIL=1
rc=$(run)
unset FAKE_SYSTEMCTL_FAIL
[ "$rc" = 1 ] && grep -q "could not enable/start" "$TMP/out" \
  && ok "open: non-zero exit + message when enable --now fails" \
  || bad "open systemctl failure (rc=$rc, out=$(cat "$TMP/out"))"

# --- 8. host-key mismatch in the tunnel log → targeted diagnostic ------------------
rm -f "$LOGF"; : > "$LOGF"
export FAKE_HTTPS_OK=0 FAKE_JOURNAL_HOSTKEY=1
rc=$(run)
unset FAKE_HTTPS_OK FAKE_JOURNAL_HOSTKEY
[ "$rc" = 1 ] && grep -q "SSH host key changed" "$TMP/out" \
  && grep -q "ssh-keygen -R" "$TMP/out" \
  && ok "open: host-key mismatch produces a targeted, actionable hint" \
  || bad "open host-key hint (rc=$rc, out=$(cat "$TMP/out"))"

echo
echo "passed=$PASS failed=$FAIL"
exit "$FAIL"
