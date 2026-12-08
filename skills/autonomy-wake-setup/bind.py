#!/usr/bin/env python3
"""Permit the approved workspace's Observer on the active parent's generation."""
import json
import os
import re
import stat
import subprocess
import sys
from pathlib import Path

OBSERVER_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}")


def autonomy(operation, payload=None):
    return json.loads(subprocess.run(
        ["harnexus", "autonomy", operation],
        input=json.dumps(payload) if payload is not None else "",
        capture_output=True, text=True, check=True, timeout=8,
    ).stdout)


def bind(generation):
    config_home = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    config = config_home / "harnexus" / "autonomy-observers.json"
    try:
        descriptor = os.open(config, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except FileNotFoundError:
        return

    with os.fdopen(descriptor) as file:
        info = os.fstat(file.fileno())
        if info.st_uid != os.getuid() or not stat.S_ISREG(info.st_mode) or info.st_mode & 0o077:
            raise ValueError("observer configuration must be a private regular file")
        settings = json.load(file)

    if not isinstance(settings, dict):
        raise ValueError("invalid observer configuration")
    approved = settings.get(str(Path.cwd().resolve()))
    if approved is None:
        return

    name = approved["observer"]
    repositories = approved["repositories"]
    if (not isinstance(name, str) or not OBSERVER_NAME.fullmatch(name) or
            not isinstance(repositories, list) or not repositories or
            any(not isinstance(repo, str) or not repo.strip() for repo in repositories)):
        raise ValueError("invalid observer approval")

    # The allowed repositories are judged on this status, so bind only the generation it describes.
    parent = autonomy("status")
    if parent["active"] is not True or parent["generation"] != generation:
        raise ValueError("parent is inactive or generation changed")

    subjects = parent["repositories"]
    if not subjects or not set(subjects) <= set(repositories):
        return

    source = f"observer:{name}"
    receipt = autonomy("bind", {"generation": generation, "sourceThreadId": source})
    if receipt != {"threadId": parent["threadId"], "generation": generation, "sourceThreadId": source}:
        raise ValueError("Observer binding was not confirmed")


if __name__ == "__main__":
    try:
        if len(sys.argv) != 2 or not sys.argv[1].strip():
            raise ValueError("usage: bind.py GENERATION")
        bind(sys.argv[1])
    except (KeyError, ValueError, TypeError, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"Observer binding unchanged: {error}")
