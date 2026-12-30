#!/usr/bin/env python3
"""Keep this UI/sharing release on the existing Dark Message wire format.

This is a byte-for-byte change-scope guard, not a cryptographic audit. The
functional Android/iOS compatibility tests still run in their native toolchains.
Run from any directory; no dependencies, network access or generated files.
"""

from pathlib import Path
import subprocess
import sys


BASELINE = "619f23c4c556fb814e620329e17e3035087eaa2a"
ROOT = Path(__file__).resolve().parents[1]
PROTECTED_PATHS = (
    "android/app/src/main/java/com/darkmessage/app/crypto",
    "android/app/src/main/java/com/darkmessage/app/core/constants/CryptoConstants.kt",
    "android/app/src/main/java/com/darkmessage/app/data/model/MessagePayload.kt",
    "ios/DarkMessage/Crypto",
)


def git(*args: str) -> bytes:
    return subprocess.check_output(["git", "-C", str(ROOT), *args])


def paths_in_baseline() -> list[str]:
    return [
        name.decode("utf-8")
        for name in git(
            "ls-tree", "-rz", "--name-only", BASELINE, "--", *PROTECTED_PATHS
        ).split(b"\0")
        if name
    ]


def main() -> int:
    baseline_paths = paths_in_baseline()
    if not baseline_paths:
        raise RuntimeError("No baseline protocol files found; cannot verify scope.")

    failures = []
    for relative in baseline_paths:
        current = ROOT / relative
        if current.is_symlink() or not current.is_file():
            failures.append(f"missing or replaced: {relative}")
        elif current.read_bytes() != git("show", f"{BASELINE}:{relative}"):
            failures.append(f"changed: {relative}")

    # Detect additions too, including untracked files during local verification.
    current_paths = set()
    for relative in PROTECTED_PATHS:
        path = ROOT / relative
        if path.is_dir():
            current_paths.update(
                item.relative_to(ROOT).as_posix()
                for item in path.rglob("*")
                if item.is_file() or item.is_symlink()
            )
        elif path.exists():
            current_paths.add(relative)
    failures.extend(
        f"added: {relative}" for relative in sorted(current_paths - set(baseline_paths))
    )

    if failures:
        print("Compatibility scope changed; this release must preserve the protocol:", file=sys.stderr)
        for failure in failures:
            print(f"  {failure}", file=sys.stderr)
        return 1

    print(
        f"Compatibility scope OK: {len(baseline_paths)} protocol files are byte-identical "
        f"to {BASELINE[:12]}. Native compatibility tests remain required."
    )
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
        print(f"Cannot verify compatibility scope: {error}", file=sys.stderr)
        sys.exit(1)
