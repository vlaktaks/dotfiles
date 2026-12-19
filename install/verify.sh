#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="${1:?repo root required}"
source "$(dirname "$0")/lib.sh"

fail=0
pass() { ok "VERIFY: $*"; }
failmsg() { err "VERIFY: $*"; fail=1; }
warnmsg() { warn "VERIFY: $*"; }

LIVE_OC="$HOME/.config/opencode"
MANAGED_OC="$REPO_ROOT/.config/opencode"

# OpenCode config parses
if have_cmd node && [[ -f "$LIVE_OC/opencode.json" ]]; then
  if node -e "JSON.parse(require('fs').readFileSync(process.argv[1],'utf8'))" "$LIVE_OC/opencode.json" >/dev/null 2>&1; then
    pass "~/.config/opencode/opencode.json parses as JSON"
  else
    failmsg "~/.config/opencode/opencode.json is not valid JSON"
  fi
else
  warnmsg "cannot validate opencode.json (node or file missing)"
fi

# AGENTS.md
if [[ -L "$LIVE_OC/AGENTS.md" ]]; then
  tgt="$(readlink -f "$LIVE_OC/AGENTS.md" || true)"
  if [[ "$tgt" == "$(readlink -f "$MANAGED_OC/AGENTS.md")" ]]; then
    pass "OpenCode AGENTS.md symlinked to managed file"
  else
    warnmsg "OpenCode AGENTS.md symlink target unexpected: $tgt"
  fi
elif [[ -f "$LIVE_OC/AGENTS.md" ]]; then
  warnmsg "OpenCode AGENTS.md exists but is not a symlink to managed file"
else
  failmsg "OpenCode AGENTS.md missing"
fi

