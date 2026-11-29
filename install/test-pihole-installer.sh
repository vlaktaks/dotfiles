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
printf '#!/usr/bin/env bash\nexit 1\n' > "$SHIM/cmp"          # no root artifacts in tests
chmod 755 "$SHIM"/*
export PATH="$SHIM:$PATH"

# --- Test A: accidental root, no SUDO_USER → clean refusal ----------------------
rm -f "$LOGF"
OUT="$(FAKE_ID=0 HOME="$TMP/a1" SUDO_USER= bash "$INST" "$REPO_ROOT" 2>&1 || true)"
if [ -z "${SUDO_USER+x}" ] && printf '%s' "$OUT" | grep -q "run this installer as your normal user"; then
  ok "accidental root without SUDO_USER: clean refusal"
else
  bad "accidental root without SUDO_USER (out: $OUT)"
fi

# --- Test B: accidental root with SUDO_USER → re-exec as the user --------------
rm -f "$LOGF"
OUT="$(FAKE_ID=0 HOME="$TMP/a2" SUDO_USER=jp bash "$INST" "$REPO_ROOT" 2>&1 || true)"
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
  bash "$INST" "$REPO_ROOT" 2>&1 || true)"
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
  bash "$INST" "$REPO_ROOT" 2>&1 || true)"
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
  bash "$INST" "$REPO_ROOT" 2>&1 || true)"
if grep -q -- '-L 127.0.0.1:18083:127.0.0.1:8443' "$H3/.config/systemd/user/pihole-ui-tunnel.service"; then
  ok "existing conf: unit reuses the configured ports (no split)"
else
  bad "existing conf: unit ignored the configured ports"
fi
# Idempotent re-run: identical rendered unit → no restart of the tunnel.
rm -f "$LOGF"
OUT="$(FAKE_ID=1000 HOME="$H3" XDG_RUNTIME_DIR= PIHOLE_BIN_DIR="$TMP/bin3" \
  PIHOLE_SBIN_DIR="$TMP/sbin3" PIHOLE_CONF="$TMP/e.conf" PIHOLE_LEGACY_BIN_DIR="$TMP/legacy" \
  bash "$INST" "$REPO_ROOT" 2>&1 || true)"
if ! grep -q "restart pihole-ui-tunnel" "$LOGF"; then
  ok "idempotent re-run: unchanged unit is not restarted"
else
  bad "idempotent re-run: tunnel restarted despite unchanged unit"
fi
# Changed rendering → the active tunnel is restarted (stale ports never linger).
rm -f "$LOGF"
echo "# stale unit from an older install" > "$H3/.config/systemd/user/pihole-ui-tunnel.service"
touch "$TMP/tunnel-active" # the tunnel service is running with the stale unit
OUT="$(FAKE_ID=1000 HOME="$H3" XDG_RUNTIME_DIR= PIHOLE_BIN_DIR="$TMP/bin3" \
  PIHOLE_SBIN_DIR="$TMP/sbin3" PIHOLE_CONF="$TMP/e.conf" PIHOLE_LEGACY_BIN_DIR="$TMP/legacy" \
  FAKE_ACTIVE_FILE="$TMP/tunnel-active" \
  bash "$INST" "$REPO_ROOT" 2>&1 || true)"
if grep -q "restart pihole-ui-tunnel" "$LOGF"; then
  ok "changed unit: the active tunnel is restarted with the new settings"
else
  bad "changed unit: tunnel not restarted"
fi

# --- Test F: legacy /usr/local/bin copies are backed up and removed ---------------
mkdir -p "$TMP/legacy" "$TMP/bin4" "$TMP/sbin4"
printf '#!/usr/bin/env bash\necho legacy\n' > "$TMP/legacy/pihole-on"
printf '#!/usr/bin/env bash\necho legacy\n' > "$TMP/legacy/pihole-status"
OUT="$(FAKE_ID=1000 HOME="$TMP/hf" XDG_RUNTIME_DIR= PIHOLE_BIN_DIR="$TMP/bin4" \
  PIHOLE_SBIN_DIR="$TMP/sbin4" PIHOLE_CONF="$TMP/f.conf" \
  PIHOLE_LEGACY_BIN_DIR="$TMP/legacy" \
  bash "$INST" "$REPO_ROOT" 2>&1 || true)"
if [ ! -e "$TMP/legacy/pihole-on" ] && [ ! -e "$TMP/legacy/pihole-status" ] \
   && ls "$TMP/hf/backups/pihole-legacy-"*/pihole-on >/dev/null 2>&1; then
  ok "legacy migration: /usr/local/bin-era copies backed up and removed"
else
  bad "legacy migration (remaining: $(ls "$TMP/legacy" 2>/dev/null | tr '\n' ' '))"
fi

echo
echo "passed=$PASS failed=$FAIL"
exit "$FAIL"
