#!/usr/bin/env bash
# Pi-hole DNS client for the Omarchy workstation:
#   pihole-on / pihole-off / pihole-status / pihole-dns-guard
# plus the root-owned wrappers pihole-dns-apply / pihole-dns-restore.
#
# Idempotent. Needs sudo once (for install + /etc/pihole-dns.conf): run
# interactively so sudo can prompt. Runtime sudo is passwordless via
# /etc/sudoers.d/90-pihole-client, which grants ONLY the two wrappers —
# never general-purpose commands (see README "Pi-hole DNS filtering").
# Local network values are defaults for this workstation; override via env:
# PIHOLE_IP, PIHOLE_SSH_HOST, PIHOLE_WIRED_CONN, PIHOLE_WIRED_IFACE, PIHOLE_VPN_LINK.
set -euo pipefail
REPO_ROOT="${1:?repo root required}"
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

SRC="$REPO_ROOT/install/pihole"
BIN=/usr/local/bin
SBIN=/usr/local/sbin

PIHOLE_IP="${PIHOLE_IP:-192.168.1.37}"
PIHOLE_SSH_HOST="${PIHOLE_SSH_HOST:-jp@192.168.1.37}"
PIHOLE_WIRED_CONN="${PIHOLE_WIRED_CONN:-Wired connection 1}"
PIHOLE_WIRED_IFACE="${PIHOLE_WIRED_IFACE:-enp42s0}"
PIHOLE_VPN_LINK="${PIHOLE_VPN_LINK:-wg0-mullvad}"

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
if [ ! -f /etc/pihole-dns.conf ]; then
  sudo tee /etc/pihole-dns.conf >/dev/null <<EOF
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
  sudo chmod 644 /etc/pihole-dns.conf
  ok "wrote /etc/pihole-dns.conf"
else
  ok "/etc/pihole-dns.conf already exists (left untouched)"
  if ! grep -q '^PIHOLE_UI_PORT=' /etc/pihole-dns.conf; then
    sudo tee -a /etc/pihole-dns.conf >/dev/null <<'EOF'
# Local side of the dashboard tunnel (the Pi keeps its own 127.0.0.1:8080).
PIHOLE_UI_PORT="18080"
EOF
    ok "appended PIHOLE_UI_PORT=18080 to /etc/pihole-dns.conf"
  fi
  if ! grep -q '^PIHOLE_REMOTE_PORT=' /etc/pihole-dns.conf; then
    sudo tee -a /etc/pihole-dns.conf >/dev/null <<'EOF'
# Remote side of the dashboard tunnel (Pi-hole HTTPS on the Pi's loopback).
PIHOLE_REMOTE_PORT="8443"
EOF
    ok "appended PIHOLE_REMOTE_PORT=8443 to /etc/pihole-dns.conf"
  fi
fi

# Guard timer (user unit): rollback + VPN-drift protection, no root needed.
UDIR="$HOME/.config/systemd/user"
mkdir -p "$UDIR"
cp "$SRC/systemd/pihole-dns-guard.service" "$UDIR/pihole-dns-guard.service"
cp "$SRC/systemd/pihole-dns-guard.timer" "$UDIR/pihole-dns-guard.timer"
systemctl --user daemon-reload
systemctl --user enable --now pihole-dns-guard.timer >/dev/null
ok "enabled pihole-dns-guard.timer (user unit, every 5 min + 2 min after boot)"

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