# Skills: all managed skills linked and contain SKILL.md
managed_count=0
linked_ok=0
missing_skill=0
shopt -s nullglob
for src in "$MANAGED_OC/skills"/*; do
  [[ -d "$src" ]] || continue
  name="$(basename "$src")"
  managed_count=$((managed_count+1))
  dst="$LIVE_OC/skills/$name"
  if [[ -L "$dst" ]] && [[ "$(readlink -f "$dst" || true)" == "$(readlink -f "$src")" ]]; then
    linked_ok=$((linked_ok+1))
  else
    warnmsg "skill not correctly symlinked: $name"
  fi
  if [[ ! -f "$dst/SKILL.md" && ! -f "$src/SKILL.md" ]]; then
    failmsg "skill missing SKILL.md: $name"
    missing_skill=$((missing_skill+1))
  fi
done
shopt -u nullglob
if (( managed_count == linked_ok && managed_count > 0 && missing_skill == 0 )); then
  pass "all managed skills linked with SKILL.md present ($managed_count)"
else
  warnmsg "managed=$managed_count linked_ok=$linked_ok missing_skillmd=$missing_skill"
fi

# Linux-Security-Check: structure, frontmatter, references, scripts, symlink
LSC_SRC="$MANAGED_OC/skills/linux-security-check"
LSC_DST="$LIVE_OC/skills/linux-security-check"
lsc_required=(
  SKILL.md
  references/linux-audit.md
  references/malware-analysis.md
  references/omarchy-plugin-audit.md
  references/software-supply-chain.md
  references/update-risk.md
  references/privacy-audit.md
  references/report-format.md
  scripts/scan-patterns.py
  scripts/check-omarchy-manifest.py
  scripts/report.py
  tests/run-all.sh
)
if [[ -f "$LSC_SRC/SKILL.md" ]]; then
  pass "Linux-Security-Check skill present in repository"
  grep -q '^name: Linux-Security-Check$' "$LSC_SRC/SKILL.md" \
    && pass "Linux-Security-Check frontmatter name is valid" \
    || failmsg "Linux-Security-Check frontmatter name is invalid"
  grep -q '^description: .*' "$LSC_SRC/SKILL.md" \
    && pass "Linux-Security-Check frontmatter description present" \
    || failmsg "Linux-Security-Check frontmatter description missing"
  for rel in "${lsc_required[@]}"; do
    [[ -f "$LSC_SRC/$rel" ]] || failmsg "Linux-Security-Check missing: $rel"
  done
  if [[ -L "$LSC_DST" ]] && [[ "$(readlink -f "$LSC_DST" || true)" == "$(readlink -f "$LSC_SRC")" ]]; then
    pass "Linux-Security-Check discoverable via ~/.config/opencode/skills symlink"
  else
    failmsg "Linux-Security-Check not correctly symlinked into ~/.config/opencode/skills"
  fi
  if have_cmd python3; then
    if python3 - "$LSC_SRC" <<'PY' >/dev/null 2>&1
import pathlib
import sys
for path in sorted(pathlib.Path(sys.argv[1]).glob("scripts/*.py")):
    compile(path.read_text(encoding="utf-8"), str(path), "exec")
PY
    then
      pass "Linux-Security-Check scripts compile"
    else
      failmsg "Linux-Security-Check scripts have a syntax error"
    fi
  else
    warnmsg "python3 not available; skipped Linux-Security-Check script syntax check"
  fi
else
  failmsg "Linux-Security-Check skill missing from repository"
fi

# Key skills present
for s in ponytail ponytail-review ponytail-audit ponytail-debt ponytail-gain ponytail-help graphify spec-driven-development linux-security-check; do
  [[ -f "$LIVE_OC/skills/$s/SKILL.md" ]] && pass "skill discoverable: $s" || failmsg "skill missing: $s"
done

# Prompt Optimizer (github/awesome-copilot, pinned) + /prompt command
PO_SRC="$MANAGED_OC/skills/prompt-optimizer"
PO_DST="$LIVE_OC/skills/prompt-optimizer"
PO_CMD="$MANAGED_OC/commands/prompt.md"
PO_CMD_DST="$LIVE_OC/commands/prompt.md"
PO_UP="$REPO_ROOT/sources/awesome-copilot/skills/prompt-optimizer/SKILL.md"
if [[ -f "$PO_SRC/SKILL.md" ]] && grep -q '^name: "prompt-optimizer"$' "$PO_SRC/SKILL.md"; then
  pass "prompt-optimizer skill present with valid frontmatter name"
else
  failmsg "prompt-optimizer skill missing or frontmatter name invalid"
fi
if [[ -L "$PO_DST" ]] && [[ "$(readlink -f "$PO_DST" || true)" == "$(readlink -f "$PO_SRC")" ]]; then
  pass "prompt-optimizer discoverable via ~/.config/opencode/skills symlink"
else
  failmsg "prompt-optimizer not correctly symlinked into ~/.config/opencode/skills"
fi
if [[ -f "$PO_CMD" ]] && grep -q '^model: magnitude/qwen4-35b-a3b:iq2s$' "$PO_CMD"; then
  pass "/prompt command present, pinned to local Magnitude Qwen4 model"
else
  failmsg "/prompt command missing or model pin missing in $PO_CMD"
fi
if [[ -L "$PO_CMD_DST" ]] && [[ "$(readlink -f "$PO_CMD_DST" || true)" == "$(readlink -f "$PO_CMD")" ]]; then
  pass "/prompt command linked into ~/.config/opencode/commands"
else
  failmsg "/prompt command not symlinked into ~/.config/opencode/commands"
fi
if [[ -f "$PO_UP" ]] && have_cmd python3 && have_cmd sha256sum; then
  want="$(python3 -c "import json;print(json.load(open('$REPO_ROOT/sources/manifests/upstream.json'))['sources']['awesome-copilot']['skillSha256'])" 2>/dev/null || true)"
  got="$(sha256sum "$PO_UP" | awk '{print $1}')"
  [[ -n "$want" && "$got" == "$want" ]] \
    && pass "pinned upstream prompt-optimizer copy matches manifest sha256" \
    || failmsg "pinned upstream prompt-optimizer copy hash mismatch or manifest entry missing"
fi

# Plugin configured (no duplicates for ponytail entry as string/object in simple cases)
if have_cmd node && [[ -f "$LIVE_OC/opencode.json" ]]; then
  node - "$LIVE_OC/opencode.json" <<'NODE' >/tmp/dotfiles-verify-plugin.txt 2>/dev/null || true
import fs from 'node:fs';
const p=process.argv[2];
const j=JSON.parse(fs.readFileSync(p,'utf8'));
const plugins=[...(Array.isArray(j.plugins)?j.plugins:[]), ...(Array.isArray(j.plugin)?j.plugin:[])];
const hits=plugins.filter(x=> (typeof x==='string' && x.includes('@dietrichgebert/ponytail')) || (x && typeof x==='object' && JSON.stringify(x).includes('@dietrichgebert/ponytail')));
console.log(hits.length);
NODE
  hits="$(cat /tmp/dotfiles-verify-plugin.txt 2>/dev/null || echo 0)"
  if [[ "$hits" == "1" ]]; then
    pass "Ponytail plugin configured exactly once in opencode.json"
  elif [[ "$hits" =~ ^[0-9]+$ ]] && (( hits > 1 )); then
    warnmsg "Ponytail plugin appears $hits times in opencode.json"
  else
    failmsg "Ponytail plugin not found in opencode.json"
  fi
fi

# Binaries
have_cmd opencode && pass "opencode CLI available ($(opencode --version 2>/dev/null | head -n1))" || warnmsg "opencode CLI not on PATH"
have_cmd omniroute && pass "omniroute CLI available ($(command -v omniroute))" || warnmsg "omniroute CLI not installed/on PATH"
have_cmd graphify && pass "graphify CLI available ($(graphify --help 2>/dev/null | head -n1 || echo installed))" || warnmsg "graphify CLI not installed/on PATH"

# systemd unit (created by installer; should exist but not be enabled/started)
if [[ -f "$HOME/.config/systemd/user/omniroute.service" ]]; then
  pass "omniroute systemd user unit present"
  if have_cmd systemctl; then
    en="$(systemctl --user is-enabled omniroute 2>/dev/null || true)"
    ac="$(systemctl --user is-active omniroute 2>/dev/null || true)"
    [[ "$en" == "enabled" ]] && warnmsg "omniroute.service is enabled (manual opt-in expected)" || pass "omniroute.service not enabled ($en)"
    [[ "$ac" == "active" ]] && warnmsg "omniroute.service is active" || pass "omniroute.service not active ($ac)"
  fi
else
  warnmsg "omniroute systemd user unit not found"
fi

# OmniRoute health (non-fatal/runtime-dependent)
if have_cmd curl; then
  if curl -fsS "http://127.0.0.1:${OMNIROUTE_PORT:-20128}/" >/dev/null 2>&1 || curl -fsS "http://127.0.0.1:${OMNIROUTE_PORT:-20128}/v1/models" >/dev/null 2>&1; then
    pass "OmniRoute endpoint reachable locally"
  else
    warnmsg "OmniRoute not reachable on localhost:${OMNIROUTE_PORT:-20128} (service may not be running)"
  fi
fi

# Ollama
have_cmd ollama && pass "ollama CLI available ($(ollama --version 2>/dev/null | awk '{print $NF}'))" || warnmsg "ollama CLI not installed/on PATH"
if have_cmd ollama && have_cmd curl; then
  cli_v="$(ollama --version 2>/dev/null | awk '{print $NF}')"
  srv="$(curl -fsS http://127.0.0.1:11434/api/version 2>/dev/null || true)"
  if [[ -n "$srv" ]]; then
    srv_v="$(printf '%s' "$srv" | sed -n 's/.*"version":"\([^"]*\)".*/\1/p')"
    [[ -n "$srv_v" && "$srv_v" == "$cli_v" ]] \
      && pass "ollama client/server versions match ($cli_v)" \
      || warnmsg "ollama client/server version mismatch: client=$cli_v server=${srv_v:-unknown}"
  else
    warnmsg "ollama server not reachable on localhost:11434 (service may not be running)"
  fi
