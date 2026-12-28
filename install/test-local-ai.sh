#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
node --test install/ollama/test-mimo.mjs install/test-merge.mjs install/strata/test-plugin.mjs
python3 -B -m unittest discover -s install/strata
python3 -m json.tool .config/opencode/opencode.json >/dev/null
shellcheck -S error install/{magnitude,ollama,opencode,verify,test-local-ai}.sh
