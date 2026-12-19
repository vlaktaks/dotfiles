#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="${1:?repo root required}"
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

# Reproducible secret scanning: official Gitleaks release (SHA-256 verified)
# installed into ~/.local/bin, plus the tracked Git hooks activated locally.
GITLEAKS_VERSION="8.30.1"
GITLEAKS_BIN="$HOME/.local/bin/gitleaks"

gitleaks_ok() {
  "$1" version 2>/dev/null | grep -q "$GITLEAKS_VERSION"
}

if [[ -x "$GITLEAKS_BIN" ]] && gitleaks_ok "$GITLEAKS_BIN"; then
  ok "Gitleaks $GITLEAKS_VERSION available at $GITLEAKS_BIN"
elif have_cmd gitleaks && gitleaks_ok "$(command -v gitleaks)"; then
  ok "Gitleaks $GITLEAKS_VERSION available at $(command -v gitleaks)"
else
  case "$(uname -s)-$(uname -m)" in
    Linux-x86_64)   asset="gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz";   sha256="551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb" ;;
    Linux-aarch64|Linux-arm64) asset="gitleaks_${GITLEAKS_VERSION}_linux_arm64.tar.gz"; sha256="e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080" ;;
    *)
      err "Gitleaks installer: unsupported platform $(uname -s)-$(uname -m); install Gitleaks ${GITLEAKS_VERSION} manually"
      exit 1
      ;;
  esac
  if ! have_cmd curl; then
    err "curl is required to install Gitleaks ${GITLEAKS_VERSION}"
    exit 1
  fi
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  url="https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/${asset}"
  log "Installing Gitleaks ${GITLEAKS_VERSION} (${asset}, SHA-256 verified)"
  if ! curl -fsSL "$url" -o "$tmp/$asset"; then
    err "Failed to download $url"
    exit 1
  fi
  if ! printf '%s  %s\n' "$sha256" "$tmp/$asset" | sha256sum -c - >/dev/null 2>&1; then
    err "SHA-256 verification failed for $asset"
    exit 1
  fi
  mkdir -p "$HOME/.local/bin"
  tar -xzf "$tmp/$asset" -C "$tmp" gitleaks
  install -m 0755 "$tmp/gitleaks" "$GITLEAKS_BIN"
  ok "Installed Gitleaks $GITLEAKS_VERSION (SHA-256 verified) to $GITLEAKS_BIN"
fi

HOOK_DIR="$REPO_ROOT/install/git-hooks"
if [[ -f "$HOOK_DIR/pre-commit" && -f "$HOOK_DIR/pre-push" ]]; then
  chmod +x "$HOOK_DIR/pre-commit" "$HOOK_DIR/pre-push"
  if have_cmd git && git -C "$REPO_ROOT" rev-parse --git-dir >/dev/null 2>&1; then
    current="$(git -C "$REPO_ROOT" config --get core.hooksPath || true)"
    if [[ "$current" != "install/git-hooks" ]]; then
      git -C "$REPO_ROOT" config core.hooksPath install/git-hooks
      ok "Activated tracked Git hooks (core.hooksPath=install/git-hooks)"
    else
      ok "Tracked Git hooks already active (core.hooksPath=install/git-hooks)"
    fi
  else
    warn "Not a Git worktree; tracked hooks are present but core.hooksPath was not set"
  fi
else
  err "Tracked Git hooks missing under $HOOK_DIR"
  exit 1
fi