fi
if have_cmd ss && ss -tln 2>/dev/null | grep -q '127.0.0.1:11434'; then
  pass "ollama API bound to 127.0.0.1:11434 (localhost only)"
else
  warnmsg "ollama listener on 127.0.0.1:11434 not found"
fi
if [[ -f /etc/systemd/system/ollama.service ]] || [[ -f /usr/lib/systemd/system/ollama.service ]]; then
  pass "ollama systemd unit present"
  if have_cmd systemctl && systemctl is-enabled ollama >/dev/null 2>&1; then
    pass "ollama.service enabled"
  else
    warnmsg "ollama.service not enabled"
  fi
else
  warnmsg "no ollama systemd unit found"
fi
if [[ -f /etc/systemd/system/ollama.service.d/override.conf ]] \
  && grep -q 'OLLAMA_CONTEXT_LENGTH=32768' /etc/systemd/system/ollama.service.d/override.conf \
  && grep -q 'OLLAMA_FLASH_ATTENTION=1' /etc/systemd/system/ollama.service.d/override.conf \
  && grep -q 'OLLAMA_KV_CACHE_TYPE=q8_0' /etc/systemd/system/ollama.service.d/override.conf \
  && grep -q 'OLLAMA_NUM_PARALLEL=1' /etc/systemd/system/ollama.service.d/override.conf \
  && ! grep -q 'OLLAMA_HOST=' /etc/systemd/system/ollama.service.d/override.conf; then
  pass "drop-in sets 32k default, Flash Attention, Q8_0 KV cache, NUM_PARALLEL=1, no OLLAMA_HOST"
