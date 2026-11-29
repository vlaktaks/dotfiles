# Changelog

## Unreleased

### Added
- Added **Pi-hole DNS client** (`install/pihole.sh`, `install/pihole/`): `pihole-on` / `pihole-off` / `pihole-status` / `pihole-dns-guard` for the Omarchy workstation.
  - `pihole-on`: rewires the wired NetworkManager profile to the Pi-hole, diverts the Mullvad resolver's `~.` route-domain claim (no silent VPN DNS bypass), verifies connectivity AND blocking end-to-end (systemd-resolved stub), and rolls back automatically on failure. Idempotent and drift-healing (re-run after VPN reconnects).
  - `pihole-off`: restores the original DHCP/VPN configuration; idempotent and always restores (safe recovery path even if `pihole-on` failed partway).
  - Privilege model: the only root entry points are two fixed-operation wrappers (`/usr/local/sbin/pihole-dns-apply`, `pihole-dns-restore`, values from root-owned `/etc/pihole-dns.conf`); the passwordless sudoers drop-in grants only those two paths. No general-purpose commands.
  - Guard timer (`~/.config/systemd/user/pihole-dns-guard.{service,timer}`, 2 min after boot + every 5 min): re-applies the VPN divert when Mullvad reclaims `~.` after reconnect/reboot, and rolls DNS back automatically with a desktop notification if connectivity/filtering breaks.
  - `pihole-status`: read-only health view (client mode, guard state, per-link DNS, live filtering proof, remote container health/gravity stats over non-interactive SSH). Never prints credentials; the admin password is passed to the API via stdin, never in process arguments.
  - ssh alias `raspi` added for the dashboard tunnel; install/verify.sh coverage for config parsing, wrappers, sudoers grant and guard timer.
- Added **Magnitude** as an additional local inference engine (`install/magnitude.sh`): user-level CLI-only install via a vendored, SHA-256-pinned, reviewed installer (`sources/magnitude/install.sh`, publisher-signature-verified, no sudo), a `~/.config/systemd/user/magnitude.service` unit (opt-in enable), and a non-destructive `provider.magnitude` OpenCode entry (loopback `http://127.0.0.1:10100/inference/v1`) exposing `magnitude/qwen3.5-4b:gguf:q4` and `magnitude/qwen3.6-35b-a3b:gguf:q4` (32768 ctx / 8192 out). LAN network access is opt-in only (`MAGNITUDE_NETWORK_KEY` + `MAGNITUDE_BIND`, API key required), models are never pulled by default, and OmniRoute routing of Magnitude models is documented as unsupported in OmniRoute 3.8.x (gateway rejects non-catalog model IDs).
- Added six native OpenCode **subagents** (`.config/opencode/agents/*.md`, linked by `install/opencode.sh`): `architect`, `developer`, `reviewer`, `security`, `tester`, `researcher` — V2 frontmatter (`mode: subagent`, per-agent `model`, `steps`, ordered permissions), least-privilege rules (read-only trio denies edit/shell/execute; security gets a read-only shell inspection allowlist; developer/tester get scoped shell with hard denies for sudo/push/commit/destructive commands), no nested delegation, and per-agent model defaults with a documented fallback policy in `AGENTS.md`.
- Extended `install/verify.sh` with Magnitude checks (CLI, unit, loopback API, network/key posture, provider merge) and subagent checks (all six linked, `mode: subagent`, description and deny rules present).
- Added Magnitude pin to `sources/manifests/upstream.json` and documentation in `README.md`/`AGENTS.md`.

