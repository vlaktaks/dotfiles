#!/usr/bin/env bash
# Pi-hole DNS client for the Omarchy workstation:
#   pihole-on / pihole-off / pihole-status / pihole-dns-guard / pihole-ui /
#   pihole-password / pihole-trust
# plus the root-owned wrappers pihole-dns-apply / pihole-dns-restore.
#
# Idempotent and resumable. Run as your NORMAL user (sudo is used internally
# where needed — if you invoke this script with sudo it re-executes itself as
# the invoking user, because the user-session parts must never run as root).
# Runtime sudo is passwordless via /etc/sudoers.d/90-pihole-client, which
# grants ONLY the two wrappers — never general-purpose commands (see README
# "Pi-hole DNS filtering").
# Local network values are defaults for this workstation; override via env:
# PIHOLE_IP, PIHOLE_SSH_HOST, PIHOLE_WIRED_CONN, PIHOLE_WIRED_IFACE,
# PIHOLE_VPN_LINK. Install locations overridable for tests: PIHOLE_BIN_DIR,
# PIHOLE_SBIN_DIR, PIHOLE_CONF.
set -euo pipefail
REPO_ROOT="${1:?repo root required}"
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

# The installer must run as the invoking user: the user-session parts
# (systemd user units, ssh config) break under root and root-owned files in
# the user's home are the classic symptom. When invoked as root, re-exec as
# the invoking user — the internal sudo calls then authenticate normally.
if [ "$(id -u)" = 0 ]; then
  RUN_USER="${SUDO_USER:-}"
  if [ -z "$RUN_USER" ] || [ "$RUN_USER" = root ]; then
    err "run this installer as your normal user (sudo is used internally where needed)"
    exit 1
  fi
  exec sudo -u "$RUN_USER" "$0" "$@"
fi

# systemd --user does not need a D-Bus session: it talks to the user manager
# through the runtime-directory socket. Set the standard location when the
# environment is missing it (never fabricate DBus addresses).
if [ -z "${XDG_RUNTIME_DIR:-}" ]; then
  XDG_RUNTIME_DIR="/run/user/$(id -u)"
  export XDG_RUNTIME_DIR
fi

SRC="$REPO_ROOT/install/pihole"
# Overridable install locations (used by the regression tests).
BIN="${PIHOLE_BIN_DIR:-/usr/local/bin}"
SBIN="${PIHOLE_SBIN_DIR:-/usr/local/sbin}"
CONF_PATH="${PIHOLE_CONF:-/etc/pihole-dns.conf}"

PIHOLE_IP="${PIHOLE_IP:-192.168.1.37}"
PIHOLE_SSH_HOST="${PIHOLE_SSH_HOST:-jp@192.168.1.37}"
PIHOLE_WIRED_CONN="${PIHOLE_WIRED_CONN:-Wired connection 1}"
PIHOLE_WIRED_IFACE="${PIHOLE_WIRED_IFACE:-enp42s0}"
PIHOLE_VPN_LINK="${PIHOLE_VPN_LINK:-wg0-mullvad}"
PIHOLE_UI_PORT="${PIHOLE_UI_PORT:-18080}"
PIHOLE_REMOTE_PORT="${PIHOLE_REMOTE_PORT:-8443}"

if ! have_cmd nmcli || ! have_cmd resolvectl; then
  err "nmcli/resolvectl not found — cannot install Pi-hole DNS client"
  exit 1
fi

sudo install -m 0755 "$SRC/pihole-on" "$BIN/pihole-on"
sudo ln -sfn pihole-on "$BIN/pihole-off"
sudo install -m 0755 "$SRC/pihole-status" "$BIN/pihole-status"
sudo install -m 0755 "$SRC/pihole-dns-guard" "$BIN/pihole-dns-guard"
sudo install -m 0755 "$SRC/pihole-ui" "$BIN/pihole-ui"
sudo install -m 0755 "$SRC/pihole-password" "$BIN/pihole-password"
sudo install -m 0755 "$SRC/pihole-trust" "$BIN/pihole-trust"
sudo install -m 0755 "$SRC/sbin/pihole-dns-apply" "$SBIN/pihole-dns-apply"
sudo install -m 0755 "$SRC/sbin/pihole-dns-restore" "$SBIN/pihole-dns-restore"
ok "installed pihole-on / pihole-off / pihole-status / pihole-dns-guard / pihole-ui / pihole-password / pihole-trust → $BIN"
ok "installed root wrappers pihole-dns-apply / pihole-dns-restore → $SBIN"

# Root-owned client config. Values are quoted: this file is sourced by shells.
if [ ! -f "$CONF_PATH" ]; then
  sudo tee "$CONF_PATH" >/dev/null <<EOF