else
  warnmsg "ollama drop-in missing required inference settings (see install/ollama/override.conf)"
fi
if have_cmd systemctl; then
  oenv="$(systemctl show ollama -p Environment --no-pager 2>/dev/null || true)"
  printf '%s' "$oenv" | grep -q 'OLLAMA_FLASH_ATTENTION=1' \
    && printf '%s' "$oenv" | grep -q 'OLLAMA_KV_CACHE_TYPE=q8_0' \
    && printf '%s' "$oenv" | grep -q 'OLLAMA_NUM_PARALLEL=1' \
    && pass "running ollama.service has Flash Attention, Q8_0 KV cache, NUM_PARALLEL=1" \
    || warnmsg "running ollama.service env does not yet include the Q8_0 inference settings (restart required)"
fi
if have_cmd curl && curl -fsS http://127.0.0.1:11434/api/tags >/dev/null 2>&1; then
  tags="$(curl -fsS http://127.0.0.1:11434/api/tags 2>/dev/null)"
  printf '%s' "$tags" | grep -q '"inkling-2-mini:16k"' && pass "tag inkling-2-mini:16k present" || warnmsg "tag inkling-2-mini:16k missing"
  show16="$(curl -fsS http://127.0.0.1:11434/api/show -d '{"model":"inkling-2-mini:16k"}' 2>/dev/null || true)"
  if printf '%s' "$show16" | grep -q 'num_ctx[[:space:]]*16384'; then
    pass "inkling-2-mini:16k num_ctx=16384"
  else
    warnmsg "inkling-2-mini:16k num_ctx not 16384 (show: ${show16:0:120})"
  fi
  if printf '%s' "$tags" | grep -q '"qwen3.8:27b-q8_0-128k"'; then
    showq="$(curl -fsS http://127.0.0.1:11434/api/show -d '{"model":"qwen3.8:27b-q8_0-128k"}' 2>/dev/null || true)"
    if printf '%s' "$showq" | grep -q 'Q8_0' && printf '%s' "$showq" | grep -q 'num_ctx[[:space:]]*131072'; then
      pass "tag qwen3.8:27b-q8_0-128k is Q8_0 with num_ctx=131072"
    else
      warnmsg "qwen3.8:27b-q8_0-128k present but quantization/num_ctx not verified"
    fi
  else
    warnmsg "qwen3.8:27b-q8_0-128k not pulled (optional, workstation only)"
  fi
  printf '%s' "$tags" | grep -q '"qwen3.8:27b"' && warnmsg "leftover qwen3.8:27b tag still installed (not the Q8_0 model)"
else
  warnmsg "ollama model tags not verifiable (server unreachable)"
fi

# Magnitude
MAG_CMD="$HOME/.magnitude/bin/magnitude"
have_cmd "$MAG_CMD" || MAG_CMD="$(command -v magnitude 2>/dev/null || true)"
if [[ -n "$MAG_CMD" ]]; then
  mag_v="$("$MAG_CMD" --version 2>/dev/null | head -n1)"
  pass "magnitude CLI available ($mag_v)"
else
  warnmsg "magnitude CLI not installed/on PATH"
fi
if [[ -f "$HOME/.config/systemd/user/magnitude.service" ]]; then
  pass "magnitude systemd user unit present"
else
  warnmsg "magnitude systemd user unit not found"
fi
if have_cmd curl; then
  if curl -fsS "http://127.0.0.1:10100/inference/v1/models" >/dev/null 2>&1; then
    pass "Magnitude inference API reachable on loopback:10100"
  else
    warnmsg "Magnitude not reachable on localhost:10100 (service may not be running)"
  fi
fi
if [[ -f "$HOME/.magnitude/config.json" ]]; then
  if grep -q '"enabled": true' "$HOME/.magnitude/config.json"; then
    grep -q '"apiKey"' "$HOME/.magnitude/config.json" \
      && pass "Magnitude network access enabled with API key" \
      || failmsg "Magnitude network access enabled but no API key set"
  else
    pass "Magnitude network access disabled (loopback only)"
  fi
  if grep -q '"autoDownloadUpdates": true' "$HOME/.magnitude/config.json"; then
    warnmsg "Magnitude autoDownloadUpdates is true (unattended updates enabled; consider false)"
  else
    pass "Magnitude autoDownloadUpdates disabled"
  fi
