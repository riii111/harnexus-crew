#!/usr/bin/env python3
"""Bind the configured Observer from the approved workspace's active parent."""
import json
import os
import stat
import subprocess
import sys
from pathlib import Path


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

    source = approved["sourceThreadId"]
    repositories = approved["repositories"]
    if (not isinstance(source, str) or not source.strip() or
            not isinstance(repositories, list) or not repositories or
            any(not isinstance(repo, str) or not repo.strip() for repo in repositories)):
        raise ValueError("invalid observer approval")

    thread = os.environ.get("CODEX_THREAD_ID")
    if not thread or source == thread:
        raise ValueError("run from the actual parent thread")
    parent = autonomy("status")
    if (parent["threadId"] != thread or parent["active"] is not True or
            parent["generation"] != generation):
        raise ValueError("parent is inactive or generation changed")

    subjects = parent["repositories"]
    if not subjects or not set(subjects) <= set(repositories):
        return

    receipt = autonomy("bind", {"generation": generation, "sourceThreadId": source})
    if receipt != {"threadId": thread, "generation": generation, "sourceThreadId": source}:
        raise ValueError("Observer binding was not confirmed")


if __name__ == "__main__":
    try:
        if len(sys.argv) != 2 or not sys.argv[1].strip():
            raise ValueError("usage: bind.py GENERATION")
        bind(sys.argv[1])
    except (KeyError, ValueError, TypeError, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"Observer binding unchanged: {error}")
