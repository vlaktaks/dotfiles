# dotfiles

Personal Omarchy/Arch Linux dotfiles managed for reproducible setup (contents of `~/.dotfiles`), including shell/editor configuration and a native OpenCode integration for:

- **Ponytail** (lazy/scope-disciplined coding plugin + bundled skills/commands)
- **OmniRoute** (AI gateway/provider integration for OpenCode)
- **Ollama** (local model server: NVIDIA CUDA, localhost-only API, systemd startup, model-specific context tags)
- **Graphify** (knowledge-graph skill/integration)
- **Linux-Security-Check** (read-only Linux security, malware, Omarchy plugin, supply-chain, update, and privacy audits)
- **Addy Osmani agent skills** (complete upstream `skills/` collection, installed globally for OpenCode)
- **Prompt Optimizer** (`github/awesome-copilot` `prompt-optimizer` skill, pinned commit): global `/prompt` command that turns any task or draft into a finished, ready-to-send prompt. It generates and improves prompts but never executes them, and uses the local Magnitude Qwen4 35B-A3B (IQ2_S) model only — no external AI APIs, keys, or paid services.
- **Email MCP** (on-demand Outlook via Microsoft Graph device-code OAuth, hard confirmation gates, disabled by default)

**Defaults:** [Folio](https://github.com/omacom/folio) is the file manager (Omarchy default). Super+Shift+F and directory MIME types open Folio.

Repository: https://github.com/vlaktaks/dotfiles

## Fresh installation

On a fresh Omarchy (Arch-based) system:

```bash
git clone https://github.com/vlaktaks/dotfiles.git ~/.dotfiles
cd ~/.dotfiles
./install/install.sh
```

Or clone elsewhere and copy/symlink so the repository lives at `~/.dotfiles`, then run the installer from that repository path.

The installer is **idempotent** and safe to re-run. It:

1. Detects the environment (Arch/Omarchy expected) and checks core dependencies.
2. Ensures `~/.dotfiles` points to this repository when possible (without breaking an existing different setup).
3. Creates required directories (`~/.config/opencode`, skills/commands dirs, etc.).
4. Merges managed OpenCode configuration **non-destructively** (preserves existing providers/models/plugins/permissions/settings where present).
5. Links managed OpenCode instructions, skills and commands (including the global `/prompt` command) from this repo into `~/.config/opencode`.
6. Validates the Linux-Security-Check skill structure and installs/configures Ponytail, OmniRoute, and Graphify integrations, and verifies the Ollama setup (best effort, with clear warnings when manual action is needed).
7. Installs the **Email MCP** server (`~/.local/bin/email-mcp`), creates the private secrets dir (`~/.config/opencode/secrets`, 0700), and merges the disabled-by-default `email-mcp` MCP server and its read-allow/write-ask permission rules into `opencode.json`.
8. Installs pinned **Gitleaks 8.30.1** into `~/.local/bin` from the official GitHub release with SHA-256 verification and activates the tracked Git hooks (`core.hooksPath=install/git-hooks`). An independent GitHub Actions workflow (`.github/workflows/secret-scan.yml`, `contents: read` only) runs the same scanner on pushes and pull requests.
9. Verifies key files/links and prints a summary.

> **Note:** Some steps may require network access (npm/PyPI/git upstreams) and may take time on first run. The installer avoids unnecessary `sudo` and does not install packages that are already present.

## Activate Bash configuration

If an existing `~/.bashrc` is present, back it up before replacing it with the symlink:

```bash
mv ~/.bashrc ~/.bashrc.bak
ln -s ~/.dotfiles/.bashrc ~/.bashrc
```

The repository-managed `.bashrc` loads Omarchy defaults when available and then applies my personal Bash configuration.

## Link configuration files

To match the current setup, link the following paths into `~/.config` (back up any existing targets first if needed):

```bash
mkdir -p ~/.config/kitty ~/.config/lazygit ~/.config/hypr ~/.config/omarchy

ln -sfn ~/.dotfiles/.config/nvim ~/.config/nvim
ln -sfn ~/.dotfiles/.config/kitty ~/.config/kitty
ln -sfn ~/.dotfiles/.config/blesh ~/.config/blesh
ln -sfn ~/.dotfiles/.config/lazygit/config.yml ~/.config/lazygit/config.yml

# Hyprland / Omarchy
ln -sf ~/.dotfiles/.config/hypr/bindings.lua ~/.config/hypr/bindings.lua
ln -sf ~/.dotfiles/.config/hypr/looknfeel.lua ~/.config/hypr/looknfeel.lua
ln -sf ~/.dotfiles/.config/omarchy/shell.json ~/.config/omarchy/shell.json
ln -sf ~/.dotfiles/.config/mimeapps.list ~/.config/mimeapps.list
ln -sf ~/.dotfiles/.config/starship.toml ~/.config/starship.toml

# Individual Kitty files (alternative to linking the whole directory)
# ln -sf ~/.dotfiles/.config/kitty/kitty.conf ~/.config/kitty/kitty.conf
# ln -sf ~/.dotfiles/.config/kitty/user.conf ~/.config/kitty/user.conf
# ln -sf ~/.dotfiles/.config/kitty/paste_handler.py ~/.config/kitty/paste_handler.py
```

Additional files in `.config/` are included in this repository; link any others you use in the same way. Adjust paths if your clone location differs; the OpenCode installer uses the repository path you run it from.

## Rundfunk-inspired motion effects

This repository includes a coordinated, restrained motion-effects setup for Kitty, Bash, and Neovim inspired by the Rundfunk palette (`#D6B45A` gold, cyan accents, red for errors where applicable).

> **Path note:** examples above use `~/.dotfiles`. Ensure `~/.dotfiles` (and your `~/.config/*` symlinks) point to the actual clone of this repository you intend to use; the active Kitty config must load `kitty.conf` and have the `shaders/` directory available from that config location.

### Kitty

- **Config:** `.config/kitty/kitty.conf`
- **Native cursor trail (text cursor):** enabled with restrained, visible settings and gold `cursor_trail_color` (`#D6B45A`). The trail follows the terminal text cursor (not the mouse pointer), so test it in apps that move the text cursor (e.g. Neovim or cursor movement in the shell).
- **Bell/visual feedback:** audio bell and visual bell flashes are disabled (`enable_audio_bell no`, `visual_bell_duration 0.0`, `visual_bell_color none`, `window_alert_on_bell no`) to avoid distracting full-window flashes (including on ordinary commands). BEL-based completion feedback is intentionally not emitted.
- **Custom shader pipelines (kept for compatible environments):** `.config/kitty/shaders/`
  - `bell-pulse.pipeline` / `bell-pulse.slang`: subtle gold feedback on `bell-in-window`
  - `focus-glow.pipeline` / `focus-glow.slang`: brief cyan accent on `os-window-focus-in` and `tab-change`
  - `cursor-trail-motion-blur` (shipped Kitty shader name) can be used for smoother cursor trails
- **Loading/activation:** custom `.slang` shaders require `shader-slang` (`slangc`) to compile. Because `slangc` may not be installed (and this repo does not install system packages), `custom_shaders` is commented out by default in `kitty.conf`. Uncomment the `custom_shaders` line when `slangc` is available to enable shader-based effects. Shader pipelines resolve from the Kitty config `shaders/` directory, so `~/.config/kitty` must expose both `kitty.conf` and `shaders/`.
- **Reload:** after config/symlink changes, reload Kitty config (`Ctrl+Shift+F5` by default, or `kitty @ load-config` if remote control is available) or restart Kitty windows to apply changes.

### Bash

- **Config:** `.bashrc`
- **Behavior:** a lightweight `PROMPT_COMMAND` hook remains integrated without replacing existing prompt hooks (captures `$?` first, skips the initial prompt, preserves exit status) but intentionally does **not** emit BEL, so ordinary command completion does not trigger visual-bell flashes.
- **Directory listings (eza, compact):** `ls`, `ll`, `l`, `la`, `lsa`, `lt`, `lta`, and the `code` shortcut use a single compact `eza` style with **Nerd Font icons only** and filenames (`--icons=always --group-directories-first`), with **no permissions/sizes/dates/owners/headers**. `ll` and `l` match `ls` (compact, not long format); `la`/`lsa` include hidden files; `lt`/`lta` are compact tree listings. Omarchy-provided eza aliases are overridden in `~/.bashrc` to keep one authoritative style (no mixed GNU `ls`/`eza` flags). Colors follow terminal/`eza` defaults for the active theme. No custom `cd` function is defined (Bash's builtin `cd` behavior is preserved; changing directories does not auto-list contents).
- **Dependency:** `eza` (installed via the system package manager, e.g. on Arch/Omarchy). If `eza` is unavailable, `.bashrc` falls back to GNU `ls`-based aliases.
- **Runtime note:** existing interactive shells must be restarted or run `source ~/.bashrc` to load changes.

### ble.sh (Bash syntax highlighting)

- **Program (outside repo):** [ble.sh](https://github.com/akinomyoga/ble.sh) (Bash Line Editor) provides interactive command-line syntax highlighting and line-editing enhancements.
- **Version/selection:** use a maintained ble.sh 0.4 devel/nightly build (not the outdated stable 0.3.4 release). In this environment, `blesh-git` 0.4.0-devel4+15294275 was installed to `~/.local/share/blesh` (user-level). Upstream currently distributes 0.4 as devel/nightly builds.
- **Install (reproducible):**
  - **Arch/AUR (preferred on Omarchy):** install `blesh-git` via an AUR helper, e.g. `yay -S blesh-git` (or `paru -S blesh-git`). This installs ble.sh to `/usr/share/blesh/ble.sh` (package-managed, outside this repo). Review the AUR package/build before installing.
  - **User-level (no root required):** install to `~/.local/share/blesh/ble.sh` (outside this repo), e.g. from the upstream nightly tarball as documented by ble.sh:
    - `curl -L https://github.com/akinomyoga/ble.sh/releases/download/nightly/ble-nightly.tar.xz | tar xJf -`
    - `bash ble-nightly/ble.sh --install ~/.local/share`
- **Repository config (authoritative):** `.config/blesh/init.sh` (theme-matched `ble-face` settings). Link `~/.config/blesh` to this dotfiles config as shown above; `.bashrc` passes it to ble.sh via `--rcfile` when available.
- **Bash integration:** `.bashrc` sources ble.sh for interactive Bash sessions only (checks TTY and readable install paths: `/usr/share/blesh/ble.sh`, `${XDG_DATA_HOME:-~/.local/share}/blesh/ble.sh`) with `--attach=none` early in interactive startup and `ble-attach` at the very end. Missing installations are skipped gracefully without breaking Bash startup. Existing Omarchy/Starship initialization, `PROMPT_COMMAND` hooks/order, exit-status handling, aliases/functions/PATH/completions, and non-BEL terminal behavior are preserved. Inline auto-suggestions are disabled (`complete_auto_complete=`) to keep input clean; syntax highlighting is the primary feature.
- **Palette (mapped to active Kitty/Rundfunk theme):** faces in `.config/blesh/init.sh` use the active theme colors as source of truth (e.g. fg `#d7dde8`, bg `#101216`, muted `#3a4352`/`#8b98aa`, cyan/blue accents `#59d9e6`/`#56e6d8`, green strings/valid files `#7ee787`, yellow vars `#ffd479`, magenta keywords/escapes `#ff6ac1`, red errors/invalid `#ff5c7a`, gold functions `#d6b45a`) with restrained, readable styling (no bright full-background error flashes). Actual on-screen colors/rendering require interactive Kitty verification.

### Neovim

- **Plugin manager/config:** LazyVim + `lazy.nvim` (`.config/nvim/init.lua`, `.config/nvim/lua/config/lazy.lua`, plugin specs in `.config/nvim/lua/plugins/`)
- **Animations:** `nvim-mini/mini.animate` (`lua/plugins/mini-animate.lua`, `opts` as a function to avoid premature `require`) for cursor movement, scrolling, window resize, and window open/close with short timings. Snacks animated scrolling remains disabled (`snacks-animated-scrolling-off.lua`) to avoid overlap.
- **Transient highlights:** `rachartier/tiny-glimmer.nvim` (`lua/plugins/tiny-glimmer.lua`) for yank, paste, undo, and redo with short Rundfunk-inspired gold/cyan fades.
- **Requirements:** Neovim 0.10+ recommended for `tiny-glimmer.nvim`; `mini.animate` requires a recent Neovim/LazyVim setup. Plugins install/load via the existing lazy.nvim configuration (e.g. install missing plugins on startup or via Lazy).

### Notes

- Effects are event-driven/animated only while active (no background daemons, polling, or persistent CPU/GPU work when idle).
- No Kitty remote-control socket/network access or insecure permissions are enabled for these effects.
- Existing terminal/editor colors and configurations are preserved apart from the added motion-effect settings and plugin specs.

## OpenCode integration (native/global)

Managed via `./install/install.sh` (idempotent, non-destructive merge of existing OpenCode configuration).

### What gets installed

#### OpenCode (managed config/skills)
- **`opencode` vs `opencode --auto`:** plain `opencode` asks for approval on every permission rule with effect `ask` (for example `email_mcp_draft_new`, `send_draft`, `move_to_folder`, `delete_permanently`) and only runs explicitly allowed or already-approved actions; explicit `deny` rules always block. `opencode --auto` is the interactive CLI flag described by `opencode --help` as "Auto-approve permissions that are not explicitly denied": every `ask` rule is approved without prompting, while `deny` rules still block. Omarchy's agent launcher (`/usr/share/omarchy/bin/omarchy-agent`, used by the desktop/keybinding agent entry) starts `opencode --auto`, and the Omarchy bash alias `c` is `opencode --auto`; this preserves unattended automatic programming. It also means that if you manually enable the `email-mcp` server (disabled by default in `opencode.json`), its write/delete tools are auto-approved under `--auto` and rely only on the server's own hard confirmation gates (`confirm:true` / `PERMANENTLY DELETE`). This repo does not modify Omarchy system files, email permissions, or `--auto` behavior; launch plain `opencode` for prompt-on-ask email work.
- **Config:** managed merge into `~/.config/opencode/opencode.json` (keeps `update` behavior and existing settings; adds required plugin/provider entries without deleting others).
- **Global instructions:** `~/.config/opencode/AGENTS.md` symlinked to `.config/opencode/AGENTS.md` in this repo.
- **Global skills:** each managed skill directory in `.config/opencode/skills/` is symlinked into `~/.config/opencode/skills/<skill-name>/` so OpenCode can discover them in all projects.
- **Native subagents:** each managed `*.md` agent in `.config/opencode/agents/` is symlinked into `~/.config/opencode/agents/` (architect, developer, reviewer, security, tester, researcher).
- **Secrets/local state:** files like `~/.config/opencode/service.json` remain local and untracked.

#### Ponytail
- **Upstream:** https://github.com/DietrichGebert/ponytail (pinned in `sources/manifests/upstream.json`; curated source snapshot in `sources/ponytail/` for skills/plugin-reference reproducibility)
- **Plugin:** `@dietrichgebert/ponytail` declared in OpenCode `plugins` (OpenCode v2 config key) and installed globally via npm when possible.
- **Bundled skills exposed:** `ponytail`, `ponytail-review`, `ponytail-audit`, `ponytail-debt`, `ponytail-gain`, `ponytail-help` (symlinked from dotfiles-managed skills).
- **Commands/modes:** provided by the Ponytail OpenCode plugin (`/ponytail`, `/ponytail-review`, `/ponytail-audit`, `/ponytail-debt`, `/ponytail-gain`, `/ponytail-help`, modes including lite/full/ultra/off per upstream). Verify inside OpenCode after installation/restart.

#### OmniRoute
- **Upstream:** https://github.com/cheaper-inference/OmniRoute (pinned in manifest; npm package `omniroute`)
- **Installation:** global npm package `omniroute` (when npm is available).
- **OpenCode provider integration:** adds a non-destructive `provider.omniroute` entry in `~/.config/opencode/opencode.json` (OpenAI-compatible provider via `@ai-sdk/openai-compatible`, default local base URL `http://localhost:20128/v1`, placeholder API key `sk_omniroute` for local setups). Existing providers and model choices are preserved.
- **Service:** creates `~/.config/systemd/user/omniroute.service` if missing (portable `ExecStart`, not auto-enabled/started by default). Manage with:
  - `systemctl --user daemon-reload`
  - `systemctl --user start omniroute`
  - `systemctl --user enable omniroute` (to start automatically, when appropriate)
  - `systemctl --user status omniroute`
  - logs via `journalctl --user -u omniroute -f`

#### Ollama

- **Upstream:** https://github.com/ollama/ollama (pinned in `sources/manifests/upstream.json`; latest stable at pin time: v0.40.18)
- **Installation:** the installer verifies a **single** existing installation (official `install.sh`, manual tarball into `/usr/bin`, or the Arch `ollama` package) and never adds a second method or overwrites an existing unit. On a fresh system, install Ollama first with exactly one method (requires sudo), then re-run the dotfiles installer:
  - official installer (recommended, creates the `ollama` user, unit, and `/usr/share/ollama` model store): `curl -fsSL https://ollama.com/install.sh | sh`
  - manual tarball: `curl -L https://ollama.com/download/ollama-linux-amd64.tgz | sudo tar -C / -xz`
  - or `sudo pacman -S ollama` when the packaged version is acceptable
- **Service:** system unit (`/etc/systemd/system/ollama.service` or the package-shipped unit) plus `install/ollama/override.conf`. The API stays bound to `127.0.0.1:11434` (do not set `OLLAMA_HOST`). The installer enables the service when possible and does not restart it.
- **Drop-in (official env vars, Ollama 0.40.18):** `OLLAMA_CONTEXT_LENGTH=32768` remains the global default so models without their own `num_ctx` stay small. `OLLAMA_FLASH_ATTENTION=1`, `OLLAMA_KV_CACHE_TYPE=q8_0` (global; FAQ requires Flash Attention for quantized KV cache), and `OLLAMA_NUM_PARALLEL=1` (parallel slots multiply context memory). GPU/CPU split is left to Ollama; `num_gpu` is not set.
- **Precedence:** a request `options.num_ctx` beats Modelfile `PARAMETER num_ctx`, which beats `OLLAMA_CONTEXT_LENGTH`. OpenCode does not send `num_ctx`, so the Modelfile value is what a tag actually loads.
- **Model-specific context:** `inkling-2-mini:16k` pins Inkling 2 Mini to 16384 tokens. `qwen3.8:27b-q8_0-128k` is created from `sources/ollama/qwen3.8-27b-q8_0-128k.Modelfile` (`FROM qwen3.8:27b-q8_0` / `PARAMETER num_ctx 131072`) and shares the registry blobs. The old `qwen3.8:27b` tag is Q4_K_M, not Q8_0; do not treat it as the Q8 model.
- **Model downloads are optional and manual.** The installer never downloads or deletes weights, and the 27B model is not a Raspberry Pi dependency:
  - `ollama pull inkling-2-mini`, then re-run `./install/install.sh` (creates `inkling-2-mini:16k`) — or `ollama create inkling-2-mini:16k -f -` with `FROM inkling-2-mini:latest` and `PARAMETER num_ctx 16384`
  - Workstation only: `ollama pull qwen3.8:27b-q8_0` (~30 GB), then re-run the installer or `ollama create qwen3.8:27b-q8_0-128k -f sources/ollama/qwen3.8-27b-q8_0-128k.Modelfile`
  - After the Q8_0 tag is verified: `ollama rm qwen3.8:27b` removes the old Q4 tag. Do not remove Inkling or other models.
- **OpenCode:** native discovery still lists every local completion model as `ollama/*`. The managed config adds a V2 `providers.ollama` limit of 131072/16384 for `qwen3.8:27b-q8_0-128k` only (no custom package, so Inkling and other local models stay) and disables the base `qwen3.8:27b-q8_0` tag so its 256K trained context is not offered. The deprecated `provider` key is not used for this entry. The installer sets the live default model to the 128k tag only when that tag is installed and the current default is unset or `ollama/qwen3.8:27b`.
- **Apply the drop-in (sudo):** `sudo mkdir -p /etc/systemd/system/ollama.service.d && sudo cp install/ollama/override.conf /etc/systemd/system/ollama.service.d/override.conf && sudo systemctl daemon-reload && sudo systemctl restart ollama`
- **Rollback:** restore the previous drop-in (32k only), `ollama rm qwen3.8:27b-q8_0-128k`, and set `model` back in `~/.config/opencode/opencode.json`. Weights of the base tag remain until `ollama rm qwen3.8:27b-q8_0`.

#### Magnitude

- **Upstream:** https://github.com/magnitudedev/magnitude (Apache-2.0; pinned in `sources/manifests/upstream.json`; reviewed installer vendored at `sources/magnitude/install.sh`)
- **Installation:** user-level CLI-only install into `~/.magnitude/` (`install/magnitude.sh` runs the reviewed, hash-pinned installer script from `sources/magnitude/install.sh`; that installer fetches the **latest stable release** from Magnitude's signed offer and verifies the publisher signature and SHA-256 itself. There is no pinned Magnitude application version. It needs no sudo and never overwrites an existing install).
- **OpenCode provider integration:** adds a non-destructive `providers.magnitude` V2 entry in `~/.config/opencode/opencode.json` (OpenAI-compatible provider, base URL `http://127.0.0.1:10100/inference/v1`, no hardcoded API key because loopback needs none). Exposed models: `magnitude/qwen3.5-4b:gguf:q4`, `magnitude/qwen3.6-35b-a3b:gguf:q4`, and `magnitude/qwen4-35b-a3b:iq2s` (visible name `Magnitude Qwen4 35B-A3B (IQ2_S, local)`). Qwen4 maps via `modelID` to the full Magnitude ID `hf:ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/Qwen4-35B-A3B-GSQ-RCO-IQ2_S-00001-of-00002.gguf` (512K context / 32768 output; the 512K window loaded and filled prompts were verified up to 500,051 tokens, ~95% of the ceiling) and is the OpenCode default after passing the local test suite. Always send a full or loaded model ID: Magnitude can route an unknown ID to whichever model is currently loaded, so verify the response/log model ID when diagnosing fallbacks.
- **Service:** creates `~/.config/systemd/user/magnitude.service` if missing; not auto-enabled. Opt in with `MAGNITUDE_ENABLE_SERVICE=1 ./install/install.sh`. To survive logout: `sudo loginctl enable-linger $USER`.
- **Security posture:** loopback-only API by default. Magnitude's official docs require no API key on `127.0.0.1`; `network.apiKey` is only the key for external network access. Consequently any local process/user that can reach loopback can call the inference API without credentials; localhost binding is the boundary, not authentication. LAN access requires an explicit opt-in (`MAGNITUDE_NETWORK_KEY=<hex>` plus `MAGNITUDE_BIND`), binds one address, and requires the key as a Bearer token; `requireApiKey` remains enabled for network mode. Never put a real key in tracked config. Newly created Magnitude configs default to `autoDownloadUpdates: false` and mode 0600; existing configs are left as-is.
- **Models are never downloaded by default** (opt in with `MAGNITUDE_PULL_MODEL=<model-id>`); Magnitude loads models on demand and unloads them after idle time.
- **Secret scanning:** Gitleaks (installed from the official GitHub release with checksum verification) uses `.gitleaks.toml`, which extends the default rules with hardcoded provider API key and Magnitude network key checks. Only documented non-secret local placeholders and public cryptographic verification keys (e.g. `publisher_key` in the vendored installer) are allowlisted. `./install/secret-scan.sh` scans the working tree, staged changes and full Git history with redacted output; the Python fallback (used only if Gitleaks is absent) scans tracked files plus the full Git history including `sources/`. `install/gitleaks.sh` installs pinned Gitleaks 8.30.1 (SHA-256 verified) and activates the tracked hooks in `install/git-hooks/` via `git config core.hooksPath install/git-hooks`; `.github/workflows/secret-scan.yml` runs the same scan in CI on pushes and pull requests with minimal `contents: read` permissions.
- **OmniRoute note:** Magnitude is reached directly by OpenCode. OmniRoute 3.8.x can attach a custom OpenAI-compatible endpoint, but its gateway refuses non-catalog model IDs at request time (verified), so Magnitude models are not routed through OmniRoute on this setup.

#### Muse Glimmer 1.5 30B via llama.cpp (optional, separate backend)

- **Upstream engine:** official `ggml-org/llama.cpp` release `b13517` (commit `075e6c75d97b12089026c8cfa78256ae3ba183da`, MIT), pinned in `sources/manifests/upstream.json`. `install/llama-muse.sh` downloads the official Ubuntu CUDA 13.5 x64 release archives only if not cached, verifies their GitHub-published SHA-256 digests (`llama-b13517-bin-ubuntu-cuda-13.5-x64.tar.gz`: `8aa6d2de…2411`, `cudart-…tar.gz`: `6061ad79…084e`), checks archive paths and extracts user-level into `~/.local/share/llama.cpp/b13517` (no sudo; no forks or unofficial binaries). Requires an NVIDIA driver compatible with the bundled CUDA 13.5 runtime (verified with driver 620.85.02); no CUDA toolkit/nvcc is needed.
- **Upstream support status:** PR #35153 ("muse-glimmer: support Glimmer 1.5 vision and video (mtmd + converter)") is **merged** into this release. PR #35154 ("`--cache-type-k-swa` / `--cache-type-v-swa`") is still **open/dirty** and is **not required**: this setup uses standard F16 KV cache without the optional per-SWA quantized cache flags.
- **Model:** official `meta-models/Muse-Glimmer-1.5-30B-GGUF` revision `916bf4e6737f6e99751310a7d4c569f21da516aa` (Apache-2.0), only the official INT4 Q4_K quantization: weights `Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf` (15,686,273,440 bytes, SHA-256 `ded20b3b…eb91`), DFlash2 drafter `dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf` (1,883,980,192 bytes, `f60ab6de…1d2`), projector `mmproj-Muse-Glimmer-1.5-30B-INT4.gguf` (1,664,293,760 bytes, `7b7ccaf0…827`). All three are SHA-256 verified. Existing verified files in Magnitude's Hugging Face cache are **reused by symlink** into `~/.local/share/llama.cpp/models/muse-glimmer-1.5-30b/` (no second model download); weights/caches are never committed to Git.
- **Install:** optional and never run by a plain `./install/install.sh`. Fresh workstation (explicitly allows model download): `LLAMA_MUSE_INSTALL=1 LLAMA_MUSE_DOWNLOAD_MODEL=1 ./install/install.sh`. Reusing the already downloaded Magnitude weights: `LLAMA_MUSE_INSTALL=1 ./install/install.sh` (or `./install/llama-muse.sh "$(pwd)"` and `./install/opencode.sh "$(pwd)"`). `LLAMA_MUSE_DOWNLOAD_MODEL` defaults off; existing users who do not opt in are unaffected.
- **Backend/API:** separate `llama-server` process, OpenAI-compatible API on `http://127.0.0.1:10101/v1`, loopback only, no API key; 4 slots; text/agentic path without `mmproj`. Unit `~/.config/systemd/user/llama-muse.service` is created but **not enabled at boot** to avoid competing with Magnitude/Qwen4 for the 12 GB GPU. Wrapper `~/.local/bin/llama-muse {start|stop|restart|status}`: `start` runs `_prepare` which calls Magnitude `models stop` and waits for VRAM release before launching `_serve`, so switching from Qwen4 to Muse is safe; `stop` stops llama-server and frees VRAM, after which Magnitude reloads Qwen4 on its next request with its original 512K configuration and GPU performance.
- **Defaults:** `-c 65536 -ngl 32 -fa on -t 8 --reasoning-effort low -md <drafter> --spec-type draft-dflash --spec-draft-n-max 15 -ngld 0`. `LLAMA_MUSE_CONTEXT`, `LLAMA_MUSE_NGL`, `LLAMA_MUSE_PORT`, `LLAMA_MUSE_THREADS`, `LLAMA_MUSE_REASONING_EFFORT` override wrapper `_serve` defaults. `-ngld 0` keeps the 1.88 GB DFlash2 drafter on CPU so 32 main layers fit with ~475 MiB VRAM headroom.
- **Reasoning effort:** the chat template supports `low`, `medium`, `high`, `xhigh` (default in the model template is `xhigh`; `none` is rejected). Wrapper default is `--reasoning-effort low`; a request-level `"reasoning_effort"` overrides it (verified: low ≈47 completion tokens/14.6 tok/s vs high ≈201 tokens/8.3 tok/s for the same 165-token arithmetic prompt; `xhigh` ≈160 tokens). `--reasoning-budget` is available in llama.cpp but was not needed.
- **Measured on this RTX 5070 12 GB / Ryzen 7 5700X / 62 GiB RAM (standard F16 KV, DFlash2 CPU):**
  - Context/layer grid: 16K/34 layers: 105.3 prefill, 11.58 decode tok/s, 11.50 GB GPU (317 MiB free), 60% sampled GPU util; 32K/33 layers: 100.6/11.13, 11.35 GB (465 MiB free); 64K/32 layers (selected): 94.2/10.76, 11.34 GB (475 MiB free), load ~3.3 s; 128K/30 layers: 87.2/10.07, 11.31 GB (499 MiB free), 81% sampled util. Tighter 32K/34: 104.6/11.55, 11.64 GB; 32K/35 + CPU drafter gave 111.9/11.87 but logged a CUDA allocation fallback (`layer input device buffer -> host copies`), so it was rejected. Without drafter at 32K: ngl30 104.8/5.56, ngl34 122.1/6.48, ngl35 128.4/6.76; ngl36 failed CUDA OOM. System RAM used ~12–13 GB total, swap 0 bytes throughout.
  - Compared with the Magnitude CPU-only baseline (prefill 13.9, decode 6.57 tok/s): llama.cpp hybrid offload is ~7–8× faster prefill and ~1.6–1.8× faster decode on short prompts (with DFlash2). Under real OpenCode load with an ~18,976-token prompt, prefill reached ~557 tok/s (~34 s cold TTFT; warm prefix cache ~6–20 s per step), and OpenCode step decode varied ~4.5–15 tok/s.
- **OpenCode integration:** managed `.config/opencode/opencode.json` exposes `llamacpp/muse-glimmer-1.5-30b` (`http://127.0.0.1:10101/v1`, limit 65536 context / 16384 output). Select it only after `llama-muse start`; run `llama-muse stop` before using default Qwen4 (`magnitude/qwen4-35b-a3b:iq2s`, 512K context, unchanged). Subagent defaults and other providers are unchanged.
- **Runtime verification:** OpenCode end-to-end with Muse passed: structured JSON (`{"number": 391, "factors": [17, 23]}` and direct `json_schema`), multi-step file/terminal task (created/ran `solve.py`, wrote `result.json` `{"sum": 40, "product": 391}`, followed project `AGENTS.md` lowercase-key rule in ~84 s), skill invocation (`ponytail-help`), MCP call (browse status via `execute`), subagent delegation (researcher returned `SUBAGENT-OK`), error recovery after a failing Python import, and ~30K-token context accepted (29,596 tokens in the MCP step). No malformed templates, leaked markers, loops, or failures observed. Switching back verified: llama-server stopped -> 969 MiB GPU used; Qwen4 loaded `Ready`, context 512K, GPU ~11 GB used, generated `QWEN4-SWITCH-OK`.
- **Limitations:** dense 30B does not fit in 12 GB VRAM alone, so hybrid CPU/GPU offload is required and decode remains far below Qwen4; no automatic arbitration between Magnitude and llama.cpp (use `llama-muse start/stop`); llama-muse cannot run simultaneously with Qwen4 on the same GPU without OOM risk and must stay disabled at boot if Qwen4 is default; vision/video via `mmproj` is not wired into the wrapper (projector verified but unused; text/agentic path tested only); PR #35154's hybrid SWA KV-cache quantization is not merged so F16 KV is used; 128K server start/short generation verified but a full 128K-token fill was not tested; model files symlink to Magnitude's cache, so removing them breaks this backend; no model weights or caches in Git.

#### Native subagents (architect, developer, reviewer, security, tester, researcher)

- **Location:** `.config/opencode/agents/*.md`, symlinked into `~/.config/opencode/agents/` (V2 frontmatter: `mode: subagent`, per-agent `model`, `steps`, ordered `permissions`).
- **Coordination:** the primary agent stays the coordinator; no nested subagent delegation is allowed on any of the six.
- **Models:** defaults are set per agent (see `AGENTS.md`); edit the `model:` line to reassign. Fallback policy: the coordinator picks an explicitly configured same-tier alternative or runs the task itself — never an implicit downgrade.
- **Least privilege:** architect/reviewer/researcher are strict read-only (deny edit/shell/execute). Security is read-only with a narrow read-only shell inspection allowlist and loads the `linux-security-check` skill. Developer may edit project files but cannot push/commit/sudo or touch system settings. Tester may run test commands but destructive commands are denied.

#### Graphify
- **Upstream:** https://github.com/Graphify-Labs/graphify (pinned in manifest; curated source snapshot in `sources/graphify/` containing OpenCode skill sources + metadata)
- **OpenCode skill:** `graphify` skill (OpenCode variant, including `references/`) installed globally under `~/.config/opencode/skills/graphify/` via symlink from this repo.
- **CLI/dependencies:** installer attempts to install `graphifyy` (CLI name `graphify`) using `uv tool`, `pipx`, or `python3 -m pip --user` when available. Graphify requires Python 3.10+; use in projects as documented by upstream (`/graphify ...` workflows / `graphify` CLI) after dependencies are satisfied.

#### Linux-Security-Check (security auditing skill)
- **Standalone distribution:** https://github.com/vlaktaks/omarchy-security-skill (same functional skill; the dotfiles copy remains the authoritative source and installer-managed installation).
- **Location:** `.config/opencode/skills/linux-security-check/` (linked globally as `~/.config/opencode/skills/linux-security-check/`).
- **Purpose:** read-only, evidence-based audits of Linux systems, suspicious files/scripts, Omarchy plugins, software installers/supply chains, Arch/Omarchy update risk, and microphone/camera privacy.
- **Modes:** full system audit; malware/suspicious file analysis; Omarchy plugin audit; general software installation review (GitHub/GitLab, Arch, AUR, AppImage, Python, npm, archives); update safety assessment; privacy/microphone/camera investigation.
- **Default behavior:** **read-only**. It never deletes, kills, disables, installs, updates, quarantines, or executes untrusted samples. Remediation is recommended and requires explicit approval. It does not create daemons, timers, or background scans.
- **Reports:** uses 🟢 PASS, 🟡 WARNING, 🔴 CRITICAL/HIGH, and ⚪ UNKNOWN with textual labels; color is optional, respects `NO_COLOR`, and is never emitted in Markdown. Findings include evidence, location, impact, confidence, and recommended action.
- **Supporting scripts:** `scripts/scan-patterns.py` (bounded static pattern triage), `scripts/check-omarchy-manifest.py` (manifest/layout validation without activation), and `scripts/report.py` (consistent report rendering). All are stdlib-only and read-only.
- **Optional tools:** ClamAV/YARA, `arch-audit`, `checkupdates`, `namcap`, `shellcheck`, `qmllint`, `readelf`, `getcap`, `ss`, `lsof`, `pw-dump`, `wpctl`, `pactl`. Absence is a coverage limitation, not a failure; no scanner is mandatory.
- **Limitations:** no scanner proves safety; marketplace verification is exact-commit static baseline checking, not a security audit; TLS/encrypted payloads, packed binaries, privileged/other-user processes, and runtime behavior may be unobservable; version/CVE matches require applicability checks.
- **Tests:** `tests/run-all.sh` (scanner/report/manifest fixtures plus isolated-HOME installer regression). Never executes harmful fixtures.

Example prompts:

```text
Run a security audit on my Linux machine.
Check this file and directory for malware: ~/Downloads/example
Is this Omarchy plugin safe to install? https://github.com/owner/plugin
Can I safely install this AUR package? <package>
Is it safe to update Hyprland/Quickshell/NVIDIA right now?
Check whether my microphone is being used or sending information somewhere.
```

#### Addy Osmani agent skills (complete collection)
- **Upstream:** https://github.com/addyosmani/agent-skills (pinned in manifest; curated snapshot in `sources/addyosmani-agent-skills/skills/*` + markers)
- **Scope:** **all** directories from upstream `skills/` are copied into `.config/opencode/skills/<skill-name>/` in this repo and linked globally for OpenCode.
- **Structure:** original per-skill directory structure is preserved, including each `SKILL.md` and any supplementary `references/` or other bundled resources.
- **Not installed globally:** upstream repo-contributor root `AGENTS.md`/`CLAUDE.md` are **not** copied into global OpenCode config; this repo provides its own managed global `AGENTS.md`.

## Repository structure

```text
.
├── .bashrc
├── .config/
│   ├── blesh/ kitty/ lazygit/ nvim/ hypr/ omarchy/ mimeapps.list  # dotfiles configs
│   └── opencode/
│       ├── opencode.json        # managed base config (merged non-destructively)
│       ├── AGENTS.md            # managed global OpenCode instructions
│       ├── skills/              # managed global skills (Addy Osmani + Ponytail + Graphify + Linux-Security-Check)
│       └── commands/            # managed OpenCode commands (if any)
├── install/
│   ├── install.sh               # one-command entry point
│   ├── lib.sh                   # shared helpers
│   ├── merge_opencode_config.mjs# safe JSON merge for opencode.json
│   ├── opencode.sh              # link/merge OpenCode config & skills
│   ├── linux-security-check.sh  # validate security skill structure
│   ├── ponytail.sh              # Ponytail integration
│   ├── omniroute.sh             # OmniRoute install/config/service template
│   ├── graphify.sh              # Graphify skill/CLI setup
│   ├── agent-skills.sh          # completeness checks for Addy Osmani skills
│   ├── ollama.sh                # Ollama install verification + context tag setup
│   ├── ollama/override.conf     # systemd drop-in (32k default, FA, Q8 KV, parallel 1)
│   ├── llama-muse.sh            # optional pinned llama.cpp b13517 Muse Glimmer backend installer
│   ├── gitleaks.sh              # pinned Gitleaks install (SHA-256) + Git hooks setup
│   ├── secret-scan.sh           # working tree/staged/history secret scan wrapper
│   ├── git-hooks/               # tracked pre-commit and pre-push hooks
│   ├── verify.sh                # post-install verification
│   └── omniroute.env.example    # example private env file (no secrets)
├── .github/workflows/secret-scan.yml  # CI secret scan (contents: read)
├── sources/
│   ├── manifests/upstream.json  # upstream repos/commits/versions
│   ├── ponytail/                # vendored upstream snapshot (pinned)
│   ├── graphify/                # vendored upstream snapshot (pinned)
│   ├── llama-cpp/               # local Muse llama-server wrapper source (optional)
│   └── addyosmani-agent-skills/ # vendored upstream skills snapshot (pinned)
├── .gitignore
├── CHANGELOG.md
└── README.md
```

(Existing config areas not listed above are preserved; this repo extends the existing layout without replacing unrelated files.)

## How OpenCode discovers skills and config

- **Global config:** `~/.config/opencode/opencode.json` (merged by installer; never blindly replaced).
- **Global instructions:** `~/.config/opencode/AGENTS.md` (symlinked from this repo).
- **Global skills:** `~/.config/opencode/skills/<skill-name>/SKILL.md` (each managed skill directory symlinked from `.config/opencode/skills/` in this repo). OpenCode also supports compatible paths (`~/.claude/skills`, `~/.agents/skills`), but this setup uses the native OpenCode global path.
- **Plugins:** declared in `opencode.json` under `plugins` (OpenCode v2). Ponytail is added non-destructively.

Skills are available in **all projects** once linked globally.

## OmniRoute credentials (do this after install)

**Never commit credentials or API keys to Git.** Do not put secrets in tracked dotfiles, and do not paste them into logs.

1. Create a private env file (example template provided):
   ```bash
   mkdir -p ~/.config/omniroute
   cp ~/.dotfiles/install/omniroute.env.example ~/.config/omniroute/omniroute.env
   chmod 600 ~/.config/omniroute/omniroute.env
   $EDITOR ~/.config/omniroute/omniroute.env
   ```
2. Configure provider credentials/keys as required by your OmniRoute setup (only for providers you use; review provider terms).
3. If using the systemd user service, uncomment/add `EnvironmentFile=%h/.config/omniroute/omniroute.env` in `~/.config/systemd/user/omniroute.service`, then:
   ```bash
   systemctl --user daemon-reload
   systemctl --user restart omniroute
   ```
4. For OpenCode provider auth, the installer seeds `provider.omniroute.options.apiKey` with a local placeholder (`sk_omniroute`) **only if the provider entry is newly added**. If your OmniRoute deployment requires a real OmniRoute API key, update it locally (do not commit) or configure via environment as appropriate for your workflow.

The installer and repo are designed so secrets remain outside Git (`.gitignore` excludes common secret patterns and OpenCode service/config secret files).

## Email integration (Outlook, manual-only)

On-demand Outlook access for OpenCode through one small, stdlib-only MCP server (`~/.local/bin/email-mcp`, source in `sources/email-mcp/`). It is **disabled by default**: OpenCode startup never touches email. Connect it via `/mcps` when you want to work with mail.

- **Microsoft Graph**, delegated permissions, device-code login. You never enter your Microsoft password outside Microsoft's own sign-in page.
- Scopes are incremental: `email-mcp login outlook` requests read access (`Mail.Read`); `email-mcp login outlook --write` adds `Mail.ReadWrite Mail.Send` for drafting/sending/moving/deleting.

Hard safety gates are enforced in the server (`send_draft` needs `confirm: true` after you see the full draft; `move_to_folder` needs `confirm: true` with exact ids/counts; `delete_permanently` needs the literal string `PERMANENTLY DELETE`), and OpenCode `ask` permissions make every write tool prompt you with its exact arguments.

Full setup, examples, and troubleshooting: `sources/email-mcp/README.md`. One-time steps after install:

```bash
email-mcp login outlook                     # device-code login (create a free Azure app registration first, see doc)
email-mcp login outlook --write             # once, when you want draft/send/move/delete access
```

Secrets live in `~/.config/opencode/secrets/` (0700/0600), outside Git. Disconnect any time with `email-mcp revoke outlook` plus the Microsoft consent page.

## Pi-hole DNS filtering (`pihole-on` / `pihole-off` / `pihole-status`)

Point this workstation's DNS at the Pi-hole on the Raspberry Pi (deployed from the
`raspi-config` repo) and back. Only this machine queries it; the firewall on the Pi
rejects everyone else, and no router/DHCP settings change.

Blocklist sources are not stored here. The canonical catalog is
[`vlaktaks/raspi-config`](https://github.com/vlaktaks/raspi-config)
`config/pihole/adlists.tsv` (the five upstream URLs), plus the empty exact
denylist and allowlist next to it, synced by `scripts/pihole-sync-lists.sh`.
This repo only switches DNS, runs the guard, and opens the dashboard.

- `pihole-on` — enable filtering: rewires the wired NetworkManager profile to the
  Pi-hole, diverts the Mullvad VPN's `~.` DNS route-domain claim AND points
  Mullvad's own DNS at the Pi (`mullvad dns set custom` — Mullvad's DNS
  blocking otherwise rejects DNS to any server but its own, even on the LAN;
  verified EPERM on UDP 53), verifies connectivity AND a
  live blocked domain, then records state and starts the guard timer. If
  verification fails it rolls back automatically.
- `pihole-off` — restore the original DHCP/VPN DNS configuration **and the
  previous Mullvad DNS setting (including its content-block toggles)**.
  Idempotent, and always restores even when the switch looks off.
- `pihole-status` — client mode, per-link DNS servers, filtering proof, and remote
  container health/gravity stats. Never prints credentials.
- Dashboard: `pihole-ui` opens `https://127.0.0.1:18080/admin/` through a
  loopback-only SSH tunnel to the Pi's HTTPS port (127.0.0.1:8443, FTL-native
  TLS with a local CA). The tunnel is a supervised user service
  (`pihole-ui-tunnel.service`, enabled at login): it reconnects by itself
  after Pi reboots, network interruptions and workstation reboots, and
  protects against duplicate tunnel processes. `pihole-ui --status`/`--close`
  inspect and stop it. Run `pihole-trust` once to install the local CA into
  Brave's trust store (always works) and the system trust store (needs a
  sudo-capable shell: `pihole-trust` prints the exact `sudo trust anchor …`
  command when it cannot run it itself; the public cert only is installed,
  and TLS validation is never disabled). Locally the tunnel binds 18080 because 8080 on this workstation
  belongs to another service; `PIHOLE_UI_PORT`/`PIHOLE_REMOTE_PORT` in
  `/etc/pihole-dns.conf` override the ports.
- Password: `pihole-password` opens Pi-hole's native interactive `pihole
  setpassword` over a real SSH pseudo-terminal (sudo authenticates first,
  hidden input at Pi-hole's prompts, nothing in argv/history; exit status
  propagated — success is never reported on failure or cancellation). The web
  UI (Settings → Web admin password) is the equivalent native path. Changes
  persist across container recreation and reboots — the compose environment
  carries no password (it is seeded only on first boot via a temporary,
  trap-cleaned override) and **no plaintext password record exists anywhere**.
  Recovery: `pihole-password` again (no old password needed).

Installed by `install/pihole.sh` (part of `install/install.sh`; needs your sudo
password once, at install time). The user-level scripts (`pihole-on/off`,
`pihole-status`, `pihole-dns-guard`, `pihole-ui`, `pihole-password`,
`pihole-trust`) live in `~/.local/bin` (canonical, no sudo for updates; the
installer migrates any older `/usr/local/bin` copies into
`~/backups/pihole-legacy-*/` and removes them). Privileged work is confined
to two root-owned wrappers, `/usr/local/sbin/pihole-dns-apply` and
`pihole-dns-restore` (fixed operations, values from the root-owned
`/etc/pihole-dns.conf`); a passwordless sudoers drop-in grants only those
two paths:

```bash
sudo visudo -f /etc/sudoers.d/90-pihole-client
# jp ALL=(root) NOPASSWD: /usr/local/sbin/pihole-dns-apply, /usr/local/sbin/pihole-dns-restore
```

A user-level guard timer (`pihole-dns-guard.timer`, every 5 min + 2 min after
boot) keeps the setup honest: it re-diverts the Mullvad resolver when the VPN
reclaims the `~.` route domain after a reconnect/reboot; it waits for the
wired link to come up before judging the Pi-hole (the timer can fire before
the network is ready — the 2026-11-29 boot race that wrongly rolled back a
healthy setup; if the link never comes up it defers judgment instead of
rolling back); it absorbs transient outages with retries (a Pi-hole reboot
passes unnoticed; a hard Pi failure rolls back only after the retry budget,
~6 min worst case, which is what keeps reboots from triggering false
rollbacks); and only then rolls the DNS configuration back with a desktop
notification (throttled to one per hour; a failed rollback gets its own
explicit notification). After a guard rollback it re-checks the Pi every
5-minute tick and re-enables filtering automatically after a 15-minute
cooldown once Pi-hole's container is healthy again (`pihole-on`
self-verifies before committing; a stale verification can never roll back a
newer manual `pihole-on`, and notification state is kept separate from
transition state). State transitions are `flock`-serialized with
`pihole-on`/`pihole-off`: a manual `pihole-off` cancels a pending auto
re-enable and is never overridden, and any successful `pihole-on` ends a
pending rollback. `pihole-off` always restores the DHCP/VPN configuration,
even when the switch looks off — so there is always a working recovery path.
The tunnel unit uses `RestartMaxDelaySec`/`RestartSteps` (systemd ≥ 254).

Notes: the guard timer heals VPN reconnects itself — manually re-running
`pihole-on` is optional (it is idempotent). If `omarchy dns
Cloudflare|Google|Custom` was used, the NM global-DNS drop-in overrides
`pihole-on` — run `omarchy dns DHCP` first (`pihole-status` warns about
this). Full deployment details live in the `raspi-config` repo
(`docs/pihole.md`).

## Updating upstream tools and skills

Upstream sources and installed versions are recorded in `sources/manifests/upstream.json`. `sources/` contains **curated, pinned snapshots** of only the upstream material needed to reproduce/update managed artifacts (not full upstream repos/worked examples/tests/assets).

Recommended update flow (manual, intentional):
1. Review upstream changes/releases for Ponytail, OmniRoute, Graphify, and addyosmani/agent-skills.
2. Refresh vendored snapshots at a chosen commit/tag:
   - Refresh the relevant curated snapshot under `sources/ponytail/`, `sources/graphify/`, and/or `sources/addyosmani-agent-skills/` and update `sources/manifests/upstream.json` (commit/version). Keep snapshots intentional (avoid vendoring unnecessary upstream build artifacts, large worked examples, or unrelated platform assets).
   - For Addy Osmani skills, re-copy **all** `skills/*` directories into `.config/opencode/skills/` preserving full directory contents; keep local naming/structure consistent.
   - For Graphify, refresh `.config/opencode/skills/graphify/` from the upstream OpenCode skill variant and its `references/`.
   - For Ponytail bundled skills, refresh the `ponytail*` skill directories if upstream changed them.
3. Update package/tool versions as appropriate (e.g. `npm install -g @dietrichgebert/ponytail omniroute`, `uv tool install --upgrade graphifyy`) and record versions in docs/manifest.
4. Re-run `./install/install.sh` (idempotent) and verify.
5. Commit the updated vendored content, manifests, and docs. Do not commit secrets or machine-local state.

Avoid deleting or overwriting unrelated local customizations; resolve overlaps deliberately and document intended use when skills overlap.

## Verification

After installation (and after restarting OpenCode if it was running):

The installer/verification perform **configuration and static/runtime-precondition checks** (JSON merge safety, idempotence in temp fixtures, symlinks, skill integrity, plugin/package presence, CLI availability, service unit presence). Some behaviors require interactive or authenticated runtime checks (see "Requires manual action" / troubleshooting):

```bash
./install/verify.sh "$(pwd)"   # from repo root
opencode --version
node -e "JSON.parse(require('fs').readFileSync(process.env.HOME+'/.config/opencode/opencode.json','utf8')); console.log('ok')"
ls ~/.config/opencode/skills | wc -l
test -f ~/.config/opencode/skills/linux-security-check/SKILL.md && echo "linux-security-check discoverable"
python3 -c "compile(open('$HOME/.config/opencode/skills/linux-security-check/scripts/scan-patterns.py').read(),'scan','exec'); print('scan script parses')"
bash .config/opencode/skills/linux-security-check/tests/run-all.sh   # from repo root
omniroute --help 2>/dev/null || echo "omniroute not on PATH"
graphify --help 2>/dev/null || echo "graphify not on PATH"
systemctl --user status omniroute --no-pager || true
~/.local/bin/email-mcp selfcheck                 # gates/builders/parsing (offline)
~/.local/bin/email-mcp status                    # account state, no secrets
ls -la ~/.config/opencode/secrets                # 0700 dir, 0600 files (created after first login)
```

In OpenCode, confirm:
- Ponytail plugin loads and `/ponytail`, `/ponytail-review`, `/ponytail-audit`, `/ponytail-debt`, `/ponytail-gain`, `/ponytail-help` are available.
- Skills (including `ponytail`, `graphify`, `linux-security-check`, and Addy Osmani skills like `spec-driven-development`) are discoverable.
- Existing providers remain configured; OmniRoute provider appears if added.
- No configuration parse errors.

If OmniRoute is running locally: check `http://127.0.0.1:20128/` or `http://127.0.0.1:20128/v1/models` (depending on deployment/auth) and ensure models are visible in OpenCode as configured.

For email: connect `email-mcp` in `/mcps`, then try "Show my 10 newest emails." (read-only). All write operations will prompt for approval; nothing is ever sent or moved without it.

## Audit notes (current environment)

- **Verified in this environment:** OpenCode config merge is non-destructive and refuses to overwrite invalid JSON; installer idempotence tested in isolated temp `HOME` fixtures; all 33 managed skills present with `SKILL.md` and linked globally; Ponytail npm plugin installed and listed by `opencode plugin list`; OmniRoute and Graphify CLIs installed and respond to `--help`; `~/.config/systemd/user/omniroute.service` present (currently enabled/active in this environment; verification warns about the opt-in state).
- **Runtime-tested:**
  - **OmniRoute (systemd, temporary):** `systemctl --user start/stop omniroute` succeeded using the actual user unit; executable resolved in systemd environment (mise shim on systemd PATH), service became `active (running)` on port 20128, `GET /` returned `307 -> /dashboard`, `GET /v1/models` returned `401 Authentication required` with placeholder key/default state; service stopped cleanly and remained `disabled`/`inactive`.
  - **Ponytail (OpenCode CLI session, disposable project):** `opencode run --standalone` successfully loaded/executed `ponytail-help`, `ponytail`, `/ponytail lite`, `/ponytail-debt` (scanned/produced ledger), `/ponytail-gain`, `/ponytail ultra`, and `/ponytail off` with expected behavior/responses. `/ponytail-review` and `/ponytail-audit` were not explicitly exercised in this pass.
  - **Graphify (disposable corpus):** `graphify update` on a code-only temp corpus (no LLM key required) produced `graphify-out/graph.json`, `graph.html`, and `GRAPH_REPORT.md` (8 nodes, 10 edges); `graphify query` and `graphify explain` returned results referencing test-corpus entities. Temp artifacts were removed.
  - **Linux-Security-Check (OpenCode CLI, read-only):** `opencode run --standalone` loaded the skill by exact ID `linux-security-check` and completed a user-systemd/basic-posture audit with evidence and explicit limitations; no system changes were made. It reported a WARNING for the local OmniRoute listener bound to `0.0.0.0:20128` (firewall/auth unverified), which remains unremediated.
  - **Ollama (local, NVIDIA RTX 5070 12227 MiB, 62 GiB RAM, Ryzen 7 5700X):** single install `/usr/bin/ollama` v0.40.18, API on `127.0.0.1:11434` only. The old `qwen3.8:27b` tag was Q4_K_M (17 GB) and has been removed on this machine. `qwen3.8:27b-q8_0` is Q8_0 (registry id `8f5fb6b71ea0`, 29 GB, qwen35, 27.3B). Tag `qwen3.8:27b-q8_0-128k` shares those blobs and sets `num_ctx 131072`. Drop-in verified in the running service: Flash Attention on, KV cache `q8_0`, `OLLAMA_NUM_PARALLEL=1`, global context still 32768. At 128K the runner put 14 of 65 layers on the GPU (74% CPU / 26% GPU, ~34 GB resident) and allocated Q8_0 KV cache as 3264 MiB CPU + 1088 MiB GPU. Real prompt fills, not a short prompt with a large limit: 15841/16384 at 280 prefill and 3.3 gen tok/s; 32593/32768 at 264 and 3.2; 55425/65536 at 251 and 2.9; 111505 tokens inside a 131072 window with no request `num_ctx` at 233 prefill and 2.5 gen tok/s (load ~6 s). A second fill in the same window processed 120225 tokens and still returned the planted digit. Swap stayed at 0. No OOM. These are measurements on this machine, not a guarantee for 64 GB RAM plus 12 GB VRAM in general. A 16384-token generation was not run (about 2.5 tok/s).
  - **Email MCP (Outlook):** `email-mcp selfcheck` passes (hard gates for send/move/bulk-cap/permanent-delete, Outlook-only tool schemas, date/address/HTML builders, a mocked Microsoft Graph backend covering list/search/read/thread/draft/reply/send/move/permanent-delete, and OAuth token refresh/expiry logic — all offline); a raw MCP stdio handshake verified `initialize`, `tools/list` (11 tools) and gate rejections (`send_draft` without `confirm:true`, `delete_permanently` with a wrong confirmation); config merge for `mcp.servers`/`permissions` is non-destructive and idempotent (tested on temp fixtures). Live mailbox tests were **not** performed (see below). Proton Mail support was **removed** after evaluation (Bridge requires a paid Proton plan); see the CHANGELOG.
- **Configured but not fully runtime-verified:** Ponytail behavior in an interactive OpenCode TUI session and explicit `/ponytail-review`/`/ponytail-audit` runs; OmniRoute authenticated model discovery (`/v1/models` with valid key), `auto`/catalog correctness for configured providers, chat completions, and OpenCode provider connectivity against a fully configured gateway.
- **Email MCP manual/authenticated steps (not yet done):** live read/write mailbox tests against the signed-in Outlook account (read login completed: `Mail.Read` + identity scopes; write scopes `Mail.ReadWrite Mail.Send` require one opt-in `email-mcp login outlook --write` consent). Until live tests run, the integration is mock/configuration-validated only.
- **Not tested:** complete fresh Omarchy reinstall end-to-end in a clean VM/image.

## Troubleshooting

- **Installer says `~/.dotfiles` points elsewhere:** this is intentional to avoid breaking an existing setup. Run the installer from the desired repo path; symlinks created by the installer target that repo.
- **OpenCode config parse errors:** restore from a backup created by the installer (if any) or inspect `~/.config/opencode/opencode.json` for JSON syntax issues; re-run merge after fixing.
- **Plugin/commands not visible:** restart OpenCode, ensure `plugins` includes `@dietrichgebert/ponytail` in `~/.config/opencode/opencode.json`, and verify the package is installed/resolvable.
- **`graphify` command missing:** install via `uv tool install graphifyy` (recommended on externally managed Python) or pipx/pip, ensure it is on `PATH`, then restart shell/OpenCode.
- **OmniRoute not reachable:** start the service (`systemctl --user start omniroute`), check `journalctl --user -u omniroute`, confirm port/base URL, and configure credentials if required.
- **Ollama CUDA out-of-memory:** a vision model with too large a context does not fit in 12 GB. Use `inkling-2-mini:16k`. Do not load two large models at once, and do not raise the global `OLLAMA_CONTEXT_LENGTH` above 32768 to "fix" the 27B tag — that tag carries its own `num_ctx`. If `qwen3.8:27b-q8_0-128k` swaps or OOMs, lower `PARAMETER num_ctx` in the Modelfile and the OpenCode `limit.context` together. Do not switch the weight quantization off Q8_0.
- **Ollama tag missing / model not pulled:** run `ollama pull <model>` first (large download, optional), then re-run `./install/install.sh`. Verify with `ollama list` and `ollama show qwen3.8:27b-q8_0-128k` (`quantization Q8_0`, `num_ctx 131072`).
- **Q8_0 settings not active after editing the drop-in:** `systemctl show ollama -p Environment` must list `OLLAMA_FLASH_ATTENTION=1` and `OLLAMA_KV_CACHE_TYPE=q8_0`. If not, `sudo systemctl daemon-reload && sudo systemctl restart ollama`. Confirm the listener is still `127.0.0.1:11434` only.
- **Skill not discovered:** ensure `~/.config/opencode/skills/<name>/SKILL.md` exists and is readable (symlink target present).
- **Email tools not visible in OpenCode:** connect the `email-mcp` server in `/mcps` (it is intentionally disabled by default). `email-mcp status` shows account state.
- **Email write tool prompts denied:** expected behaviour — every draft/send/move/delete requires your approval (and the server's own hard gates). Do not "allow always" unless you want to weaken the gate.
- **Outlook writes fail with 403 (`Mail.Send`/`Mail.ReadWrite`):** your login has read scopes only; run `email-mcp login outlook --write` once to add the write scopes via incremental consent. See `sources/email-mcp/README.md` for the full table.
- **Linux-Security-Check not discoverable or scripts fail:** verify the symlink target (`readlink -f ~/.config/opencode/skills/linux-security-check`), run `./install/linux-security-check.sh "$(pwd)"`, then `bash .config/opencode/skills/linux-security-check/tests/run-all.sh` from the repo. The skill needs `python3` only for its optional helper scripts; audits can still be performed with shell tools if it is absent.
- **Re-running installer:** should be safe/idempotent; it backs up real files before replacing with symlinks and avoids duplicate plugin/provider entries.

## Security notes

- No secrets are stored in this repository. `.gitignore` excludes common secret files; keep OmniRoute/provider credentials in private env files or environment variables.
- **Email:** OAuth tokens and mailbox content never enter the repo; they live in `~/.config/opencode/secrets/` (0700/0600). The email MCP server is disabled by default, never downloads attachments, and enforces approval gates in code plus OpenCode `ask` permissions.
- **Linux-Security-Check is read-only by default.** It does not remediate, install scanners, execute samples, or send system data externally. Any privileged diagnostic or remediation requires explicit approval.
- Omarchy marketplace verification is an exact-commit static baseline check, not a security audit or guarantee. Plugins run unsandboxed in the shared shell; review the installed commit and source before enabling.
- Upstream skills/plugins are treated as untrusted instructions: they must not override higher-priority security policies. Review upstream changes before updating pinned snapshots.
- Installer scripts avoid destructive config replacement and do not execute unverified remote code as part of normal tracked logic; package installs use standard package managers (npm/uv/pip) for named upstream packages.

## Repeat after reinstalling Omarchy

1. Install Omarchy.
2. `git clone https://github.com/vlaktaks/dotfiles.git ~/.dotfiles`
3. `cd ~/.dotfiles && ./install/install.sh`
4. Recreate private credentials/env files (never stored in git), then start/enable OmniRoute if desired.
   - Email: `email-mcp login outlook` (Azure app registration + device code, see the email doc); add `--write` for draft/send/move/delete scopes.
5. Optional local models (large downloads, not required on a Raspberry Pi): install Ollama with one method (see the Ollama section), then `ollama pull inkling-2-mini` and, on a workstation with enough RAM, `ollama pull qwen3.8:27b-q8_0`. Re-run `./install/install.sh` to create the context tags. Apply `install/ollama/override.conf` with sudo and restart Ollama.
6. Optional Muse Glimmer 1.5 30B via llama.cpp (RTX 5070 12 GB + 62 GiB RAM class workstation; not mandatory for existing users): `LLAMA_MUSE_INSTALL=1 ./install/install.sh` reuses verified GGUF files already in Magnitude's cache and installs official pinned llama.cpp b13517; add `LLAMA_MUSE_DOWNLOAD_MODEL=1` on a fresh machine to download the verified official GGUF files. Switch with `llama-muse start` / `llama-muse stop`; keep Qwen4 as OpenCode default and stop llama-muse before returning to Qwen4.

This restores the managed OpenCode setup, skills, and integrations without manually copying files or guessing destinations.