fi
if have_cmd node && [[ -f "$LIVE_OC/opencode.json" ]]; then
  node -e "
    const j = JSON.parse(require('fs').readFileSync(process.argv[1],'utf8'));
    const m = (j.providers && j.providers.magnitude) || (j.provider && j.provider.magnitude);
    if (!m || !m.models) process.exit(1);
    const q = m.models['qwen4-35b-a3b:iq2s'];
    if (!q || !String(q.modelID || '').startsWith('hf:ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/')) process.exit(2);
    console.log(Object.keys(m.models).length);
  " "$LIVE_OC/opencode.json" >/tmp/dotfiles-verify-magnitude.txt 2>/dev/null && {
    n="$(cat /tmp/dotfiles-verify-magnitude.txt)"
    pass "OpenCode provider 'magnitude' present ($n models, Qwen4 full modelID)"
  } || warnmsg "OpenCode provider 'magnitude' missing or Qwen4 modelID incomplete in $LIVE_OC/opencode.json"
fi

# Optional llama.cpp Muse Glimmer 1.5 30B backend (separate from Magnitude/Ollama)
LM_WRAPPER="$HOME/.local/bin/llama-muse"
LM_BASE="$HOME/.local/share/llama.cpp/b13517"
LM_MODELS="$HOME/.local/share/llama.cpp/models/muse-glimmer-1.5-30b"
if [[ -x "$LM_WRAPPER" ]]; then
  pass "optional llama.cpp Muse backend wrapper present: $LM_WRAPPER"
  LM_OK=1
  if [[ -x "$LM_BASE/llama-b13517/llama-server" ]] \
     && [[ -f "$LM_BASE/cudart-llama-b13517-bin-ubuntu-cuda-13.5-x64/libcudart.so.13" ]] \
     && grep -q '8aa6d2de17b99114775652789a0fad7c257f043f620bbb9494b76441b7692411' "$LM_BASE/.installed-sha256" 2>/dev/null \
     && grep -q '6061ad7995cd6db878c0930040df9c8032ec58c29d000acd8ca67fc5c294084e' "$LM_BASE/.installed-sha256" 2>/dev/null; then
    pass "llama.cpp b13517 official binaries and SHA-256 marker present"
  else
    failmsg "llama.cpp b13517 install incomplete or SHA-256 marker missing under $LM_BASE"
    LM_OK=0
  fi
  for pair in \
    "Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf:15686273440" \
    "dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf:1883980192"; do
    f="${pair%%:*}"; want="${pair##*:}"
    got="$(stat -Lc '%s' "$LM_MODELS/$f" 2>/dev/null || echo missing)"
    if [[ "$got" == "$want" ]]; then
      pass "Muse model file present with expected size: $f"
    else
      failmsg "Muse model file missing or wrong size: $LM_MODELS/$f (got $got, want $want)"
      LM_OK=0
    fi
  done
  if [[ -f "$HOME/.config/systemd/user/llama-muse.service" ]]; then
    pass "llama-muse systemd user unit present"
    if have_cmd systemctl && systemctl --user is-enabled llama-muse.service >/dev/null 2>&1; then
      warnmsg "llama-muse.service is enabled at boot (would consume GPU and can block default Qwen4; manual start is safer)"
    else
      pass "llama-muse.service not enabled at boot (manual switch)"
    fi
  else
    failmsg "llama-muse systemd user unit missing"
    LM_OK=0
  fi
  if have_cmd node && [[ -f "$LIVE_OC/opencode.json" ]]; then
    node - "$LIVE_OC/opencode.json" <<'NODE' >/tmp/dotfiles-verify-llamacpp.txt 2>/dev/null || true
const fs = require('fs');
const j = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const l = (j.providers && j.providers.llamacpp) || (j.provider && j.provider.llamacpp);
const d = j.model || '';
if (!l || !l.models) process.exit(1);
if (!l.settings || l.settings.baseURL !== 'http://127.0.0.1:10101/v1') process.exit(2);
const m = l.models['muse-glimmer-1.5-30b'];
if (!m || !m.limit || m.limit.context !== 65536) process.exit(3);
console.log(JSON.stringify({ defaultModel: d, models: Object.keys(l.models) }));
NODE
    out="$(cat /tmp/dotfiles-verify-llamacpp.txt 2>/dev/null || true)"
    if node -e "const d=JSON.parse(process.argv[1]); if(!d.models.includes('muse-glimmer-1.5-30b'))process.exit(1);" "$out" 2>/dev/null; then
      pass "OpenCode provider 'llamacpp' present (muse model, loopback:10101, 64K context)"
      if node -e "process.exit(JSON.parse(process.argv[1]).defaultModel==='magnitude/qwen4-35b-a3b:iq2s'?0:1)" "$out"; then
        pass "OpenCode default remains Magnitude Qwen4 (512K)"
      else
        warnmsg "OpenCode default model is not magnitude/qwen4-35b-a3b:iq2s: $(node -e "console.log(JSON.parse(process.argv[1]).defaultModel)" "$out" 2>/dev/null)"
      fi
    else
      failmsg "OpenCode provider 'llamacpp' missing or misconfigured in $LIVE_OC/opencode.json"
      LM_OK=0
    fi
  fi
  if have_cmd curl && curl -fsS --max-time 2 http://127.0.0.1:10101/health >/dev/null 2>&1; then
    pass "llama.cpp Muse API reachable on loopback:10101"
  else
    pass "llama.cpp Muse API not running (expected while Magnitude/Qwen4 is the active backend)"
  fi
