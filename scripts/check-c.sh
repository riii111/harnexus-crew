#!/usr/bin/env bash
# Checks the formatting, warnings and static analysis of the hand-written C under app/, share/ and cmd/.
# Run it inside `nix develop` so clang-format and clang-tidy are the versions flake.nix pins.
set -euo pipefail

cd "$(dirname "$0")/.."
mapfile -t files < <(git ls-files 'app/*.c' 'share/*.c' 'cmd/*.c')

clang-format --dry-run --Werror "${files[@]}"

include="$(dirname "$(dirname "$(command -v moonc)")")/include"
# The flags after the include are the ones moon passes to its C compiler, so the analysis sees the same code.
clang-tidy --quiet "${files[@]}" -- \
  -I"$include" -fwrapv -fno-strict-aliasing -ffp-contract=off \
  -Wall -Wextra -Wconversion