- Added **Email MCP** (`sources/email-mcp/`, `install/email.sh`): an on-demand, manual-only OpenCode integration for Outlook and Proton Mail.
  - One stdlib-only Python MCP server (`~/.local/bin/email-mcp`) covering both accounts: list/newest/unread, keyword/sender/subject/date search, full message and thread reading, spam-folder listing, draft/reply drafting (thread metadata preserved), send, move to Spam/Trash/Archive, and permanent delete — each result labeled with its account.
  - Outlook via Microsoft Graph with delegated OAuth permissions and device-code login (personal Outlook.com or Microsoft 365; no client secret; incremental scopes: read-only by default, `--write` adds `Mail.ReadWrite`).
  - Proton Mail via the official Arch `extra` `protonmail-bridge` (signature-verified) over loopback IMAP/SMTP with Bridge-generated credentials and TLS pinned to the Bridge certificate.
  - Hard safety gates enforced in the server (`send_draft` needs `confirm:true`; `move_to_folder` needs `confirm:true` with exact ids/counts and a 100-message bulk cap; `delete_permanently` needs the literal string `PERMANENTLY DELETE`), plus OpenCode `ask` permissions on every write tool and `disabled: true` MCP config so OpenCode startup never touches email.
  - Secrets outside Git in `~/.config/opencode/secrets/` (0700 dir, 0600 files); `email-mcp login|status|revoke|selfcheck` CLI for setup, verification, and disconnection.
  - Extended `install/merge_opencode_config.mjs` with non-destructive union-merging of `mcp.servers` and append-merging of `permissions`; added email coverage to `install/verify.sh` (selfcheck, permissions hygiene, config entry, Bridge package/unit state, repo secret scan) and full documentation in `sources/email-mcp/README.md` plus README/CHANGELOG sections.

### Removed
- Removed **Proton Mail** from the Email MCP integration (the Bridge requires a paid Proton plan): dropped the Bridge IMAP/SMTP adapter, Bridge credential/TLS handling, the `email_shutdown` tool, `login proton`/`revoke proton` CLI modes, the `account`/`both` tool parameter, and all Proton installer/verification/doc references. `email-mcp` is now Outlook-only (Microsoft Graph), with the `--write` login scope set corrected to include `Mail.Send` alongside `Mail.ReadWrite`, a mocked Graph backend test suite in `selfcheck`, and cleanup of the stale `email_mcp_email_shutdown` permission rule. Existing Outlook tokens/authorization are preserved; historical changelog entries above remain accurate for the initial combined integration.
- Added **Ollama** integration: a non-destructive installer step (`install/ollama.sh`) that verifies a single maintainable Ollama installation (official installer, manual tarball, or pacman — never a second method), ensures the systemd unit and the `OLLAMA_CONTEXT_LENGTH=32768` drop-in, enables the service when possible, and idempotently creates the `inkling-2-mini:16k` Modelfile tag (16384-token context, GPU enabled) from a locally pulled base model without ever downloading model weights.
- Added Ollama verification coverage in `install/verify.sh` (client/server version match, localhost-only listener, systemd unit and enable state, context drop-in, model tag presence and `num_ctx`), and pinned Ollama v0.40.18 in `sources/manifests/upstream.json`.
- Added **Linux-Security-Check**, a read-only OpenCode skill for full Linux audits, malware/suspicious-file analysis, Omarchy plugin review, software supply-chain and installer checks, Arch/Omarchy update-risk assessment, and microphone/camera privacy investigations. Includes modular references, bounded stdlib-only helper scripts, a consistent severity report format, and harmless static fixtures/tests.
- Added installer validation for the security skill (`install/linux-security-check.sh`), verification coverage in `install/verify.sh`, and isolated-HOME installer regression tests.
- Integrated **ble.sh** (Bash Line Editor, 0.4 devel) for interactive Bash syntax highlighting in `.bashrc` (TTY-only, graceful fallback when not installed; `--attach=none`/`ble-attach` ordering preserved alongside existing Omarchy/Starship/prompt-hook initialization).
- Added dotfiles-managed ble.sh configuration at `.config/blesh/init.sh` with restrained, theme-matched `ble-face` highlighting mapped to the active Rundfunk/Kitty palette (truecolor).
- Documented ble.sh installation options (AUR `blesh-git` or user-level `~/.local/share/blesh`), config linking, and integration notes in `README.md`.
- Reproducible OpenCode integration managed through dotfiles, with idempotent installation scripts.
- Ponytail OpenCode integration (plugin, bundled skills exposure, and command support) with preserved existing OpenCode settings.
- OmniRoute installation/configuration scaffolding for OpenCode provider integration, with non-destructive config merge and secret-safe credential handling (env/private files, never committed).
- Graphify OpenCode skill integration (vendored from upstream) and dependency/setup guidance.
- Full Addy Osmani agent-skills collection installed as globally discoverable OpenCode skills (all upstream `skills/*` directories, including supplementary references).
- Global OpenCode `AGENTS.md` guidance for skill selection and usage.
- Upstream source manifests/pins and update workflow documentation for reproducible maintenance.
- Fresh Omarchy installation documentation and verification/troubleshooting guidance.

