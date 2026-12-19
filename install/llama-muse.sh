#!/usr/bin/env bash
set -euo pipefail

# Separate local llama.cpp backend for Meta Muse Glimmer 1.5 30B (official b13517).
# Kept optional: ordinary dotfiles installs do not download the backend or model.
# Existing verified model files in Magnitude's cache are reused by symlink.

REPO_ROOT="${1:?repo root required}"
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

LLAMA_VERSION="b13517"
LLAMA_COMMIT="075e6c75d97b12089026c8cfa78256ae3ba183da"
LLAMA_ASSET="llama-${LLAMA_VERSION}-bin-ubuntu-cuda-13.5-x64.tar.gz"
LLAMA_ASSET_SHA256="8aa6d2de17b99114775652789a0fad7c257f043f620bbb9494b76441b7692411"
CUDART_ASSET="cudart-llama-${LLAMA_VERSION}-bin-ubuntu-cuda-13.5-x64.tar.gz"
CUDART_ASSET_SHA256="6061ad7995cd6db878c0930040df9c8032ec58c29d000acd8ca67fc5c294084e"
RELEASE_URL="https://github.com/ggml-org/llama.cpp/releases/download/${LLAMA_VERSION}"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/llama-cpp/${LLAMA_VERSION}"
INSTALL_BASE="$HOME/.local/share/llama.cpp/${LLAMA_VERSION}"
MODEL_DIR="$HOME/.local/share/llama.cpp/models/muse-glimmer-1.5-30b"
MAG_SNAP="$HOME/.magnitude/models/hub/models--meta-models--Muse-Glimmer-1.5-30B-GGUF/snapshots/916bf4e6737f6e99751310a7d4c569f21da516aa"
HF_URL="https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B-GGUF/resolve/916bf4e6737f6e99751310a7d4c569f21da516aa"
MODEL_NAMES=(
  "Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf"
  "mmproj-Muse-Glimmer-1.5-30B-INT4.gguf"
  "dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf"
)
MODEL_SHAS=(
  "ded20b3bb3e98b9872a53e6e4c59b4b2e4c77d793c9559ac5c534d415addeb91"
  "7b7ccaf0d05732d42c6c41add16616086cffdf426c7c55b9460db82429da2827"
  "f60ab6dee1087d830cea161e8b9aa0190fe4e1dd857a78caa892aa2664f461d2"
)
MODEL_SIZES=(
  "15686273440"
  "1664293760"
  "1883980192"
)

for tool in curl tar sha256sum install; do
  have_cmd "$tool" || { err "Missing required tool: $tool"; exit 1; }
done

verify_sha256() {
  local file="$1" expected="$2" actual
  [[ -r "$file" ]] || return 1
  actual="$(sha256sum "$file" | awk '{print $1}')"
  [[ "$actual" == "$expected" ]]
}

fetch_verified() {
  local url="$1" dest="$2" sha="$3" tmp
  mkdir -p "$(dirname "$dest")" "$CACHE_DIR"
  if [[ -f "$dest" ]] && verify_sha256 "$dest" "$sha"; then
    ok "Using verified cached file: $(basename "$dest")"
    return 0
  fi
  tmp="$(mktemp "$dest.part.XXXXXX")"
  log "Downloading $(basename "$dest") (SHA-256 verified)"
  if ! curl -fsSL --retry 3 --max-time 900 "$url" -o "$tmp"; then
    rm -f "$tmp"
    err "Download failed: $url"
    return 1
  fi
  if ! verify_sha256 "$tmp" "$sha"; then
    rm -f "$tmp"
    err "SHA-256 verification failed for $(basename "$dest")"
    return 1
  fi
  mv -f "$tmp" "$dest"
  ok "Verified $(basename "$dest")"
}

# Reuse verified Muse GGUF files (Magnitude's verified cache first); never
# download weights unless explicitly requested with LLAMA_MUSE_DOWNLOAD_MODEL=1.
mkdir -p "$MODEL_DIR" "$(dirname "$CACHE_DIR")"
chmod 700 "$MODEL_DIR" "$HOME/.local/share/llama.cpp" "$HOME/.local/share/llama.cpp/models" 2>/dev/null || true
for i in "${!MODEL_NAMES[@]}"; do
  name="${MODEL_NAMES[$i]}"
  sha="${MODEL_SHAS[$i]}"
  size="${MODEL_SIZES[$i]}"
  dst="$MODEL_DIR/$name"
  if [[ -e "$dst" ]] && verify_sha256 "$dst" "$sha"; then
    ok "Verified Muse model file: $name"
    continue
  fi
  if [[ -e "$dst" ]]; then
    err "Existing model file failed SHA-256 verification: $dst (not overwriting)"
    exit 1
  fi
  src="$MAG_SNAP/$name"
  if [[ -r "$src" ]] && verify_sha256 "$src" "$sha"; then
    ln -sfn "$src" "$dst"
    ok "Linked verified Magnitude model file: $name"
    continue
  fi
  if [[ "${LLAMA_MUSE_DOWNLOAD_MODEL:-0}" == "1" ]]; then
    fetch_verified "$HF_URL/$name" "$dst" "$sha"
    continue
  fi
  err "Muse model file missing or unverified: $name"
  err "Pull it into Magnitude or rerun with LLAMA_MUSE_DOWNLOAD_MODEL=1 (explicit large download)."
  exit 1
