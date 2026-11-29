#!/usr/bin/env bash
# Regression tests for the marker contract of install/pihole/pihole-on (which
# is also pihole-off via a symlink) — run WITHOUT sudo, with PATH shims for
# mullvad/sudo/systemctl/resolvectl/nmcli and a temp HOME.
#   bash install/test-pihole-marker.sh
# Covers: successful pihole-on clears a pending rolled_back_at marker while
# keeping the guard's throttle keys; pihole-on verification failure rolls back
# and leaves the marker alone; a manual pihole-off clears the marker; the
# guard's own rollback invocation (PIHOLE_GUARD_ROLLBACK=1) keeps it.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ON="$REPO_ROOT/install/pihole/pihole-on"
[ -f "$ON" ] || { echo "missing $ON" >&2; exit 2; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "  ok:   $*"; PASS=$((PASS+1)); }
bad() { echo "  FAIL: $*"; FAIL=$((FAIL+1)); }

SHIM="$TMP/shim"; LOGF="$TMP/log"; mkdir -p "$SHIM"
: > "$LOGF"
export LOGF

cat > "$SHIM/mullvad" <<'EOF'
#!/usr/bin/env bash
echo "mullvad $*" >> "$LOGF"
case "${1:-}" in dns)
  case "${2:-}" in get) echo "Custom DNS: no"; echo "Block ads: true"; exit 0 ;; esac
esac
exit 0
EOF
cat > "$SHIM/sudo" <<'EOF'
#!/usr/bin/env bash
echo "sudo $*" >> "$LOGF"
exit "${FAKE_SUDO_EXIT:-0}"
EOF
cat > "$SHIM/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >> "$LOGF"
exit 0
EOF
# resolvectl: controlled by $RESOLVE_OK (default 1 = verify passes).
cat > "$SHIM/resolvectl" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = query ]; then
  if [ "${RESOLVE_OK:-1}" = 1 ]; then
    case "$2" in
      doubleclick.net) echo "0.0.0.0"; exit 0 ;;
      *) echo "1.2.3.4"; exit 0 ;;
    esac
  fi
  exit 1
fi
exit 0
EOF
chmod 755 "$SHIM"/*
export PATH="$SHIM:$PATH"

H="$TMP/home"
mkdir -p "$H/.config/pihole-dns"
run() { HOME="$H" bash "$ON" >/dev/null 2>&1; echo $?; }
marker() { awk -F= '$1=="rolled_back_at"{print $2}' "$H/.config/pihole-dns/guard" 2>/dev/null || true; }
set_guard() { printf '%s\n' "$1" > "$H/.config/pihole-dns/guard"; }

# --- 1. successful pihole-on clears the pending marker (throttle keys kept) -------
set_guard $'rolled_back_at=123\nnotified_rollback_at=456'
rc=$(run)
[ "$rc" = 0 ] && [ -f "$H/.config/pihole-dns/state" ] && [ -z "$(marker)" ] \
  && grep -q '^notified_rollback_at=456$' "$H/.config/pihole-dns/guard" \
  && ok "pihole-on success: marker cleared, throttle keys kept" \
  || bad "pihole-on success (rc=$rc)"

# --- 2. pihole-on verification failure → rollback, marker untouched ----------------
set_guard 'rolled_back_at=123'
export RESOLVE_OK=0
rc=$(run)
unset RESOLVE_OK
[ "$rc" = 1 ] && [ ! -f "$H/.config/pihole-dns/state" ] \
  && [ "$(marker)" = "123" ] \
  && ok "pihole-on verify failure: self-rollback, marker stays" \
  || bad "pihole-on verify failure (rc=$rc, marker=$(marker))"

# --- 3. manual pihole-off clears the pending marker --------------------------------
set_guard $'rolled_back_at=123\nnotified_reenabled_at=789'
ln -sfn "$ON" "$SHIM/pihole-off"
HOME="$H" bash "$SHIM/pihole-off" >/dev/null 2>&1
[ -z "$(marker)" ] && grep -q '^notified_reenabled_at=789$' "$H/.config/pihole-dns/guard" \
  && ok "manual pihole-off: marker cleared, throttle keys kept" \
  || bad "manual pihole-off (guard: $(cat "$H/.config/pihole-dns/guard"))"

# --- 4. the guard's own rollback keeps the marker ---------------------------------
set_guard 'rolled_back_at=123'
PIHOLE_GUARD_ROLLBACK=1 HOME="$H" bash "$SHIM/pihole-off" >/dev/null 2>&1
[ "$(marker)" = "123" ] \
  && ok "guard rollback (PIHOLE_GUARD_ROLLBACK=1): marker kept" \
  || bad "guard rollback kept marker (guard: $(cat "$H/.config/pihole-dns/guard"))"

# --- 5. guard flags without the held lock are refused (no silent unlock) ----------
set_guard 'rolled_back_at=123'
OUT="$(PIHOLE_GUARD_ROLLBACK=1 HOME="$H" bash "$SHIM/pihole-off" 2>&1 || true)"
echo "$OUT" | grep -q "internal error: guard flag set without holding the state lock" \
  && ok "PIHOLE_GUARD_ROLLBACK=1 without the lock: refused" \
  || bad "rollback flag without lock (out: $OUT)"
rm -f "$H/.config/pihole-dns/state"
OUT="$(PIHOLE_GUARD_REENABLE=1 HOME="$H" bash "$ON" 2>&1 || true)"
echo "$OUT" | grep -q "internal error: guard flag set without holding the state lock" \
  && ok "PIHOLE_GUARD_REENABLE=1 without the lock: refused" \
  || bad "reenable flag without lock (out: $OUT)"

echo
echo "passed=$PASS failed=$FAIL"
exit "$FAIL"
