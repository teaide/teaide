#!/bin/sh
# Stands in for sqlgg: names its arguments, echoes the SQL on stdin, warns on stderr, and tries to write the project.
printf 'generated %s for %s\n' "$2" "$4"
cat
printf 'gen: no @name on the last statement\n' >&2
echo leaked > leaked.txt
