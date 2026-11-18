#!/bin/sh
# Builds widget files in a scratch copy of the demo project and prints each one's verdict.
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$here")
work=$(mktemp -d)
cp -R "$here/project/." "$work/"
(cd "$work" && git init -q && git add -A && git -c user.name=Kaiten -c user.email=dev@example.com commit -qm "Catalog and cart" && echo "(* TODO: address can be empty, KAI-111 *)" >> src/log.ml)
mkdir -p "$work/widgets"
strip() { basename "$1" .elm | sed -E 's/^[0-9]+-//'; }
for file in "$@"; do cp "$file" "$work/widgets/$(strip "$file").elm"; done
"$root/_build/default/test/sandbox/sandbox.exe" "$work" "$root/_build/default/shell/www" > "$work/.out" 2>&1 &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT
for file in "$@"; do
  name=$(strip "$file")
  verdict=""
  for i in $(seq 1 60); do
    log="$work/.teaide/log/events.jsonl"
    if [ -f "$log" ]; then
      if grep -q "\"widget.failed\",\"payload\":{\"widget\":\"$name\"" "$log"; then
        verdict="FAIL"; break
      fi
      if grep -q "\"widget.tree\",\"payload\":{\"widget\":\"$name\"" "$log"; then
        verdict="OK"; break
      fi
    fi
    sleep 0.5
  done
  case "$verdict" in
    OK) echo "OK   $name" ;;
    FAIL) echo "FAIL $name"; grep "\"widget.failed\",\"payload\":{\"widget\":\"$name\"" "$work/.teaide/log/events.jsonl" | tail -1 | python3 -c 'import json,sys; f = json.loads(sys.stdin.read())["payload"]["failure"]; print(f.get("report", json.dumps(f)))' ;;
    *) echo "NONE $name (no verdict in 30 s)" ;;
  esac
done