else
  warnmsg "optional llama.cpp Muse backend not installed (run LLAMA_MUSE_INSTALL=1 ./install/install.sh)"
fi

# Native subagents (six managed agents, least-privilege permissions)
MANAGED_AGENTS="$MANAGED_OC/agents"
AGENT_NAMES=(architect developer reviewer security tester researcher)
if [[ -d "$MANAGED_AGENTS" ]]; then
  agents_ok=0
  for a in "${AGENT_NAMES[@]}"; do
    src="$MANAGED_AGENTS/$a.md"
    dst="$LIVE_OC/agents/$a.md"
    [[ -f "$src" ]] || { failmsg "agent definition missing from repo: $a"; continue; }
    grep -q '^mode: subagent$' "$src" \
      && pass "agent $a: mode=subagent" \
      || failmsg "agent $a: missing 'mode: subagent'"
    grep -q '^description: .*' "$src" \
      && pass "agent $a: description present" \
      || failmsg "agent $a: description missing"
    grep -q 'effect: deny' "$src" \
      && pass "agent $a: deny rules present" \
      || failmsg "agent $a: no deny rules"
    if [[ -L "$dst" ]] && [[ "$(readlink -f "$dst" || true)" == "$(readlink -f "$src")" ]]; then
      agents_ok=$((agents_ok+1))
    else
      warnmsg "agent $a not symlinked into ~/.config/opencode/agents"
    fi
  done
  if (( agents_ok == ${#AGENT_NAMES[@]} )); then
    pass "all ${#AGENT_NAMES[@]} managed agents linked into ~/.config/opencode/agents"
  fi
else
  warnmsg "no managed agents directory at $MANAGED_AGENTS"
fi

# Email MCP (Outlook)
EMCP="$HOME/.local/bin/email-mcp"
if [[ -x "$EMCP" ]]; then
  pass "email-mcp binary present at $EMCP"
  if have_cmd python3 && "$EMCP" selfcheck >/dev/null 2>&1; then
    pass "email-mcp selfcheck passed (gates, builders, parsing)"
  else
    failmsg "email-mcp selfcheck failed"
  fi
else
  failmsg "email-mcp binary missing at $EMCP"
fi
if [[ -d "$HOME/.config/opencode/secrets" ]]; then
  perms="$(stat -c '%a' "$HOME/.config/opencode/secrets" 2>/dev/null || echo '?')"
  [[ "$perms" == "700" ]] && pass "secrets dir is 0700" || failmsg "secrets dir perms are $perms (expected 700)"
  for f in outlook-tokens.json outlook-config.json; do
    if [[ -f "$HOME/.config/opencode/secrets/$f" ]]; then
      fperms="$(stat -c '%a' "$HOME/.config/opencode/secrets/$f" 2>/dev/null || echo '?')"
      [[ "$fperms" == "600" ]] && pass "$f is 0600" || failmsg "$f perms are $fperms (expected 600)"
    fi
  done
else
  warnmsg "secrets dir not created yet (~/.config/opencode/secrets; email-mcp login creates it)"
fi
if have_cmd node && [[ -f "$LIVE_OC/opencode.json" ]]; then
  node - "$LIVE_OC/opencode.json" <<'NODE' >/tmp/dotfiles-verify-email.txt 2>/dev/null || true
import fs from 'node:fs';
const j = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const srv = (j.mcp && j.mcp.servers && j.mcp.servers['email-mcp']) || null;
const perms = Array.isArray(j.permissions) ? j.permissions : [];
const ask = perms.filter(r => r.action && r.action.startsWith('email_mcp_') && r.effect === 'ask').map(r => r.action);
const allow = perms.filter(r => r.action && r.action.startsWith('email_mcp_') && r.effect === 'allow').map(r => r.action);
console.log(JSON.stringify({ present: !!srv, disabled: !!(srv && srv.disabled), ask, allow }));
NODE
  out="$(cat /tmp/dotfiles-verify-email.txt 2>/dev/null || echo '{}')"
  if node -e "const d=JSON.parse(process.argv[1]); if(!d.present)process.exit(1); if(!d.disabled)process.exit(2); if(d.ask.length!==5)process.exit(3); if(d.allow.length<6)process.exit(4); if(d.ask.includes('email_mcp_email_shutdown')||d.allow.includes('email_mcp_email_shutdown'))process.exit(5);" "$out"; then
    pass "email-mcp configured in opencode.json: present, disabled by default, 5 ask-gated write tools, read tools allowed, no stale shutdown rule"
  else
    failmsg "email-mcp opencode.json entry incomplete: $out"
  fi
else
  warnmsg "cannot verify email-mcp opencode.json entry (node or config missing)"
fi

# Pi-hole DNS client — user-level scripts live in ~/.local/bin (canonical),
# the fixed-operation wrappers stay root-owned in /usr/local/sbin.
PFAIL=0
for bin in "$HOME/.local/bin/pihole-on" "$HOME/.local/bin/pihole-status" "$HOME/.local/bin/pihole-dns-guard" \
           "$HOME/.local/bin/pihole-ui" "$HOME/.local/bin/pihole-password" "$HOME/.local/bin/pihole-trust" \
           /usr/local/sbin/pihole-dns-apply /usr/local/sbin/pihole-dns-restore; do
  if [[ -x "$bin" ]]; then pass "$bin installed"; else warnmsg "$bin missing"; PFAIL=1; fi
done
if ls /usr/local/bin/pihole-* >/dev/null 2>&1; then
  warnmsg "legacy /usr/local/bin/pihole-* copies still present — re-run install/pihole.sh to migrate"
fi
# The user unit's ExecStart is authoritative; it may point at a user-local
# guard copy (~/.local/bin) installed without sudo between installer runs.
if exec_bin="$(systemctl --user show -p ExecStart --value pihole-dns-guard.service 2>/dev/null \
     | sed -E 's/^.*path=([^; ]+).*$/\1/')"; then
  if [[ -x "${exec_bin#\@}" && "$exec_bin" == *"pihole-dns-guard"* ]]; then
    pass "guard unit ExecStart target executable: $exec_bin"
  else
    warnmsg "guard unit ExecStart target missing or unexpected: ${exec_bin:-<none>}"; PFAIL=1
  fi
fi
if [[ -L "$HOME/.local/bin/pihole-off" && "$(readlink "$HOME/.local/bin/pihole-off")" == pihole-on ]]; then
  pass "pihole-off symlinked to pihole-on"
else
  warnmsg "pihole-off missing (expected symlink to pihole-on)"; PFAIL=1
fi
if [[ -f /etc/pihole-dns.conf ]]; then
  # The config is sourced by shells: must parse and define PIHOLE_IP.
  if bash -c '. /etc/pihole-dns.conf; [ -n "${PIHOLE_IP:-}" ]' >/dev/null 2>&1; then
    pass "/etc/pihole-dns.conf present and sources cleanly (PIHOLE_IP set)"
  else
    failmsg "/etc/pihole-dns.conf does not source cleanly (quoting bug?)"
  fi
  grep -q '^PIHOLE_UI_PORT=' /etc/pihole-dns.conf \
    && pass "PIHOLE_UI_PORT set (local dashboard tunnel port)" \
    || warnmsg "PIHOLE_UI_PORT missing from /etc/pihole-dns.conf — re-run install/pihole.sh"
  grep -q '^PIHOLE_REMOTE_PORT=' /etc/pihole-dns.conf \
    && pass "PIHOLE_REMOTE_PORT set (Pi HTTPS tunnel port)" \
    || warnmsg "PIHOLE_REMOTE_PORT missing from /etc/pihole-dns.conf — re-run install/pihole.sh"
else
  warnmsg "/etc/pihole-dns.conf missing"
fi
if sudo -n -l -l /usr/local/sbin/pihole-dns-apply 2>/dev/null | grep -q '!authenticate'; then
  pass "sudoers drop-in 90-pihole-client grants the pihole-dns wrappers (passwordless)"
else
  warnmsg "sudoers drop-in 90-pihole-client not active — pihole-on would prompt for a password"
fi
if systemctl --user is-enabled pihole-dns-guard.timer >/dev/null 2>&1 \
   && systemctl --user is-active pihole-dns-guard.timer >/dev/null 2>&1; then
  pass "pihole-dns-guard.timer enabled and active (user unit)"
else
  warnmsg "pihole-dns-guard.timer not enabled — install/pihole.sh enables it"
fi
if [ -f "$HOME/.config/systemd/user/pihole-ui-tunnel.service" ] \
   && grep -q -- '-L 127.0.0.1:' "$HOME/.config/systemd/user/pihole-ui-tunnel.service" \
   && grep -q 'Restart=always' "$HOME/.config/systemd/user/pihole-ui-tunnel.service" \
   && grep -q 'RestartMaxDelaySec=60' "$HOME/.config/systemd/user/pihole-ui-tunnel.service"; then
  pass "pihole-ui-tunnel.service installed (loopback-only, supervised restart with backoff)"
else
  warnmsg "pihole-ui-tunnel.service missing or malformed — re-run install/pihole.sh"
fi
if systemctl --user is-enabled pihole-ui-tunnel.service >/dev/null 2>&1; then
  pass "pihole-ui-tunnel.service enabled (user unit)"
else
  warnmsg "pihole-ui-tunnel.service not enabled — install/pihole.sh enables it"
fi
if grep -q "^Host raspi$" "$HOME/.ssh/config" 2>/dev/null; then
  pass "ssh alias 'raspi' present"
else
  warnmsg "ssh alias 'raspi' missing (dashboard tunnel)"
fi
(( PFAIL )) && warnmsg "Pi-hole client incomplete — run install/pihole.sh"

# Secret hygiene (paths only, no content)
[[ -f "$LIVE_OC/service.json" ]] && pass "local OpenCode service.json present (untracked/local secret-bearing file expected)" || true
[[ -f "$HOME/.config/omniroute/omniroute.env" ]] && warnmsg "private OmniRoute env file exists (ensure chmod 600, never commit)" || pass "no ~/.config/omniroute/omniroute.env found (credentials not configured yet, expected)"

# Secret scanning setup: Gitleaks binary, config and tracked Git hooks
GL_BIN="$(command -v gitleaks 2>/dev/null || true)"
if [[ -z "$GL_BIN" && -x "$HOME/.local/bin/gitleaks" ]]; then
  GL_BIN="$HOME/.local/bin/gitleaks"
fi
if [[ -n "$GL_BIN" ]]; then
  gl_ver="$("$GL_BIN" version 2>/dev/null | head -n1 || true)"
  if [[ "$gl_ver" == "8.30.1" ]]; then
    pass "Gitleaks 8.30.1 available ($GL_BIN)"
  else
    warnmsg "Gitleaks version is '$gl_ver' (expected 8.30.1)"
  fi
else
  failmsg "Gitleaks not installed (run install/gitleaks.sh)"
fi
[[ -f "$REPO_ROOT/.gitleaks.toml" ]] && pass "Gitleaks config .gitleaks.toml present" || failmsg "Gitleaks config .gitleaks.toml missing"
if [[ -x "$REPO_ROOT/install/secret-scan.sh" && -x "$REPO_ROOT/install/git-hooks/pre-commit" && -x "$REPO_ROOT/install/git-hooks/pre-push" ]]; then
  pass "secret scan script and tracked Git hooks are executable"
else
  failmsg "secret scan script or tracked Git hooks missing/not executable"
fi
if have_cmd git && [[ -d "$REPO_ROOT/.git" ]]; then
  hooks_path="$(git -C "$REPO_ROOT" config --get core.hooksPath || true)"
  if [[ "$hooks_path" == "install/git-hooks" ]]; then
    pass "tracked Git hooks active (core.hooksPath=install/git-hooks)"
  else
    failmsg "core.hooksPath is '${hooks_path:-unset}' (expected install/git-hooks; run install/gitleaks.sh)"
  fi
fi

# Repo hygiene: no secret-bearing files may be tracked in the dotfiles repository
if have_cmd git && [[ -d "$REPO_ROOT/.git" ]]; then
  if tracked_secrets="$(git -C "$REPO_ROOT" ls-files | grep -Ei '(^|/)(secrets?/|\.env|\.env\.|outlook-tokens|outlook-config|.*\.key$|.*\.pem$)' || true)"; then
    if [[ -n "$tracked_secrets" ]]; then
      failmsg "repo tracks secret-bearing paths: $tracked_secrets"
    else
      pass "no secret-bearing files tracked in dotfiles repo"
    fi
  fi
fi

if (( fail )); then
  warn "Verification completed with issues"
  exit 1
fi
ok "Verification checks passed (review warnings for manual/runtime items)"