### Changed
- Standardized directory-listing aliases in `.bashrc` to a single `eza` style (`--icons=always --group-directories-first`) for `ls`, `ll`, `la`, `l`, `lsa`, `lt`, `lta`, and the `code` shortcut, overriding mixed/inconsistent definitions and avoiding GNU `ls`/`eza` flag mixing.
- Finalized directory listings to a compact icon-and-name-only `eza` style (no metadata/headers) for all listing aliases, removed long-format/tree metadata flags, and removed the custom `cd` function so `cd` uses Bash's builtin behavior without auto-listing.
- Expanded repository structure to include managed OpenCode config/skills, install scripts, and upstream source tracking.

### Fixed
- Restored the standard LazyVim dashboard/logo in Neovim by removing the Ryoku dashboard override, and fixed startup failures caused by a broken `plugins.theme` symlink/import path by removing the dangling theme module and disabling the unused Omarchy theme hot-reload hook.

### Audited / Hardened
- Performed post-install audit of OpenCode/Ponytail/OmniRoute/Graphify/Addy Osmani integration files and installer behavior.
- Hardened `install/merge_opencode_config.mjs` to refuse overwriting existing invalid `opencode.json` (non-destructive safety).
- Improved verification coverage (`install/verify.sh`) for managed skill symlinks/integrity, single Ponytail plugin declaration, service state, and local secret-path hygiene checks.
- Made OmniRoute systemd unit generation/use portable (`/usr/bin/env omniroute serve --port ...`) and kept service non-enabled/non-started by default.
- Trimmed vendored `sources/` snapshots to curated subsets required for reproducibility/update of managed artifacts (removed unnecessary large upstream assets/worked examples/tests/docs where not needed), while preserving pinned commit manifests and required skill/plugin reference material.
- Documented runtime acceptance results: OmniRoute systemd start/stop and endpoint behavior (unauthenticated), Ponytail command/mode checks via `opencode run --standalone` (help/main/lite/debt/gain/ultra/off), and Graphify real code-only graph build/query in a disposable corpus; recorded remaining manual/authenticated and untested items (review/audit commands, full TUI, authenticated OmniRoute model/chat, clean-VM fresh install).

- Added **`pihole-ui`** and **`pihole-password`** to the Pi-hole client:
  - `pihole-ui`: verifies SSH, checks the dashboard answers on the Pi, opens a loopback-only SSH tunnel (ControlMaster socket per user — no duplicate tunnels; `--status`/`--close`), then opens the dashboard in the browser. No root needed; the Pi webserver stays bound to 127.0.0.1.
  - Local dashboard tunnel port is **18080** (`PIHOLE_UI_PORT`, default 18080): local 8080 is occupied by another service on this workstation. The Pi-side port (127.0.0.1:8080 → container 80) is unchanged; the tunnel binds loopback on both ends.
  - `pihole-password`: interactive, no-echo password change via the supported `pihole setpassword`; the password travels over SSH via stdin only (never argv, history, or logs), sudo on the Pi prompts interactively (no passwordless write path), and the result is verified through the API without printing it. Also refreshes the Pi's root-only `/opt/pihole/secrets/admin-password` record.

