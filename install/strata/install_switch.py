"""Install only the local OpenCode switch, without fetching runtimes or models."""
import hashlib
import fcntl
import os
from pathlib import Path
import tempfile


def install(home):
    directory = os.open(home, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fcntl.flock(directory, fcntl.LOCK_EX | fcntl.LOCK_NB)
        update(home)
    finally:
        os.close(directory)


def replace(dest, data, mode):
    with tempfile.NamedTemporaryFile(dir=dest.parent, delete=False) as tmp:
        tmp.write(data)
        os.fchmod(tmp.fileno(), mode)
    try:
        os.replace(tmp.name, dest)
    finally:
        Path(tmp.name).unlink(missing_ok=True)


def update(home):
    base = Path(__file__).parent
    backup = home / ".local/share/strata/before-orchestration"
    files = [
        ("local-model", home / ".local/bin/local-model", 0o700, {
            "7fde2518693242f045ceb8c33ef5e40f7141ec4ff7ff40b570f08e5ce518710f",
            "a72a5ee1ffd38a37961cd21dfdfb02a1fcd2debe79ae0749374643d8bc3d52bb",
            "c77c7b8725cf4cece1d8931c6abe6fda467e11ce336a2e935bad6bebc2491926",
        }),
        ("index.ts", home / ".config/opencode/plugins/local-inference-switch/index.ts", 0o600,
         {"5a1949aad0c028e2842fa7ca7cabc058784640bc0f24d4562e4e254ba14da61a"}),
    ]
    changes = []
    for name, dest, mode, known in files:
        if dest.resolve() != dest or backup.resolve() != backup:
            raise SystemExit("Linked switch destination; inspect before installing")
        data = (base / name).read_bytes()
        old = dest.read_bytes() if dest.exists() else None
        if old is not None:
            if dest.stat().st_mode & 0o077 or dest.stat().st_uid != os.getuid():
                raise SystemExit(f"Unsafe permissions: {dest}")
            if old == data:
                if dest.stat().st_mode & 0o777 != mode:
                    dest.chmod(mode)
                continue
            if hashlib.sha256(old).hexdigest() not in known:
                raise SystemExit(f"Custom file preserved: {dest}")
            backup.mkdir(mode=0o700, parents=True, exist_ok=True)
            saved = backup / name
            if not saved.exists():
                with saved.open("xb") as out:
                    out.write(old)
            if saved.is_symlink() or saved.read_bytes() != old:
                raise SystemExit(f"Conflicting backup: {saved}")
        changes.append((dest, mode, data, old))
    applied = []
    try:
        for dest, mode, data, old in changes:
            dest.parent.mkdir(parents=True, exist_ok=True)
            if dest.resolve() != dest or (dest.read_bytes() if dest.exists() else None) != old:
                raise SystemExit(f"Concurrent change: {dest}")
            replace(dest, data, mode)
            applied.append((dest, mode, data, old))
    except BaseException:
        for dest, mode, data, old in reversed(applied):
            if dest.resolve() == dest and dest.read_bytes() == data:
                if old is None:
                    dest.unlink()
                else:
                    replace(dest, old, mode)
        raise


if __name__ == "__main__":
    os.umask(0o077)
    install(Path.home())
