#!/bin/sh
set -eu
case "$*" in
  "watch status --json") echo '{"prs":[]}' ;;
  "observer event fake observer")
    [ "$#" = 3 ] && [ "$3" = "fake observer" ] || exit 2
    [ "$(cat)" = '{"prompt":"a & b"}' ] || exit 2
    printf '{"outcome":"%s"}\n' "$FAKE_OUTCOME"
    exit 1 ;;
  "pr overview fake?x=1&y=2")
    [ "$#" = 3 ] && [ -z "$(cat)" ] || exit 2
    echo '{"data":{}}' ;;
  *) echo 'invalid output' ;;
esac
