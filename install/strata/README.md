# Optional Strata Nano for OpenCode V2

Tested on Omarchy x86-64, Ryzen 5700X, 62 GiB usable RAM, RTX 5070
(12 GB, driver 620.85.02), Python 3.14, Magnitude 0.3.41 and OpenCode 2.6.7.
Requires the managed Magnitude user service,
Python 3.12+, curl, systemd user manager, flock, ss and nvidia-smi.
Allow 35 GB disk space. Run **only** on a compatible single-GPU machine.
The regular dotfiles installer does not invoke this setup.

## Installation and use

From the checkout, after finishing all local inference requests and waiting
for Magnitude to unload (`~/.magnitude/bin/magnitude status`):

```bash
python3 install/strata/setup.py
opencode models | grep -E 'strata/|magnitude/qwen4'
```

Select `strata/mistral-5-nano-95b-iq2-xxs`; send a message and the
plugin loads Mistral automatically. Select `magnitude/qwen4-35b-a3b:iq2s` (524288
tokens) in `/models` to switch back.
### Three-engine switch

For an existing installation with local weights, run `python3 install/strata/install_switch.py`
from the checkout. This only installs the helper and plugin. It refuses unknown
versions and linked destinations. The OpenCode config merge adds the local
`magnitude/nano-95b:iq2-xxs` alias; keep the full provider-side model IDs.
Use `/reload` in OpenCode. The first chat request selects a model. The hook
recognizes the exact local Ollama, Magnitude and Strata chat endpoints. It
passes only a validated target to `~/.local/bin/local-model`, never the prompt
or credentials. No additional listeners or persistent schedulers are required.

Manual diagnostics: `local-model mimo-v2.6:agent128k`, `local-model qwen`,
`local-model nano` (Magnitude 32K), `local-model mistral` (Strata 256K), or
`local-model idle`. `ollama ps`, `~/.magnitude/bin/magnitude models list`,
`systemctl --user is-active strata-nano`, `free -m` and `nvidia-smi` show state.
The Ollama service stays available. A profile switch uses `keep_alive: 0`;
Magnitude uses its own `models stop` and `models load`; Strata runs on demand.
Startup checks require 40960 MiB available RAM and 9874 MiB free VRAM.
The helper checks ten-second full memory pressure before new nonresident
loads and waits up to 25 seconds for headroom. It cannot reserve future VRAM.
If a switch fails, check those readings and the journal, finish external
requests, then retry. Do not remove lock files to force a switch.

Automatic calls queue for the per-user lock for up to 200 seconds. The
plugin sends the local request with redirects disabled, holding the helper
lock through response headers. A `finally` block closes the pipe on errors
as well. Busy checks protect ongoing streams. Switching the last local session to a cloud
model attempts to release its idle model. A busy release does not block cloud
access. Other sessions and direct API clients can keep a model resident.

### Tool troubleshooting

Use the project root as the working directory. If relative paths lead to
exploratory directory reads, specify an absolute path and an explicit stop
condition. Inspect the tool result for permission rejection or a missing file.
Do not grant extra directory access to fix a retry. The MiMo primary request
hook omits tools on the next step after three consecutive identical single
`read` calls with identical string results. Other models, compaction, tools
and permissions are unchanged. Alternating calls can still repeat; for bounded
jobs use an agent-specific `steps` limit. A denied read and repeated successful
reads have both been observed. Neither alone proves a renderer defect.

The helper locks switches and rejects busy endpoints. Ollama can have idle
OpenCode discovery sockets: on this systemd installation, check the loopback
llama-server slots before unloading. Unmanaged clients cannot participate in
the switch lock, so avoid launching independent workloads during a switch.
Both units take the same nonblocking runtime lock before starting their
server. Use the command exclusively: direct engine launches bypass the lock.
Do not submit work during a switch: new clients may see a disconnected
endpoint. Strata has a 300-second graceful drain. The first switch stops the
old Magnitude process so its next start uses the new lock. The drop-in
assumes the standard `magnitude serve` command. Inspect custom overrides first.

