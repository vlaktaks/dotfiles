#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="${1:?repo root required}"
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

# Ollama (localhost AI model server): verify/pin a single maintainable install,
# ensure the systemd drop-in (32k global default, Flash Attention, Q8_0 KV cache,
# one parallel request). Leave models and the OpenCode default to the user.

OLLAMA_PIN="0.40.18" # pinned known-good stable; bump together with sources/manifests/upstream.json

# 1) Installation: exactly one method (official installer / manual tar / pacman), no duplicates
if have_cmd ollama; then
  local_ver="$(ollama --version 2>/dev/null | awk '{print $NF}')"
  [[ -n "$local_ver" ]] && ok "ollama client present (v$local_ver)" || warn "ollama found but version could not be determined"
  bins="$(type -a ollama 2>/dev/null | wc -l)"
  if (( bins > 1 )); then
    warn "multiple 'ollama' executables on PATH (expected exactly one): $(type -a ollama 2>/dev/null | tr '\n' ' ')"
  fi
  if [[ -n "$local_ver" ]] && [[ "$(printf '%s\n%s\n' "$local_ver" "$OLLAMA_PIN" | sort -V | head -n1)" != "$OLLAMA_PIN" ]]; then
    warn "ollama v$local_ver is older than the pinned v$OLLAMA_PIN; consider updating (see README)"
  fi
else
  warn "ollama not installed. Install it with one method only (requires sudo), then re-run this installer:"
  warn "  official installer:  curl -fsSL https://ollama.com/install.sh | sh"
  warn "  manual tarball:      curl -L https://ollama.com/download/ollama-linux-amd64.tgz | sudo tar -C / -xz"
  warn "  pacman (if acceptable version): sudo pacman -S ollama"
  return 0
fi

if have_cmd nvidia-smi && nvidia-smi >/dev/null 2>&1; then
  ok "NVIDIA GPU detected (CUDA acceleration available to ollama runners)"
else
  warn "nvidia-smi not available; ollama will fall back to CPU (expected on non-NVIDIA machines)"
fi

# 2) systemd unit: verify only; never overwrite an existing unit
if [[ -f /etc/systemd/system/ollama.service ]]; then
  ok "systemd unit present: /etc/systemd/system/ollama.service"
elif [[ -f /usr/lib/systemd/system/ollama.service ]]; then
  ok "systemd unit present: /usr/lib/systemd/system/ollama.service (package-shipped)"
else
  warn "no ollama systemd unit found; create /etc/systemd/system/ollama.service with (sudo required):"
  cat <<'UNIT'
[Unit]
Description=Ollama Service
After=network-online.target

[Service]
ExecStart=/usr/bin/ollama serve
User=ollama
Group=ollama
Restart=always
RestartSec=3
Environment="PATH=/usr/sbin:/usr/bin:/sbin:/bin"

[Install]
WantedBy=default.target
UNIT
  warn "Then: sudo useradd -r -s /bin/false -U -m -d /usr/share/ollama ollama && sudo systemctl daemon-reload && sudo systemctl enable --now ollama"
fi

if have_cmd systemctl; then
  if systemctl is-enabled ollama >/dev/null 2>&1; then
    ok "ollama.service enabled (starts automatically after reboot)"
  else
    systemctl enable ollama >/dev/null 2>&1 && ok "Enabled ollama.service" || warn "ollama.service not enabled; run: systemctl enable ollama (sudo may be required)"
  fi
else
  warn "systemctl not found; cannot verify ollama.service startup"
fi

# 3) Drop-in: keep the 32k global default. Model PARAMETER num_ctx wins over it
# (verified on 0.40.18). Flash Attention, Q8_0 KV cache, and NUM_PARALLEL are
# server-wide; do not set OLLAMA_HOST.
OVERRIDE_DIR="/etc/systemd/system/ollama.service.d"
OVERRIDE_FILE="$OVERRIDE_DIR/override.conf"
OVERRIDE_TEMPLATE="$REPO_ROOT/install/ollama/override.conf"
dropin_ok() {
  [[ -f "$OVERRIDE_FILE" ]] || return 1
  grep -q 'OLLAMA_CONTEXT_LENGTH=32768' "$OVERRIDE_FILE" \
    && grep -q 'OLLAMA_FLASH_ATTENTION=1' "$OVERRIDE_FILE" \
    && grep -q 'OLLAMA_KV_CACHE_TYPE=q8_0' "$OVERRIDE_FILE" \
    && grep -q 'OLLAMA_NUM_PARALLEL=1' "$OVERRIDE_FILE" \
    && ! grep -q 'OLLAMA_HOST=' "$OVERRIDE_FILE"
}
if dropin_ok; then
  ok "drop-in sets 32k default, Flash Attention, Q8_0 KV cache, NUM_PARALLEL=1 (localhost bind unchanged)"
elif [[ -w /etc/systemd/system ]]; then
  mkdir -p "$OVERRIDE_DIR"
  [[ -f "$OVERRIDE_FILE" ]] && cp -a "$OVERRIDE_FILE" "$OVERRIDE_FILE.bak.$(date +%Y%m%d%H%M%S)"
  cp "$OVERRIDE_TEMPLATE" "$OVERRIDE_FILE"
  ok "Installed drop-in $OVERRIDE_FILE"
  warn "Restart required for new env: sudo systemctl daemon-reload && sudo systemctl restart ollama"
elif sudo -n true >/dev/null 2>&1; then
  sudo -n mkdir -p "$OVERRIDE_DIR"
  if [[ -f "$OVERRIDE_FILE" ]]; then
    sudo -n cp -a "$OVERRIDE_FILE" "$OVERRIDE_FILE.bak.$(date +%Y%m%d%H%M%S)"
  fi
  sudo -n cp "$OVERRIDE_TEMPLATE" "$OVERRIDE_FILE"
  sudo -n systemctl daemon-reload
  ok "Installed drop-in $OVERRIDE_FILE (passwordless sudo)"
  warn "Restart required for new env: sudo systemctl restart ollama"
else
  warn "drop-in missing the Q8_0 inference settings; install it with (sudo required, restarts Ollama):"
  warn "  sudo mkdir -p $OVERRIDE_DIR && sudo cp $OVERRIDE_TEMPLATE $OVERRIDE_FILE && sudo systemctl daemon-reload && sudo systemctl restart ollama"
fi

ok "Ollama step completed (no models required)"
