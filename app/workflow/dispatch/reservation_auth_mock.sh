#!/bin/sh
set -eu
[ "$#" -eq 8 ]
[ "$1" = auth ]
[ "$2" = status ]
[ "$3" = --active ]
[ "$4" = --hostname ]
[ "$5" = github.com ]
[ "$6" = --no-refresh ]
[ "$7" = --json ]
[ "$8" = hosts ]
printf '%s\n' '{"hosts":{}}'
