#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="${1:?repo root required}"
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

# Ollama (localhost AI model server): verify/pin a single maintainable install,
# ensure the systemd drop-in (32k global default, Flash Attention, Q8_0 KV cache,
# one parallel request), and recreate model-specific context tags. Never downloads
# weights and never deletes models. The 27B Q8_0 tag is optional (not for a Pi).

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

# 4) Model tags (manifest-only; no model downloads performed here)
if have_cmd curl && curl -fsS http://127.0.0.1:11434/api/tags >/dev/null 2>&1; then
  tags="$(curl -fsS http://127.0.0.1:11434/api/tags)"
  if printf '%s' "$tags" | grep -q '"inkling-2-mini:16k"'; then
    ok "tag inkling-2-mini:16k present"
  elif printf '%s' "$tags" | grep -q '"inkling-2-mini:latest"'; then
    tmp="$(mktemp)"
    printf 'FROM inkling-2-mini:latest\nPARAMETER num_ctx 16384\n' > "$tmp"
    if ollama create inkling-2-mini:16k -f "$tmp" >/dev/null 2>&1; then
      ok "Created tag inkling-2-mini:16k (num_ctx 16384, GPU enabled) from local inkling-2-mini"
    else
      warn "Failed to create tag inkling-2-mini:16k; create manually (see README)"
    fi
    rm -f "$tmp"
  else
    warn "base model inkling-2-mini not pulled; download first (optional, ~18 GB), then re-run:"
    warn "  ollama pull inkling-2-mini"
  fi
  # Optional workstation model. Not pulled or deleted here. A Pi install skips this.
  q8_tag="qwen3.8:27b-q8_0-128k"
  modelfile="$REPO_ROOT/sources/ollama/qwen3.8-27b-q8_0-128k.Modelfile"
  link_path "$modelfile" "$HOME/.config/ollama/qwen3.8-27b-q8_0-128k.Modelfile"
  if printf '%s' "$tags" | grep -q "\"$q8_tag\""; then
    show_q8="$(curl -fsS http://127.0.0.1:11434/api/show -d "{\"model\":\"$q8_tag\"}" 2>/dev/null || true)"
    if printf '%s' "$show_q8" | grep -q 'Q8_0' && printf '%s' "$show_q8" | grep -q 'num_ctx[[:space:]]*131072'; then
      ok "tag $q8_tag present (Q8_0 weights, num_ctx 131072)"
    else
      warn "tag $q8_tag exists but is not Q8_0 with num_ctx 131072; recreate it from the Modelfile"
    fi
  elif printf '%s' "$tags" | grep -q '"qwen3.8:27b-q8_0"'; then
    if ollama create "$q8_tag" -f "$modelfile" >/dev/null 2>&1; then
      ok "Created tag $q8_tag from local qwen3.8:27b-q8_0 (shared blobs, no second weight copy)"
    else
      warn "Failed to create $q8_tag; run: ollama create $q8_tag -f $modelfile"
    fi
  else
    warn "qwen3.8:27b-q8_0 not pulled (optional, ~30 GB, workstation only): ollama pull qwen3.8:27b-q8_0"
  fi
  if printf '%s' "$tags" | grep -q '"qwen3.8:27b"'; then
    warn "leftover qwen3.8:27b tag is still installed (this was Q4_K_M here); remove only after the Q8_0 tag is verified: ollama rm qwen3.8:27b"
  fi
  # Default only where the tag exists, and only if unset or still the old Q4 tag.
  # Shared opencode.json does not set this, so a Pi install is unaffected.
  if have_cmd node && curl -fsS http://127.0.0.1:11434/api/tags | grep -q "\"$q8_tag\""; then
    node - "$HOME/.config/opencode/opencode.json" "$q8_tag" <<'NODE'
const fs = require('fs');
const [file, tag] = process.argv.slice(2);
if (!file || !file.endsWith('opencode.json') || !tag || tag.includes('/')) process.exit(1);
const wanted = `ollama/${tag}`;
const obsolete = 'ollama/qwen3.8:27b';
let cfg = {};
if (fs.existsSync(file)) cfg = JSON.parse(fs.readFileSync(file, 'utf8'));
if (cfg.model && cfg.model !== obsolete) process.exit(0);
cfg.model = wanted;
fs.writeFileSync(file, JSON.stringify(cfg, null, 2) + '\n');
console.log(`default model set to ${wanted}`);
NODE
  fi
else
  warn "ollama server not reachable on localhost:11434; skipped model tag checks (start it and re-run)"
fi

ok "Ollama step completed (models are optional downloads; see README for manual steps)"
