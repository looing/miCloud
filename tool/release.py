"""Prepare and validate a miCloud release in a disposable CI checkout."""
import os
import re
import sys
from pathlib import Path
from urllib.parse import urlsplit

SERVICES = ("PANEL_BASE_URL", "MICLOUD_BASE_URL", "PANEL_WEB_URL")
ASSETS = (
    "android-arm64-v8a.apk", "android-armeabi-v7a.apk", "android-x86_64.apk",
    "windows-amd64-setup.exe", "windows-arm64-setup.exe",
    "macos-arm64.dmg", "macos-amd64.dmg", "linux-amd64.deb", "linux-arm64.deb",
)


def version_info(tag):
    if not re.fullmatch(r"v(?:0|[1-9][0-9]{0,2})(?:\.(?:0|[1-9][0-9]{0,2})){2}", tag):
        raise ValueError("Expected a stable tag like v1.0.0 (each part 0..999)")
    major, minor, patch = map(int, tag[1:].split("."))
    return tag[1:], 1 + major * 1000000 + minor * 1000 + patch


def validate(env):
    for key in SERVICES:
        value = env.get(key, "").strip()
        parsed = urlsplit(value)
        if (parsed.scheme != "https" or not parsed.hostname or parsed.username is not None
                or parsed.query or parsed.fragment or parsed.port == 0
                or any(c.isspace() for c in value)):
            raise ValueError(f"Set {key} to an HTTPS base URL in repository Variables")
    if env.get("SIGNING_CONFIGURED") != "true":
        raise ValueError("Set KEYSTORE, KEY_ALIAS, STORE_PASSWORD and KEY_PASSWORD in Secrets")


def prepare(pubspec, version, code):
    text, count = re.subn(r"^version: .*?$", f"version: {version}+{code}",
                          pubspec.read_text(encoding="utf-8"), flags=re.M)
    if count != 1:
        raise ValueError("Expected one pubspec version")
    pubspec.write_text(text, encoding="utf-8")


def verify(directory, version):
    for suffix in ASSETS:
        asset = directory / f"miCloud-{version}-{suffix}"
        if not asset.is_file() or not asset.stat().st_size:
            raise ValueError(f"Missing update asset {asset}")
    for asset in directory.iterdir():
        if not asset.is_file() or asset.suffix not in {".apk", ".exe", ".zip", ".deb", ".rpm", ".AppImage", ".dmg"}:
            raise ValueError(f"Unexpected release file {asset}")


if __name__ == "__main__":
    version, code = version_info(os.environ["GITHUB_REF_NAME"])
    command = sys.argv[1]
    if command == "validate":
        validate(os.environ)
    elif command == "prepare":
        prepare(Path("pubspec.yaml"), version, code)
    elif command == "verify":
        verify(Path("dist"), version)
    else:
        raise SystemExit("Expected validate, prepare or verify")
