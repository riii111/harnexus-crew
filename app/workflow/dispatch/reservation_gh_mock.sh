#!/bin/sh
set -eu
[ "$#" -eq 10 ]
[ "$1" = pr ]
[ "$2" = list ]
[ "$3" = --repo ]
[ "$4" = org/repo ]
[ "$5" = --state ]
[ "$6" = open ]
[ "$7" = --limit ]
[ "$8" = 101 ]
[ "$9" = --json ]
shift 9
[ "$1" = url,title,body,state,closingIssuesReferences ]
printf '%s\n' '[]'
