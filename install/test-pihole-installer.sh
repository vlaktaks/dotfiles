#!/usr/bin/env bash
# Regression tests for install/pihole.sh — run WITHOUT sudo, in a temp HOME
# with PATH shims that intercept id/sudo/systemctl/nmcli/resolvectl/cmp.
#   bash install/test-pihole-installer.sh
# Covers: normal-user execution (user-owned units + ssh config, systemd user
# calls, no root writes), accidental root execution without SUDO_USER (clean
# refusal), and accidental root execution with SUDO_USER (re-exec as the
# invoking user).
set -uo pipefail

INST="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pihole.sh"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ -f "$INST" ] || { echo "missing $INST" >&2; exit 2; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "  ok:   $*"; PASS=$((PASS+1)); }
bad() { echo "  FAIL: $*"; FAIL=$((FAIL+1)); }

# --- PATH shims ----------------------------------------------------------------
SHIM="$TMP/shim"; mkdir -p "$SHIM"
LOGF="$TMP/log"
: > "$LOGF"
printf '#!/usr/bin/env bash\necho "id $*" >> %s\nprintf "%%s\\n" "${FAKE_ID:-$(/usr/bin/id -u)}"\n' "$LOGF" > "$SHIM/id"
printf '#!/usr/bin/env bash\necho "sudo $*" >> %s\n"$@"\n' "$LOGF" > "$SHIM/sudo"
printf '#!/usr/bin/env bash\necho "systemctl $*" >> %s\ncase " $* " in\n  *" is-active "*) [ -f "${FAKE_ACTIVE_FILE:-}" ] && exit 0; exit 1 ;;\nesac\nexit 0\n' "$LOGF" > "$SHIM/systemctl"
printf '#!/usr/bin/env bash\nexit 0\n' > "$SHIM/nmcli"
printf '#!/usr/bin/env bash\nexit 0\n' > "$SHIM/resolvectl"
printf '#!/usr/bin/env bash\ncase " $* " in *" /root/"*) exit 1 ;; esac\nexec /usr/bin/cmp "$@"\n' > "$SHIM/cmp" # real comparisons except /root artifacts
chmod 755 "$SHIM"/*
export PATH="$SHIM:$PATH"

# --- Test A: accidental root, no SUDO_USER → clean refusal ----------------------
rm -f "$LOGF"
OUT="$(FAKE_ID=0 HOME="$TMP/a1" SUDO_USER= bash "$INST" "$REPO_ROOT" 2>&1)"; RC=$?
if [ -z "${SUDO_USER+x}" ] && printf '%s' "$OUT" | grep -q "run this installer as your normal user"; then
  ok "accidental root without SUDO_USER: clean refusal"
else
  bad "accidental root without SUDO_USER (out: $OUT)"
fi

# --- Test B: accidental root with SUDO_USER → re-exec as the user --------------
rm -f "$LOGF"
OUT="$(FAKE_ID=0 HOME="$TMP/a2" SUDO_USER=jp bash "$INST" "$REPO_ROOT" 2>&1)"; RC=$?
if grep -q "sudo -u jp" "$LOGF"; then
  ok "accidental root with SUDO_USER: re-executes as jp"
else
  bad "accidental root with SUDO_USER (log: $(cat "$LOGF"))"
fi

# --- Test C: normal user → everything lands in the user's home -----------------
rm -f "$LOGF"
H="$TMP/home"; mkdir -p "$H" "$TMP/bin" "$TMP/sbin"
OUT="$(FAKE_ID=1000 HOME="$H" XDG_RUNTIME_DIR= PIHOLE_BIN_DIR="$TMP/bin" \
  PIHOLE_SBIN_DIR="$TMP/sbin" PIHOLE_CONF="$TMP/pihole-dns.conf" PIHOLE_LEGACY_BIN_DIR="$TMP/legacy" \
  bash "$INST" "$REPO_ROOT" 2>&1)"; RC=$?
[ "$RC" = 0 ] && ok "normal user: installer exits 0" || bad "normal user: installer exit (rc=$RC)"
if [ -f "$H/.config/systemd/user/pihole-dns-guard.service" ] \
   && [ -f "$H/.config/systemd/user/pihole-dns-guard.timer" ] \
   && [ "$(stat -c %U "$H/.config/systemd/user/pihole-dns-guard.service")" = "$(/usr/bin/id -un)" ]; then
  ok "normal user: user units installed, owned by the user"
else
  bad "normal user: units missing or wrong owner"
fi
if [ -f "$H/.config/systemd/user/pihole-ui-tunnel.service" ] \
   && grep -q 'WantedBy=default.target' "$H/.config/systemd/user/pihole-ui-tunnel.service" \
   && grep -q -- '-L 127.0.0.1:18080:127.0.0.1:8443' "$H/.config/systemd/user/pihole-ui-tunnel.service" \
   && grep -q 'Restart=always' "$H/.config/systemd/user/pihole-ui-tunnel.service" \
   && grep -q 'StartLimitIntervalSec=0' "$H/.config/systemd/user/pihole-ui-tunnel.service"; then
  ok "normal user: tunnel unit installed with loopback-only forwarding + auto-restart"
else
  bad "normal user: tunnel unit missing or wrong content"
fi
if grep -q "systemctl --user enable --now pihole-ui-tunnel.service" "$LOGF"; then
  ok "normal user: tunnel unit enabled as a user unit"
else
  bad "normal user: tunnel unit enable call missing"
fi
if grep -q "^Host raspi$" "$H/.ssh/config" 2>/dev/null; then
  ok "normal user: ssh alias in the user's config"
else
  bad "normal user: ssh alias missing"
fi
if grep -q "systemctl --user enable --now pihole-dns-guard.timer" "$LOGF" \
   && grep -q "systemctl --user daemon-reload" "$LOGF"; then
  ok "normal user: user-level systemctl calls made (not system-level)"
else
  bad "normal user: systemctl --user calls missing"
fi
if grep -q "sudo install" "$LOGF" && grep -q "sudo tee" "$LOGF"; then
  ok "normal user: privileged installs go through sudo"
else
  bad "normal user: sudo install calls missing"
fi
if [ -d "$H/.config/systemd/user" ] && find "$H" -user root | grep -q . 2>/dev/null; then
  bad "normal user: root-owned files inside the user home"
else
  ok "normal user: no root-owned files in the user home"
fi

# --- Test D: port/SSH overrides reach BOTH the config and the tunnel unit --------
H2="$TMP/hd"; mkdir -p "$H2" "$TMP/bin2" "$TMP/sbin2"
OUT="$(FAKE_ID=1000 HOME="$H2" XDG_RUNTIME_DIR= PIHOLE_BIN_DIR="$TMP/bin2" \
  PIHOLE_SBIN_DIR="$TMP/sbin2" PIHOLE_CONF="$TMP/d.conf" PIHOLE_LEGACY_BIN_DIR="$TMP/legacy" \
  PIHOLE_UI_PORT=18081 PIHOLE_REMOTE_PORT=8444 PIHOLE_SSH_HOST="jp@10.0.0.9" \
  bash "$INST" "$REPO_ROOT" 2>&1)"; RC=$?
[ "$RC" = 0 ] && ok "overrides run: installer exits 0" || bad "overrides run: installer exit (rc=$RC)"
if grep -q 'PIHOLE_UI_PORT="18081"' "$TMP/d.conf" \
   && grep -q 'PIHOLE_REMOTE_PORT="8444"' "$TMP/d.conf" \
   && grep -q -- '-L 127.0.0.1:18081:127.0.0.1:8444' "$H2/.config/systemd/user/pihole-ui-tunnel.service" \
   && grep -q -- 'jp@10.0.0.9' "$H2/.config/systemd/user/pihole-ui-tunnel.service"; then
  ok "overrides: config file and tunnel unit get the same ports + SSH target"
else
  bad "overrides: split configuration (conf=$(cat "$TMP/d.conf" 2>/dev/null), unit=$(cat "$H2/.config/systemd/user/pihole-ui-tunnel.service" 2>/dev/null))"
fi

# --- Test E: existing config values are reused; unchanged units are not restarted --
H3="$TMP/he"; mkdir -p "$H3" "$TMP/bin3" "$TMP/sbin3"
cat > "$TMP/e.conf" <<'EOF'
PIHOLE_IP="192.168.1.37"
SSH_HOST="jp@192.168.1.37"
PIHOLE_UI_PORT="18083"
PIHOLE_REMOTE_PORT="8443"
EOF
OUT="$(FAKE_ID=1000 HOME="$H3" XDG_RUNTIME_DIR= PIHOLE_BIN_DIR="$TMP/bin3" \
  PIHOLE_SBIN_DIR="$TMP/sbin3" PIHOLE_CONF="$TMP/e.conf" PIHOLE_LEGACY_BIN_DIR="$TMP/legacy" \
  bash "$INST" "$REPO_ROOT" 2>&1)"; RC=$?
[ "$RC" = 0 ] && ok "existing conf run: installer exits 0" || bad "existing conf run: installer exit (rc=$RC)"
if grep -q -- '-L 127.0.0.1:18083:127.0.0.1:8443' "$H3/.config/systemd/user/pihole-ui-tunnel.service"; then
  ok "existing conf: unit reuses the configured ports (no split)"
else
  bad "existing conf: unit ignored the configured ports"
fi
# Idempotent re-run: identical rendered unit → no restart, but activation converges.
rm -f "$LOGF"
OUT="$(FAKE_ID=1000 HOME="$H3" XDG_RUNTIME_DIR= PIHOLE_BIN_DIR="$TMP/bin3" \
  PIHOLE_SBIN_DIR="$TMP/sbin3" PIHOLE_CONF="$TMP/e.conf" PIHOLE_LEGACY_BIN_DIR="$TMP/legacy" \
  bash "$INST" "$REPO_ROOT" 2>&1)"; RC=$?
if [ "$RC" = 0 ] && ! grep -q "restart pihole-ui-tunnel" "$LOGF"; then
  ok "idempotent re-run: exits 0, unchanged unit is not restarted"
else
  bad "idempotent re-run (rc=$RC, restart logged: $(grep -c restart "$LOGF"))"
fi
# …and a stopped/inactive tunnel is started again (activation resume).
if grep -q "systemctl --user start pihole-ui-tunnel.service" "$LOGF"; then
  ok "idempotent re-run: inactive tunnel is started again"
else
  bad "idempotent re-run: inactive tunnel not restarted"
fi
# Changed rendering → the active tunnel is restarted (stale ports never linger).
rm -f "$LOGF"
echo "# stale unit from an older install" > "$H3/.config/systemd/user/pihole-ui-tunnel.service"
touch "$TMP/tunnel-active" # the tunnel service is running with the stale unit
OUT="$(FAKE_ID=1000 HOME="$H3" XDG_RUNTIME_DIR= PIHOLE_BIN_DIR="$TMP/bin3" \
  PIHOLE_SBIN_DIR="$TMP/sbin3" PIHOLE_CONF="$TMP/e.conf" PIHOLE_LEGACY_BIN_DIR="$TMP/legacy" \
  FAKE_ACTIVE_FILE="$TMP/tunnel-active" \
  bash "$INST" "$REPO_ROOT" 2>&1)"; RC=$?
if [ "$RC" = 0 ] && grep -q "restart pihole-ui-tunnel" "$LOGF"; then
  ok "changed unit: the active tunnel is restarted with the new settings"
else
  bad "changed unit: tunnel not restarted (rc=$RC)"
fi

# --- Test F: legacy /usr/local/bin copies are backed up and removed ---------------
mkdir -p "$TMP/legacy" "$TMP/bin4" "$TMP/sbin4"
printf '#!/usr/bin/env bash\necho legacy\n' > "$TMP/legacy/pihole-on"
printf '#!/usr/bin/env bash\necho legacy\n' > "$TMP/legacy/pihole-status"
OUT="$(FAKE_ID=1000 HOME="$TMP/hf" XDG_RUNTIME_DIR= PIHOLE_BIN_DIR="$TMP/bin4" \
  PIHOLE_SBIN_DIR="$TMP/sbin4" PIHOLE_CONF="$TMP/f.conf" \
  PIHOLE_LEGACY_BIN_DIR="$TMP/legacy" \
  bash "$INST" "$REPO_ROOT" 2>&1)"; RC=$?
if [ "$RC" = 0 ] && [ ! -e "$TMP/legacy/pihole-on" ] && [ ! -e "$TMP/legacy/pihole-status" ] \
   && ls "$TMP/hf/backups/pihole-legacy-"*/pihole-on >/dev/null 2>&1; then
  ok "legacy migration: /usr/local/bin-era copies backed up and removed"
