#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="${1:?repo root required}"
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

MANAGED_OC="$REPO_ROOT/.config/opencode"
LIVE_OC="$HOME/.config/opencode"
mkdir -p "$LIVE_OC/skills" "$LIVE_OC/commands"

# Merge managed opencode.json into live config without clobbering existing settings/providers/plugins
if [[ -f "$MANAGED_OC/opencode.json" ]]; then
  if have_cmd node; then
    node "$REPO_ROOT/install/merge_opencode_config.mjs" "$LIVE_OC/opencode.json" "$MANAGED_OC/opencode.json"
    ok "Merged managed OpenCode config into $LIVE_OC/opencode.json"
  else
    warn "node not available; cannot safely merge opencode.json. Copy/merge manually from $MANAGED_OC/opencode.json"
  fi
else
  warn "Managed opencode.json not found at $MANAGED_OC/opencode.json"
fi

# Default local model policy: Mistral 5 Nano when the Strata provider is configured
# (opt-in strata setup), Magnitude Qwen4 as the safe fallback otherwise. Only the two
# managed local default ids are adjusted; unrelated explicit model choices are kept.
# Service startup is unchanged: Magnitude stays enabled on login, Strata stays on
# demand, and the local-inference-switch plugin loads the right engine on first use.
if have_cmd node && [[ -f "$LIVE_OC/opencode.json" ]]; then
  node - "$LIVE_OC/opencode.json" <<'NODE'
import fs from 'node:fs';
const file = process.argv[2];
const MISTRAL = 'strata/mistral-5-nano-95b-iq2-xxs';
const QWEN4 = 'magnitude/qwen4-35b-a3b:iq2s';
const cfg = JSON.parse(fs.readFileSync(file, 'utf8'));
const hasStrata = !!(cfg.providers?.strata || cfg.provider?.strata);
const wanted = hasStrata ? MISTRAL : QWEN4;
const cur = cfg.model;
if (cur === undefined || cur === MISTRAL || cur === QWEN4) {
  if (cur !== wanted) {
    cfg.model = wanted;
    fs.writeFileSync(file, JSON.stringify(cfg, null, 2) + '\n');
    console.log(`default model set to ${wanted}`);
  }
} else {
  console.log(`model choice preserved: ${cur}`);
}
NODE
  ok "Local default model policy applied (Strata present ? Mistral : Magnitude Qwen4 fallback)"
fi

# Link global AGENTS.md (managed)
if [[ -f "$MANAGED_OC/AGENTS.md" ]]; then
  dst="$LIVE_OC/AGENTS.md"
  if [[ -e "$dst" && ! -L "$dst" ]]; then
    # if identical, replace with symlink; else back up
    if cmp -s "$dst" "$MANAGED_OC/AGENTS.md"; then
      rm -f "$dst"
    else
      backup_if_real_file "$dst"
      rm -f "$dst"
    fi
  fi
  link_path "$MANAGED_OC/AGENTS.md" "$dst"
fi

# Link managed skills (each directory containing SKILL.md or skill dir)
if [[ -d "$MANAGED_OC/skills" ]]; then
  shopt -s nullglob
  for src in "$MANAGED_OC/skills"/*; do
    [[ -d "$src" ]] || continue
    name="$(basename "$src")"
    dst="$LIVE_OC/skills/$name"
    if [[ -L "$dst" ]]; then
      link_path "$src" "$dst"
      continue
    fi
    if [[ -e "$dst" ]]; then
      backup_if_real_file "$dst"
      rm -rf "$dst"
    fi
    ln -sfn "$src" "$dst"
    ok "Linked skill: $name"
  done
  shopt -u nullglob
fi

# Link managed commands if any
if [[ -d "$MANAGED_OC/commands" ]]; then
  shopt -s nullglob
  for src in "$MANAGED_OC/commands"/*; do
    [[ -f "$src" ]] || continue
    name="$(basename "$src")"
    link_path "$src" "$LIVE_OC/commands/$name"
  done
  shopt -u nullglob
fi

# Link managed agents (subagent definitions; each *.md under agents/)
if [[ -d "$MANAGED_OC/agents" ]]; then
  mkdir -p "$LIVE_OC/agents"
  shopt -s nullglob
  for src in "$MANAGED_OC/agents"/*.md; do
    [[ -f "$src" ]] || continue
    name="$(basename "$src")"
    link_path "$src" "$LIVE_OC/agents/$name"
  done
  shopt -u nullglob
fi

ok "OpenCode configuration/skills/agents linked from dotfiles (secrets like service.json left local)"
