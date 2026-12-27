"""Opt-in installation for the managed Magnitude unit and OpenCode V2."""
import hashlib
import json
import os
from pathlib import Path
import secrets
import subprocess as sp
import tarfile
import tempfile

os.umask(0o077)
here = Path(__file__).resolve().parent
home = Path.home()
root = home / ".local/share/strata"
units = home / ".config/systemd/user"
oc = home / ".config/opencode/opencode.json"
release = "https://github.com/Niko1221/Strata/releases/download/v0.2.44/"
ista = "https://huggingface.co/ISTA-DASLab/NemoChonk-Nano-95B-A7B-Preview-GSQ-RCO-GGUF/resolve/e91443894077fb5c48c426c242fe05e277bf9137/"
aux = "https://huggingface.co/strata-engine/NemoChonk-Nano-95B-A7B-Preview-Strata/resolve/d3b310494081437ae27c6617e733d733ce43a098/"
model = "NemoChonk-Nano-95B-A7B-Preview-GSQ-RCO-IQ2_XXS.gguf"
mid = "mistral-5-nano-95b-iq2-xxs"


def verify(path, expected):
    with path.open("rb") as src:
        if hashlib.file_digest(src, "sha256").hexdigest() != expected:
            raise SystemExit(f"Checksum mismatch: {path}")


def fetch(path, url, digest):
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists():
        with tempfile.NamedTemporaryFile(dir=path.parent) as tmp:
            sp.run(["curl", "-fsSL", "--proto", "=https", "-o", tmp.name, url], check=True)
            verify(Path(tmp.name), digest)
            os.link(tmp.name, path)
    verify(path, digest)


def create(path, data, mode=0o600, previous=None):
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists():
        if path.is_symlink() or path.stat().st_mode & 0o077:
            raise SystemExit(f"Unsafe permissions: {path}")
        old = path.read_bytes()
        if previous is not None and old == previous and old != data:
            create(root / (path.name + ".before-256k"), old, mode)
            with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
                tmp.write(data)
                os.fchmod(tmp.fileno(), mode)
            os.replace(tmp.name, path)
        elif old != data:
            raise SystemExit(f"Existing file differs: {path}")
        return
    with path.open("xb") as out:
        out.write(data)
    path.chmod(mode)


if oc.is_symlink() or "ExecStart=%h/.magnitude/bin/magnitude serve\n" not in (units / "magnitude.service").read_text():
    raise SystemExit("Expected regular OpenCode config and managed Magnitude service.")
original = oc.read_bytes()
config = json.loads(original)
if config.get("model") not in ("magnitude/qwen4-35b-a3b:iq2s", "strata/" + mid):
    raise SystemExit("Expected Qwen4 or Mistral as the current default.")
provider = {"name": "Strata (local)", "package": "@opencode/ai/providers/openai-compatible",
            "settings": {"baseURL": "http://127.0.0.1:8081/v1", "apiKey": "{file:~/.local/share/strata/nano.key}"},
            "models": {mid: {"name": "Mistral 5 Nano 95B (IQ2_XXS, 128K)", "limit": {"context": 131072, "output": 16384}, "modelID": mid}}}
existing = config["providers"].get("strata")
managed_128k = existing == provider
provider["models"][mid].update(name="Mistral 5 Nano 95B (IQ2_XXS, 256K)", limit={"context": 262144, "output": 16384})
if "strata" in config["providers"] and not managed_128k and existing != provider:
    raise SystemExit("Existing Strata provider differs.")
config["providers"]["strata"] = provider
for folder, archive, sha in [
    ("control", "strata-control-0.1.96-linux-x86_64.tar.gz", "44ed657d2937d18c30d934616429eb80455b0022ce7f9cb01dc7719a65bfdc88"),
    ("cuda13", "strata-nemochonk-0.1.96-linux-x86_64-cuda-cuda13.tar.gz", "c37467ac11654083f82c10183945128e0c2c4d12ed39cd00698f7277f2c62441")
]:
    dest = root / "v0.2.44" / folder
    if not dest.exists():
        dest.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=dest.parent) as stage:
            path = Path(stage) / archive
            fetch(path, release + archive, sha)
            with tarfile.open(path) as package:
                package.extractall(Path(stage) / "build", filter="data")
            (Path(stage) / "build").rename(dest)
verify(root / "v0.2.44/cuda13/strata-nemochonk", "ce177a5cfe8010c7192f7b415a3310cec6bb279cb80efc81cf9e0830174346c0")
for name, sha in [
    (model, "b989bc6f1353aae89e4678e8c46031fb3d699c4a245674e8d875a4c1f46b7906"),
    ("tokenizer/tekken.json", "27aeaa4a09f008272de4fb4636d39e11822ac0fe6b6c7431344a191d8f1bb70c"),
    ("tokenizer/tokenizer.json",
     "d1a79d6979bfe8037c6ef5cb42812ce9e0740261cdcdcd3e42e6e0d7d81547e3"),
    ("tokenizer/chat_template.jinja", "e4e23e1b23855c04f60e1b70371cf91e6d1f925e7e720b816a5df4ec5bcbf093"),
    ("tokenizer/generation_config.json", "cb53cc295b30798eca63e152db641fd89ef51bc06908fb1d99327d1a90998906")
]:
    fetch(root / "models" / name, (ista if name == model else aux) + name, sha)
key = root / "nano.key"
if not key.exists():
    create(key, secrets.token_hex(32).encode())
if key.is_symlink() or key.stat().st_mode & 0o077 or len(key.read_bytes()) != 64:
    raise SystemExit("Unsafe local key.")
path = str(root / "models" / model)
profile = dict(arch="nemochonk", model=path, model_name=mid, ctx=131072, mtp=False,
               tokenizer=str(root / "models/tokenizer"), exe=str(root / "v0.2.44/cuda13/strata-nemochonk"),
               args=["--model", path, "--ctx", "131072"], api_key=key.read_text())
old_profile = json.dumps(profile).encode()
profile["user_args"] = ["--vram-gib", "8"]
if (root / "nano.json").is_file() and (root / "nano.json").read_bytes() != old_profile:
    old_profile = json.dumps(profile).encode()
profile["ctx"] = 262144
profile["args"][-1] = str(profile["ctx"])
create(root / "nano.json", json.dumps(profile).encode(), previous=old_profile)
create(units / "strata-nano.service", (here / "strata-nano.service").read_bytes())
create(units / "magnitude.service.d/lock.conf", (here / "lock.conf").read_bytes())
helper = home / ".local/bin/local-model"
old = helper.read_bytes() if helper.is_file() else b""
if hashlib.sha256(old).hexdigest() not in {
    "7fde2518693242f045ceb8c33ef5e40f7141ec4ff7ff40b570f08e5ce518710f",
    "a72a5ee1ffd38a37961cd21dfdfb02a1fcd2debe79ae0749374643d8bc3d52bb",
}:
    old = None
create(helper, (here / "local-model").read_bytes(), 0o700, previous=old)
create(oc.parent / "plugins/local-inference-switch/index.ts", (here / "index.ts").read_bytes())
if oc.read_bytes() != original:
    raise SystemExit("OpenCode configuration changed; retry.")
config["model"] = "strata/" + mid
if config != json.loads(original):
    create(root / ("opencode.before-strata.json" if existing is None else "opencode.before-256k.json"), original)
    with tempfile.NamedTemporaryFile(dir=oc.parent, delete=False) as tmp:
        tmp.write((json.dumps(config, indent=2) + "\n").encode())
    os.replace(tmp.name, oc)
sp.run(["systemctl", "--user", "daemon-reload"], check=True)
