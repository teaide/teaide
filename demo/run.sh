#!/bin/sh
# Starts the demo: a git copy of the Kaiten project with every demo widget, in the sandbox.
# Usage: demo/run.sh [--drip]   (--drip adds the widgets one by one)
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$here")
work=$(mktemp -d)
cp -R "$here/project/." "$work/"
(cd "$work" && git init -q && git add -A && git -c user.name=Кайтен -c user.email=dev@example.com commit -qm "Каталог и корзина" && echo "(* TODO: адрес может быть пустым — KAI-111 *)" >> src/log.ml)
mkdir -p "$work/widgets"
if [ "$1" = "--drip" ]; then
  exec "$root/_build/default/test/sandbox/sandbox.exe" "$work" "$root/_build/default/shell/www" --drip "$here/widgets"
fi
for file in "$here"/widgets/*.elm; do cp "$file" "$work/widgets/$(basename "$file" .elm | sed -E 's/^[0-9]+-//').elm"; done
exec "$root/_build/default/test/sandbox/sandbox.exe" "$work" "$root/_build/default/shell/www"
