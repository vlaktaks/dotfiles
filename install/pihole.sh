#!/usr/bin/env bash
# Pi-hole DNS client for the Omarchy workstation:
#   pihole-on / pihole-off / pihole-status / pihole-rollback-check
#
# Idempotent. pihole-on/off need the sudoers drop-in
# /etc/sudoers.d/90-pihole-client (grants nmcli/resolvectl/systemctl/
# systemd-run without password — see README "Pi-hole DNS filtering").
# Local network values are defaults for this workstation; override via env:
# PIHOLE_IP, PIHOLE_SSH_HOST, PIHOLE_WIRED_CONN, PIHOLE_WIRED_IFACE, PIHOLE_VPN_LINK.
set -euo pipefail
REPO_ROOT="${1:?repo root required}"
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

SRC="$REPO_ROOT/install/pihole"
BIN=/usr/local/bin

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
sudo install -m 0755 "$SRC/pihole-rollback-check" "$BIN/pihole-rollback-check"
ok "installed pihole-on / pihole-off / pihole-status / pihole-rollback-check → $BIN"

if [ ! -f /etc/pihole-dns.conf ]; then
  sudo tee /etc/pihole-dns.conf >/dev/null <<EOF
# Pi-hole DNS client configuration (installed by dotfiles install/pihole.sh)
PIHOLE_IP=$PIHOLE_IP
SSH_HOST=$PIHOLE_SSH_HOST
WIRED_CONN=$PIHOLE_WIRED_CONN
WIRED_IFACE=$PIHOLE_WIRED_IFACE
VPN_LINK=$PIHOLE_VPN_LINK
EOF
  ok "wrote /etc/pihole-dns.conf"
else
  ok "/etc/pihole-dns.conf already exists (left untouched)"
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

warn "pihole-on needs /etc/sudoers.d/90-pihole-client (see README 'Pi-hole DNS filtering')"
