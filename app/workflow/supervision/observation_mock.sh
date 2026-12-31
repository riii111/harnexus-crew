#!/bin/sh
set -eu
case "$*" in
  "autonomy report-write")
    printf '%s\n' "$FAKE_REPORT_BODY"
    exit "$FAKE_REPORT_STATUS" ;;
  "watch status --json") echo '{"prs":[{"pending":0.0}]}' ;;
  "observer event fake observer")
    [ "$#" = 3 ] && [ "$3" = "fake observer" ] || exit 2
    [ "$(cat)" = '{"prompt":"a & b"}' ] || exit 2
    printf '{"outcome":"%s"}\n' "$FAKE_OUTCOME"
    exit 1 ;;
  "pr overview fake?x=1&y=2")
    [ "$#" = 3 ] && [ -z "$(cat)" ] || exit 2
    echo '{"data":{"required":1.0}}' ;;
  "pr checks fake") echo '{"data":{"status":"passed"}}'; exit 1 ;;
  *) echo 'invalid output' ;;
esac