done
for i in "${!MODEL_NAMES[@]}"; do
  actual_size="$(stat -Lc '%s' "$MODEL_DIR/${MODEL_NAMES[$i]}" 2>/dev/null || true)"
  [[ "$actual_size" == "${MODEL_SIZES[$i]}" ]] || { err "Unexpected size for ${MODEL_NAMES[$i]} (got '${actual_size}', expected ${MODEL_SIZES[$i]})"; exit 1; }
done

# Install/extract the official pinned llama.cpp release binaries.
mkdir -p "$INSTALL_BASE"
chmod 700 "$INSTALL_BASE" 2>/dev/null || true
marker="$INSTALL_BASE/.installed-sha256"
if [[ -x "$INSTALL_BASE/llama-${LLAMA_VERSION}/llama-server" ]] \
   && [[ -f "$INSTALL_BASE/cudart-llama-${LLAMA_VERSION}-bin-ubuntu-cuda-13.5-x64/libcudart.so.13" ]] \
   && grep -q "$LLAMA_ASSET_SHA256" "$marker" 2>/dev/null \
   && grep -q "$CUDART_ASSET_SHA256" "$marker" 2>/dev/null; then
  ok "llama.cpp ${LLAMA_VERSION} already installed at $INSTALL_BASE"
else
  fetch_verified "$RELEASE_URL/$LLAMA_ASSET" "$CACHE_DIR/$LLAMA_ASSET" "$LLAMA_ASSET_SHA256"
  fetch_verified "$RELEASE_URL/$CUDART_ASSET" "$CACHE_DIR/$CUDART_ASSET" "$CUDART_ASSET_SHA256"
  for archive in "$CACHE_DIR/$LLAMA_ASSET" "$CACHE_DIR/$CUDART_ASSET"; do
    if tar -tzf "$archive" | grep -Eq '(^/|(^|/)\.\.(/|$))'; then
      err "Refusing archive with unsafe paths: $archive"
      exit 1
    fi
  done
  tar -xzf "$CACHE_DIR/$LLAMA_ASSET" -C "$INSTALL_BASE" --no-same-owner
  tar -xzf "$CACHE_DIR/$CUDART_ASSET" -C "$INSTALL_BASE" --no-same-owner
  [[ -x "$INSTALL_BASE/llama-${LLAMA_VERSION}/llama-server" ]] || { err "llama-server missing after extraction"; exit 1; }
  [[ -f "$INSTALL_BASE/cudart-llama-${LLAMA_VERSION}-bin-ubuntu-cuda-13.5-x64/libcudart.so.13" ]] || { err "CUDA runtime missing after extraction"; exit 1; }
  printf '%s  %s\n%s  %s\n' \
    "$LLAMA_ASSET_SHA256" "$LLAMA_ASSET" \
    "$CUDART_ASSET_SHA256" "$CUDART_ASSET" > "$marker"
  chmod 600 "$marker"
  ok "Installed official llama.cpp ${LLAMA_VERSION} (commit ${LLAMA_COMMIT}, SHA-256 verified)"
fi

# Install the local switching/launch wrapper and optional user unit (not enabled).
install -d -m 0755 "$HOME/.local/bin"
install -m 0755 "$REPO_ROOT/sources/llama-cpp/llama-muse" "$HOME/.local/bin/llama-muse"
ok "Installed ~/.local/bin/llama-muse"

UNIT_DIR="$HOME/.config/systemd/user"
UNIT_PATH="$UNIT_DIR/llama-muse.service"
mkdir -p "$UNIT_DIR"
if [[ ! -f "$UNIT_PATH" ]]; then
  cat > "$UNIT_PATH" <<'UNIT'
[Unit]
Description=llama.cpp Muse Glimmer 1.5 30B (local loopback backend)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStartPre=-%h/.local/bin/llama-muse _prepare
ExecStart=%h/.local/bin/llama-muse _serve
Restart=on-failure
RestartSec=10

[Install]
WantedBy=default.target
UNIT
  ok "Created systemd user unit: $UNIT_PATH (not enabled by default)"
else
  ok "Systemd user unit already exists: $UNIT_PATH"
fi
if have_cmd systemctl; then
  systemctl --user daemon-reload >/dev/null 2>&1 || warn "Failed to daemon-reload user systemd"
fi
ok "llama-muse.service not enabled/started by installer (use 'llama-muse start' to switch)"

# Non-destructive OpenCode provider registration (managed config includes llamacpp).
LIVE_OC="$HOME/.config/opencode/opencode.json"
MANAGED_OC="$REPO_ROOT/.config/opencode/opencode.json"
if have_cmd node && [[ -f "$MANAGED_OC" ]]; then
  mkdir -p "$HOME/.config/opencode"
  node "$REPO_ROOT/install/merge_opencode_config.mjs" "$LIVE_OC" "$MANAGED_OC" >/dev/null
  ok "Ensured OpenCode llama.cpp provider 'llamacpp' is configured (non-destructive merge)"
else
  warn "node not available; skipped OpenCode provider merge into $LIVE_OC"
fi