else
  bad "legacy migration (rc=$RC, remaining: $(ls "$TMP/legacy" 2>/dev/null | tr '\n' ' '))"
fi

# --- Test G: env overrides write through to an EXISTING config ---------------------
cat > "$TMP/g.conf" <<'EOF'
PIHOLE_IP="192.168.1.37"
SSH_HOST="jp@192.168.1.37"
PIHOLE_UI_PORT="18080"
PIHOLE_REMOTE_PORT="8443"
EOF
mkdir -p "$TMP/bin5" "$TMP/sbin5"
OUT="$(FAKE_ID=1000 HOME="$TMP/hg" XDG_RUNTIME_DIR= PIHOLE_BIN_DIR="$TMP/bin5" \
  PIHOLE_SBIN_DIR="$TMP/sbin5" PIHOLE_CONF="$TMP/g.conf" PIHOLE_LEGACY_BIN_DIR="$TMP/legacy" \
  PIHOLE_UI_PORT=18081 \
  bash "$INST" "$REPO_ROOT" 2>&1)"; RC=$?
if [ "$RC" = 0 ] \
   && grep -q 'PIHOLE_UI_PORT="18081"' "$TMP/g.conf" \
   && grep -q -- '-L 127.0.0.1:18081:127.0.0.1:8443' "$TMP/hg/.config/systemd/user/pihole-ui-tunnel.service"; then
  ok "existing conf + env override: config updated, unit rendered from it (no split)"