# Pi-hole DNS client configuration (installed by dotfiles install/pihole.sh)
PIHOLE_IP="$PIHOLE_IP"
SSH_HOST="$PIHOLE_SSH_HOST"
WIRED_CONN="$PIHOLE_WIRED_CONN"
WIRED_IFACE="$PIHOLE_WIRED_IFACE"
VPN_LINK="$PIHOLE_VPN_LINK"
# Local side of the dashboard tunnel. The Pi keeps its own 127.0.0.1:8080.
# 18080 (not 8080): local 8080 is used by another service on this machine.
PIHOLE_UI_PORT="18080"
# Remote side of the dashboard tunnel (Pi-hole HTTPS on the Pi's loopback).
PIHOLE_REMOTE_PORT="8443"
EOF
  sudo chmod 644 "$CONF_PATH"
  ok "wrote $CONF_PATH"
else
  ok "$CONF_PATH already exists (left untouched)"
  if ! grep -q '^PIHOLE_UI_PORT=' "$CONF_PATH"; then
    sudo tee -a "$CONF_PATH" >/dev/null <<'EOF'
# Local side of the dashboard tunnel (the Pi keeps its own 127.0.0.1:8080).
PIHOLE_UI_PORT="18080"
EOF
    ok "appended PIHOLE_UI_PORT=18080 to $CONF_PATH"
  fi
  if ! grep -q '^PIHOLE_REMOTE_PORT=' "$CONF_PATH"; then
    sudo tee -a "$CONF_PATH" >/dev/null <<'EOF'
# Remote side of the dashboard tunnel (Pi-hole HTTPS on the Pi's loopback).
PIHOLE_REMOTE_PORT="8443"
EOF
    ok "appended PIHOLE_REMOTE_PORT=8443 to $CONF_PATH"
  fi
fi

# Guard timer (user unit): rollback + VPN-drift protection, no root needed.
UDIR="$HOME/.config/systemd/user"
mkdir -p "$UDIR"
sed -e "s|/usr/local/bin/pihole-dns-guard|$BIN/pihole-dns-guard|" \
    -e "s|@BINDIR@|$BIN|" \
    "$SRC/systemd/pihole-dns-guard.service" > "$UDIR/pihole-dns-guard.service"
cp "$SRC/systemd/pihole-dns-guard.timer" "$UDIR/pihole-dns-guard.timer"
systemctl --user daemon-reload
systemctl --user enable --now pihole-dns-guard.timer >/dev/null
ok "enabled pihole-dns-guard.timer (user unit, every 5 min + 2 min after boot)"

# Dashboard tunnel (user unit, loopback-only, supervised): reconnects by
# itself after Pi/workstation reboots and network interruptions.
sed -e "s|@LOCAL_PORT@|$PIHOLE_UI_PORT|" \
    -e "s|@REMOTE_PORT@|$PIHOLE_REMOTE_PORT|" \
    "$SRC/systemd/pihole-ui-tunnel.service" > "$UDIR/pihole-ui-tunnel.service"
systemctl --user daemon-reload
systemctl --user enable --now pihole-ui-tunnel.service >/dev/null
ok "enabled pihole-ui-tunnel.service (user unit, supervised SSH tunnel, loopback only)"

# Clean artifacts of an accidental root run (exact-content match only — never
# touch files that differ). Best-effort; runs only when sudo is available.
if sudo -n true >/dev/null 2>&1; then
  sudo -n cmp -s "$SRC/systemd/pihole-dns-guard.service" /root/.config/systemd/user/pihole-dns-guard.service 2>/dev/null \
    && sudo -n rm -f /root/.config/systemd/user/pihole-dns-guard.service || true
  sudo -n cmp -s "$SRC/systemd/pihole-dns-guard.timer" /root/.config/systemd/user/pihole-dns-guard.timer 2>/dev/null \
    && sudo -n rm -f /root/.config/systemd/user/pihole-dns-guard.timer || true
  sudo -n rmdir /root/.config/systemd/user /root/.config/systemd /root/.config 2>/dev/null || true
  TMPSSH="$(mktemp)"
  printf '\nHost raspi\n    HostName %s\n    User %s\n' \
    "${PIHOLE_SSH_HOST#*@}" "${PIHOLE_SSH_HOST%@*}" > "$TMPSSH"
  if sudo -n cmp -s "$TMPSSH" /root/.ssh/config 2>/dev/null; then
    sudo -n rm -f /root/.ssh/config
    sudo -n rmdir /root/.ssh 2>/dev/null || true
  fi
  rm -f "$TMPSSH"
fi

# ssh alias for the dashboard tunnel
SSH_CFG="$HOME/.ssh/config"
if ! grep -q "^Host raspi$" "$SSH_CFG" 2>/dev/null; then
  backup_if_real_file "$SSH_CFG"
  mkdir -p "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  {
    printf '\nHost raspi\n    HostName %s\n    User %s\n' \
      "${PIHOLE_SSH_HOST#*@}" "${PIHOLE_SSH_HOST%@*}"
  } >> "$SSH_CFG"
  chmod 600 "$SSH_CFG"
  ok "added ssh alias 'raspi' to ~/.ssh/config"
else
  ok "ssh alias 'raspi' already present"
fi

if sudo -n -l -l /usr/local/sbin/pihole-dns-apply 2>/dev/null | grep -q '!authenticate'; then
  ok "sudoers grant for the pihole-dns wrappers is active"
else
  warn "sudoers grant /etc/sudoers.d/90-pihole-client missing — pihole-on/off need it (see README)"
fi
