"""Send a local working-tree snapshot to the trusted Intel Mac over OpenSSH."""
import argparse
import io
import json
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tarfile
import tempfile
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
SSH = ["ssh.exe", "-T", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes",
       "-o", "ConnectTimeout=45", "-o", "ForwardAgent=no", "-o", "ServerAliveInterval=30",
       "micloud-mac"]
PATHS = ["assets", "lib", "macos", "arb", "plugins", "core", "services/helper",
         "pubspec.yaml", "pubspec.lock", "build.yaml", "build_config.yaml",
         "analysis_options.yaml", "lint_options.yaml", "setup.dart", "distribute_options.yaml",
         "tool/prism-hover.patch", "tool/verify-macos-dmg.sh"]
MODULES = ["core/Clash.Meta", "plugins/prism_ui"]
KEYS = ["PANEL_BASE_URL", "MICLOUD_BASE_URL", "PANEL_WEB_URL"]


def git_files(base, *args):
    data = subprocess.check_output(["git", "ls-files", "-z", *args], cwd=base)
    return {s.decode() for s in data.split(b"\0") if s}


def sources():
    files = git_files(ROOT, "--recurse-submodules", "--", *PATHS)
    new = git_files(ROOT, "--others", "--exclude-standard", "--", *PATHS)
    for module in MODULES:
        new.update(module + "/" + s for s in
                   git_files(ROOT / module, "--others", "--exclude-standard"))
    # Never copy local credentials, Git history, build caches or arbitrary new files.
    files.update(s for s in new if Path(s).suffix.lower() in {
        ".dart", ".go", ".rs", ".swift", ".h", ".m", ".mm", ".arb", ".png", ".svg"})
    for name in sorted(files):
        if any(part in {".git", ".micloud", ".ssh"} or part.startswith(".env")
               for part in Path(name).parts):
            continue
        path = ROOT / name
        if path.suffix.lower() in {".pem", ".p12", ".key", ".pfx", ".keystore", ".jks", ".mobileprovision"}:
            continue
        if path.is_symlink() or not path.resolve().is_relative_to(ROOT):
            raise ValueError(f"Refusing source link: {name}")
        if path.is_file():
            yield name


def settings(mode):
    config = ROOT / ".micloud/dev.json"
    cfg = json.loads(config.read_text(encoding="utf-8-sig")) if config.exists() else {}
    values = {}
    for key in KEYS:
        url = (cfg.get(key) or "").strip()
        if not url:
            print(f"{key} unset: " + ("Mac localhost" if mode == "debug" else "startup test only"))
            continue
        parsed = urlsplit(url)
        if (parsed.scheme not in ("https", "http") or not parsed.hostname or
                parsed.username is not None or parsed.query or parsed.fragment or
                re.search(r"[\s\\?#]", url) or parsed.port == 0):
            raise ValueError(f"Invalid {key} in .micloud/dev.json")
        if mode != "debug" and parsed.scheme != "https":
            print(f"Skipping HTTP {key} in release mode (startup test only)")
            continue
        values[key] = url
    return values


def package(output, mode):
    names = list(sources())
    for required in ["core/Clash.Meta/go.mod", "plugins/prism_ui/pubspec.yaml",
                     "macos/Runner/Release.entitlements", "tool/verify-macos-dmg.sh"]:
        if required not in names:
            raise ValueError(f"Missing {required}. Check git submodule update --init --recursive")
    workflow = (ROOT / ".github/workflows/build.yaml").read_text(encoding="utf-8")
    ca = re.search(r"CA_BUNDLE: (cacert-[\d-]+\.pem)\s+CA_BUNDLE_SHA256: ([a-f0-9]{64})", workflow)
    if not ca:
        raise ValueError("Missing CA pin in release workflow")
    with tarfile.open(fileobj=output, mode="w:gz", compresslevel=2) as archive:
        def add(name, data):
            entry = tarfile.TarInfo(name)
            entry.size = len(data)
            archive.addfile(entry, io.BytesIO(data))

        for name in names:
            data = (ROOT / name).read_bytes()
            if name.endswith((".sh", ".patch", ".sum", ".mod", ".dart")):
                data = data.replace(b"\r\n", b"\n")
            add(name, data)
        add("mac-ca.txt", (" ".join(ca.groups()) + "\n").encode())
        add("mac-services.txt", "".join(f"{k}={v}\n" for k, v in settings(mode).items()).encode())
    print(f"{len(names)} source files, {output.tell() / 1048576:.1f} MiB", flush=True)
    output.seek(0)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["check", "debug", "release", "dmg"])
    parser.add_argument("--dry-run", action="store_true", help="Validate local archive without SSH")
    args = parser.parse_args()
    script = (ROOT / "tool/remote-macos.sh").read_text(encoding="utf-8")
    toolchain = (ROOT / "plugins/rust_api/rust/rust-toolchain.toml").read_text(encoding="utf-8")
    pin = re.search(r'^channel\s*=\s*"(\d+\.\d+\.\d+)"', toolchain, re.MULTILINE)
    if not pin:
        raise ValueError("Missing project Rust version. Check the Rust toolchain file.")
    script = "export MICLOUD_RUST_VERSION=" + pin[1] + "\n" + script
    command = "/bin/bash -c " + shlex.quote(script) + " micloud " + args.mode
    if not args.dry_run:
        print("Checking micloud-mac via SSH ...", flush=True)
        subprocess.run([*SSH, "/bin/bash -s -- check"], input=script.encode(), check=True)
    if args.mode == "check":
        return
    local = ROOT / ".micloud"
    local.mkdir(exist_ok=True)
    with tempfile.TemporaryFile(dir=local) as snapshot:
        package(snapshot, args.mode)
        if args.dry_run:
            with tarfile.open(fileobj=snapshot) as archive:
                assert archive.getmember("lib/main.dart").size > 0
                assert not any(n.startswith((".micloud/", ".git/")) for n in archive.getnames())
            return
        subprocess.run([*SSH, command], stdin=snapshot, check=True)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        if isinstance(error, subprocess.CalledProcessError):
            print(f"Command failed: {error.cmd[0]} (exit {error.returncode})", file=sys.stderr)
        else:
            print(error, file=sys.stderr)
        sys.exit(1)