else
  bad "existing conf + env override (rc=$RC, conf=$(grep PIHOLE_UI_PORT "$TMP/g.conf"))"
fi

# --- Test H: a failed backup never deletes the legacy copy ------------------------
rm -rf "$TMP/legacy2"; mkdir -p "$TMP/legacy2" "$TMP/bin6" "$TMP/sbin6"
printf '#!/usr/bin/env bash\necho legacy\n' > "$TMP/legacy2/pihole-on"
chmod 000 "$TMP/legacy2/pihole-on" # unreadable → backup fails
OUT="$(FAKE_ID=1000 HOME="$TMP/hh" XDG_RUNTIME_DIR= PIHOLE_BIN_DIR="$TMP/bin6" \
  PIHOLE_SBIN_DIR="$TMP/sbin6" PIHOLE_CONF="$TMP/h.conf" \
  PIHOLE_LEGACY_BIN_DIR="$TMP/legacy2" \
  bash "$INST" "$REPO_ROOT" 2>&1)"; RC=$?
chmod 644 "$TMP/legacy2/pihole-on"
if [ -e "$TMP/legacy2/pihole-on" ]; then
  ok "backup failure: legacy copy left in place (never deleted without a backup)"
else
  bad "backup failure: legacy copy deleted"
fi

# --- Test I: trailing-slash BIN == legacy dir → migration skipped ------------------
mkdir -p "$TMP/legacy3" "$TMP/bin7" "$TMP/sbin7"
printf '#!/usr/bin/env bash\necho legacy\n' > "$TMP/legacy3/pihole-on"
OUT="$(FAKE_ID=1000 HOME="$TMP/hi" XDG_RUNTIME_DIR= PIHOLE_BIN_DIR="$TMP/legacy3/" \
  PIHOLE_SBIN_DIR="$TMP/sbin7" PIHOLE_CONF="$TMP/i.conf" \
  PIHOLE_LEGACY_BIN_DIR="$TMP/legacy3" \
  bash "$INST" "$REPO_ROOT" 2>&1)"; RC=$?
if [ -e "$TMP/legacy3/pihole-on" ]; then
  ok "trailing-slash BIN: recognized as the same directory, migration skipped"
else
  bad "trailing-slash BIN: just-installed files were removed"
fi

echo
echo "passed=$PASS failed=$FAIL"
exit "$FAIL"
