"""Compatibility entry point for scheduled monitor jobs."""

import os
import sys


if __name__ == "__main__":
    try:
        os.execvp("harnexus-crew", ["harnexus-crew", "monitor", *sys.argv[1:]])
    except OSError as error:
        sys.exit(f"Cannot start harnexus-crew monitor: {error}. Check PATH and install Crew with monitor support.")