- **`pihole-password` reworked**: runs Pi-hole's native `pihole setpassword` interactively over an SSH pseudo-terminal (`-t`) with a container tty (`-it`) — the user types at Pi-hole's hidden prompts, nothing ever lands in argv or history. Afterwards a single hidden re-entry verifies the login (stdin-only API call) and refreshes the root-only `/opt/pihole/secrets/admin-password` record. Clear hints when the Pi container still carries the legacy environment override.

- **HTTPS dashboard + `pihole-trust`**:
  - `pihole-ui` now opens `https://127.0.0.1:18080/admin/` through the loopback-only tunnel (`127.0.0.1:18080 → Pi 127.0.0.1:8443`); TLS is validated normally via the system store, with an explicit local-CA fallback (no insecure bypass flags) and clear hints when trust is missing.
  - `pihole-trust` fetches the Pi-hole CA's **public** certificate over SSH and installs it into the system store (p11-kit anchors) and Brave/Chromium's NSS database (`certutil`); private keys never leave the Pi.
  - Installer installs `pihole-trust` and records `PIHOLE_REMOTE_PORT="8443"`; `pihole-status` shows the HTTPS URL and trust hint.

- **Review fixes**: `pihole-password` runs the whole change in ONE `ssh -t` session (setpassword → hidden re-entry → jq-built JSON verification → root-owned temp-file record refresh with atomic rename), so the Pi sudo timestamp stays valid and passwords with quotes/backslashes/Unicode are safe; the password never appears in argv or the script. `pihole-ui` embeds the port pair in its ControlMaster socket name (an old pre-HTTPS tunnel is never reused). `pihole-trust` fetches atomically, replaces the NSS entry idempotently, never hangs on sudo, and fails when no store was updated. The guard timer now rolls back through `pihole-off` (which restores Mullvad DNS too) and reports failure honestly; `pihole-on` advertises the HTTPS dashboard.

- **CA fingerprint pinning in `pihole-trust`**: installs are refused unless the fetched CA matches the admin-approved SHA-256 pin (`pihole-trust --pin <fp>` records it; later runs enforce it; a rotated/rogue CA cannot be substituted silently). Without a stored pin the script prints the fingerprint and installs nothing.

- **Installer fixed for root invocation** (regression-tested, 7/7): `install/pihole.sh` now re-executes itself as the invoking user when accidentally run via `sudo bash` (user-session parts must never run as root), sets the standard `XDG_RUNTIME_DIR` when missing instead of failing on the D-Bus user bus, cleans up any root-home artifacts such a run created (exact-content match only), and supports overridable install locations for testing. `install/test-pihole-installer.sh` covers normal-user execution, accidental root with and without `SUDO_USER`, user-owned units, and the absence of root-owned files in the user home.

- **`install/pihole/root-cleanup`**: standalone root-only helper (run via `sudo` or `pkexec`) that removes exactly the artifacts an accidental root run of the installer leaves in `/root` — byte-exact content comparison only, so no other root data can ever be touched. Used to clean the real incident on this workstation (verified: only the pre-existing `/root/.config/btop` remained).

- **`pihole-password` rewritten (acceptance-test fix)**: the previous single-session variant fed the remote script through a heredoc, which destroyed the PTY (`ssh -t` refuses when stdin is not a terminal) and inverted the success condition (it printed "password changed" after failures). Now it is the minimal native flow — `ssh -t raspi 'sudo -k; sudo docker exec -it pihole pihole setpassword'` plus record removal — with stdin/stdout/stderr passed through untouched, sudo authenticating before Pi-hole prompts, honest exit-status propagation, and no plaintext record written anywhere. Regression-tested (6/6): PTY preservation, success/failure/cancellation/ssh-failure paths, and no false success reporting.

- **Review fixes**: `pihole-password` reports record-cleanup failure as a distinct exit-2 outcome instead of claiming "no plaintext copy exists" (the exit status is captured before any condition test clobbers it); tests assert the real `ssh -t` invocation argv, the setpassword-before-cleanup ordering, and all failure/cancellation propagation (8/8).