After starting Mistral check `systemctl --user status strata-nano`, `ss -ltn 'sport = :8081'`
and `curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8081/v1/models`
(expect 401). For a functional check run
`opencode run -m strata/mistral-5-nano-95b-iq2-xxs 'Reply only with READY'`.
If loading fails inspect `journalctl --user -u strata-nano` locally, check
free memory, and run `local-model qwen` after the failed service exits.

## Provenance and privacy

`setup.py` pins the SHA-256 values, model revision and auxiliary files.
[Strata v0.2.44](https://github.com/Niko1221/Strata/releases/tag/v0.2.44)
at `464a7bde8c67caf98a65a971fa8bc9856720941c` ships Terminal and NCX
0.1.96 (engine build `3cc82e5a4e61`, CUDA 13, minimum driver 580.65).
The release feed's Ed25519 signature was checked against the tagged
`terminal/strata_control/update_keys.json` before pinning both archives.
The setup checks pinned hashes, not a moving feed. Existing version directories
are reused; start with a trusted installation. CUDA libraries are proprietary.
Review the [Mistral license](https://huggingface.co/mistralai/NemoChonk-Nano-95B-A7B-Preview/blob/main/LICENSE.md)
before use. Model weights, logs, backups and keys stay outside Git.

The local service uses offline mode, loopback, a private API key and
`NoNewPrivileges`. It still runs as your user. Keep `nano.key`, `nano.json`
and the OpenCode backup private. No remote images or server-side MCP.
Text-only, no DMTP-5 or projector downloads. No auto-update.

## 256K profile (2026-12-27)

Stop both idle engines before upgrading. Setup migrates managed 128K files
and keeps private backups. OpenCode allows up to 16384 output tokens within
262144 total. The helper checks one serving slot, 40 GiB available RAM
and 9874 MiB free VRAM (lowest successful start at 8 GiB). Close GPU-heavy
apps if needed. Additional GPU use after startup can still exhaust memory.

Streaming at temperature zero, 512 output cap, synthetic event logs with
three recovery codes at 2%, 50% and 98%, then reverse the requested order:

| Context / budget | Input | Prefill t/s | Decode t/s | First token s | Repeat s | Min free GPU MiB |
|---|---:|---:|---:|---:|---:|---:|
|128K / 8|129205|2138|79.8|60.64|1.36|2092|
|256K / 8|259636|1646–1728|74.5–77.3|150.64–158.05|1.81–1.90|825|
|256K / 8 installed service|259636|1713.8|79.1|151.84|1.77|749|
|256K / 7|259636|970|67.5|267.91|2.47|1949|

All completed pairs retrieved every code. The 256K repeats reused 258048
tokens. A 7.5 GiB run stopped during load under memory pressure. At 512K
the first request left 114 MiB free, triggering the 700 MiB abort guard.
1M was skipped. The guard only ran during testing.

For upgrade rollback after stopping idle Strata, restore `nano.json.before-256k`
and `local-model.before-256k` from `~/.local/share/strata` to `nano.json`
and `~/.local/bin/local-model` respectively. Restore the Strata provider
from `opencode.before-256k.json` in the same backup directory.

## Historical 128K measurements and limits

The original measurements below used automatic VRAM sizing. The updated
128K profile uses NCX `--vram-gib 8`, which reduces GPU expert cache
capacity to leave desktop headroom. It is a planner budget, not a driver
allocation limit. With Brave, Hyprland and Quickshell running, temporary
CUDA allocations simulated competing workloads. The same 117986-token
marker test passed at each starting free-memory level:

| Free MiB before | Minimum free MiB | Prefill t/s | Decode t/s | GPU expert slots |
|---:|---:|---:|---:|---:|
|9309|2312|2357.9|71.6|1064|
|8710|2299|2135.1|65.1|704|
|8193|2205|1926.9|60.7|402|

The 8200 MiB admission threshold rounds up the lowest verified start.
Lower values are unqualified. Memory is checked before stopping idle
Magnitude and again before launching Strata. A failure after stopping
the previous unit triggers a restart and readiness check of that unit.
The original request may need a retry. If recovery also fails, check
the unit logs. Run `python3 install/strata/test_switch.py` for offline checks.

2026-12-26, temperature 0, streaming. Warm `Reply only with READY`:
138.9 generated tokens/s without drafting vs 133.5 with drafting at 8K.
The 768-token coding run exhausted its budget in reasoning (113.6 vs
107.4 tokens/s, 64/143 drafts accepted). Vision identified a red PNG but
reduced available memory by roughly 1.2 GiB. Neither extension is enabled.

For each larger window repeat “The quick brown fox jumps over the lazy dog. ”
`floor(context * 0.09)` times between “Remember the identifier BLUE71. ”
and “Return only the identifier.” All markers were retrieved.

| Window | Input tokens | Prefill t/s | Decode t/s | First token s |
|---|---:|---:|---:|---:|
|16K|14766|2169.8|93.9|6.92|
|32K|29516|2283.3|91.2|13.07|
|64K|59006|2351.9|89.4|25.26|
|128K|117986|2366.7|88.1|50.13|
|256K|235946|1740.0|63.9|135.88|

128K was the largest tested window below a one-minute initial wait. Five
longer generations at 128K achieved 118–125.6 t/s. The short OpenCode
addition-fix test passed on both engines; load state differed.

Test guard: stop below 6 GiB available or on OOM/Xid. During load use 5 s
windows at 20% memory PSI or 32 MiB/s aggregate swap; during generation
3 s at 10% or 16 MiB/s. Require two consecutive disjoint breaches.
The temporary benchmark monitor is not installed. Production uses the service
limits (43 GiB cgroup memory, no cgroup swap) and preflight checks (40 GiB
available RAM and 9874 MiB free VRAM for 256K). No kernel settings are changed.

## Temporary Cargo and makepkg builds

On Omarchy `/tmp` may be tmpfs. A makepkg checkout there can leave several
GiB of Rust libraries per version. Check `findmnt -T "$HOME/.cache"` first.
From a trusted project directory, use **one** of these per-command overrides:

```bash
mkdir -p "$HOME/.cache/builds"
CARGO_TARGET_DIR="$(mktemp -d "$HOME/.cache/builds/cargo.XXXXXXXX")" cargo build
BUILDDIR="$(mktemp -d "$HOME/.cache/builds/pkg.XXXXXXXX")" makepkg --clean
```

For PKGBUILDs that copy `src-tauri/target/release/...` use BUILDDIR alone;
a global Cargo override breaks those paths. Keep normal project builds on
disk. Inspect remaining build directories for open files and needed outputs
before cleanup. Never remove the OpenCode session directory wholesale.

## Rollback

After requests finish, run `local-model qwen`. Move
`~/.config/opencode/plugins/local-inference-switch` to a private backup
outside the plugin directory and reload OpenCode. For switch-only upgrade rollback, restore `local-model` (0700) and `index.ts`
(0600) from `~/.local/share/strata/before-orchestration/` to `~/.local/bin/`
and `~/.config/opencode/plugins/local-inference-switch/` respectively, and reload.
The switch-only installer does not change `nano.json`.
For complete removal, remove only the `strata`
entry from `providers` in `~/.config/opencode/opencode.json`; compare with
`~/.local/share/strata/opencode.before-strata.json` privately. Move the
installed `~/.config/systemd/user/{strata-nano.service,magnitude.service.d/lock.conf}`
and `~/.local/bin/local-model` to a private backup. Run
`systemctl --user daemon-reload`. The next idle restart of Magnitude uses
the original unit. Leave `~/.local/share/strata` in place to retain models.
