#!/bin/sh
# Starts the demo in the sandbox, on a scratch copy of a demo project with every demo widget.
# Usage: demo/run.sh [--project kaiten|taxonomy] [--drip] [--install]
#   --project  kaiten (default): the fictional Kaiten app the demo integrations talk about;
#              taxonomy: shadcn-ui/taxonomy, a real open-source Next.js full-stack app (submodule),
#              with the local mocks of demo/projects/taxonomy-mocks applied and committed.
#   --drip     adds the widgets one by one instead of all at once.
#   --install  installs the project's npm dependencies, so TypeScript LSP resolves imports;
#              for taxonomy also creates and seeds its SQLite database.
# TEAIDE_DEMO_WORLD is exported as the project name, for the demo integrations.
# The taxonomy app is not started here: run `npm run dev` in the scratch copy (http://localhost:3000).
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$here")
project=kaiten
drip=no
install=no
while [ $# -gt 0 ]; do
  case "$1" in
    --project) project=$2; shift 2 ;;
    --drip) drip=yes; shift ;;
    --install) install=yes; shift ;;
    *) echo "usage: demo/run.sh [--project kaiten|taxonomy] [--drip] [--install]" >&2; exit 2 ;;
  esac
done
work=$(mktemp -d)
case "$project" in
  kaiten)
    cp -R "$here/project/." "$work/"
    (cd "$work" && git init -q && git add -A && git -c user.name=Kaiten -c user.email=dev@example.com commit -qm "Catalog and cart" && echo "(* TODO: address can be empty, KAI-111 *)" >> src/log.ml)
    ;;
  taxonomy)
    source="$here/projects/taxonomy"
    if [ ! -f "$source/package.json" ]; then
      echo "demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy" >&2
      exit 1
    fi
    rmdir "$work"
    git clone -q "$source" "$work"
    printf '.teaide/\nwidgets/\npackage-lock.json\nprisma/dev.db\nprisma/dev.db-journal\nsrc/report.ml\nsrc/csv.ml\nsrc/auth/\nsrc/http/\n' >> "$work/.git/info/exclude"
    mocks="$here/projects/taxonomy-mocks"
    git -C "$work" apply "$mocks/taxonomy.patch"
    cp -R "$mocks/files/." "$work/"
    git -C "$work" add -A
    git -C "$work" -c user.name=Taxonomy -c user.email=dev@example.com commit -qm "Run locally on mocks (DEMO=1)"
    ;;
  *) echo "unknown project: $project" >&2; exit 2 ;;
esac
export TEAIDE_DEMO_WORLD="$project"
if [ "$install" = yes ]; then
  (cd "$work" && npm install --no-audit --no-fund --ignore-scripts --legacy-peer-deps >/dev/null 2>&1) || echo "npm install failed; LSP will run without dependencies" >&2
  if [ "$project" = taxonomy ]; then
    (cd "$work" && node_modules/.bin/prisma db push && node_modules/.bin/prisma db seed) >/dev/null 2>&1 || echo "prisma db push or seed failed; the taxonomy app will have no demo data" >&2
  fi
fi
if [ "$project" = taxonomy ]; then
  echo "taxonomy is in $work; after --install, start it with: cd $work && npm run dev (http://localhost:3000)" >&2
fi
mkdir -p "$work/widgets"
if [ "$drip" = yes ]; then
  exec "$root/_build/default/test/sandbox/sandbox.exe" "$work" "$root/_build/default/shell/www" --drip "$here/widgets"
fi
for file in "$here"/widgets/*.elm; do cp "$file" "$work/widgets/$(basename "$file" .elm | sed -E 's/^[0-9]+-//').elm"; done
exec "$root/_build/default/test/sandbox/sandbox.exe" "$work" "$root/_build/default/shell/www"
