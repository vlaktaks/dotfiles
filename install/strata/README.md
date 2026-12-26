# Optional Strata Nano for OpenCode V2

Tested on Omarchy x86-64, Ryzen 5700X, 62 GiB usable RAM, RTX 5070
(12 GB, driver 620.85.02), Python 3.14, Magnitude 0.3.41 and OpenCode 2.6.7.
Requires the managed Magnitude user service, Qwen4 IQ2_S as default,
Python 3.12+, curl, systemd user manager, flock, ss and nvidia-smi.
Allow 35 GB disk space. Run **only** on a compatible single-GPU machine.
The regular dotfiles installer does not invoke this setup.

## Installation and use

From the checkout, after finishing all local inference requests and waiting
for Magnitude to unload (`~/.magnitude/bin/magnitude status`):

```bash
python3 install/strata/setup.py
local-model mistral
opencode models | grep -E 'strata/|magnitude/qwen4'
```

Select `strata/mistral-5-nano-95b-iq2-xxs` in `/models`. To switch back,
finish your local sessions, run `local-model qwen` and select
`magnitude/qwen4-35b-a3b:iq2s` (524288 tokens). Selection alone does not
start a server. The default stays Qwen4. Magnitude remains enabled on login;
Strata is on demand only. No OmniRoute credentials are involved.

The switch command serializes switches, refuses busy endpoints and waits for
Magnitude's automatic unload. Idle keep-alive sockets with empty queues are allowed.
Both units take the same nonblocking runtime lock before starting their
server. Use the command exclusively: direct engine launches bypass the lock.
Do not submit work during a switch: new clients may see a disconnected
endpoint. Strata has a 300-second graceful drain. The first switch stops the
old Magnitude process so its next start uses the new lock. The drop-in
assumes the standard `magnitude serve` command. Inspect custom overrides first.

Check `systemctl --user status strata-nano`, `ss -ltn 'sport = :8081'`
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

## Measurements and limits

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
available RAM and 9400 MiB free VRAM). No kernel settings are changed.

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

After requests finish, run `local-model qwen`. Remove only the `strata`
entry from `providers` in `~/.config/opencode/opencode.json`; compare with
`~/.local/share/strata/opencode.before-strata.json` privately. Move the
installed `~/.config/systemd/user/{strata-nano.service,magnitude.service.d/lock.conf}`
and `~/.local/bin/local-model` to a private backup. Run
`systemctl --user daemon-reload`. The next idle restart of Magnitude uses
the original unit. Leave `~/.local/share/strata` in place to retain models.
