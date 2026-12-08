#!/usr/bin/env python3
"""Link the explicit-only autonomy Skills from this stable checkout into a host skill directory."""
import sys
from pathlib import Path

NAMES = ("autonomy-start", "autonomy-stop", "autonomy-wake-setup")


def link(directory: Path) -> None:
    if not directory.is_absolute():
        raise ValueError("specify an absolute skill directory")
    source = Path(__file__).resolve().parent.parent / "skills"
    pairs = [(source / name, directory / name) for name in NAMES]
    pending = []
    for src, dest in pairs:
        if not (src / "SKILL.md").is_file():
            raise ValueError(f"missing {src}/SKILL.md")
        if dest.is_symlink() and dest.resolve() == src:
            continue
        if dest.exists() or dest.is_symlink():
            raise ValueError(f"will not replace {dest}")
        pending.append((src, dest))
    directory.mkdir(parents=True, exist_ok=True)
    for src, dest in pending:
        dest.symlink_to(src, target_is_directory=True)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: link-autonomy-skills.py ABSOLUTE_SKILL_DIRECTORY")
    try:
        link(Path(sys.argv[1]))
    except (OSError, ValueError, RuntimeError) as error:
        sys.exit(str(error))
