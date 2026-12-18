#!/bin/sh
# Starts the demo on a scratch copy of a demo project. Agents are real teagent agents in the core, answered by the
# recorded model turns of a replay script (the replay provider: no tokens are spent).
# Usage: demo/run.sh [--step 1|2] [--project taxonomy|dream|kaiten] [--simulate] [--drip] [--install]
#   --step 1   (the default) First try: shadcn-ui/taxonomy, a real open-source Next.js full-stack app (submodule), with
#              every demo widget of demo/widgets, the demo world that tells its story (TEAIDE_DEMO_WORLD=taxonomy unless
#              set), the local mocks of demo/projects/taxonomy-mocks applied and committed, and the replay script
#              demo/agents/taxonomy.json ("Fix the posts API crash after the Prisma migration").
#   --step 2   Dream: aantron/dream, an OCaml web framework (submodule), in its own opam switch (run
#              demo/projects/dream-setup.sh once), with the programmer widgets of demo/widgets/dream, only the code
#              integrations on, and the replay script demo/agents/dream.json ("Add a /health route with a test").
#   --step 3   Onboarding on Dream: Step 2's project, plus the Dream team's organization workspace (demo/org/dream, a
#              git repository beside the scratch copy, with its Jira and Notion exports imported on start), the
#              project's CODEOWNERS and a shared thread, the team pack of Welcome widgets (demo/org/dream/packs/dream-team), the Dream demo
#              world (Sentry off until granted), and two cores: the newcomer Sam Okafor (backend) on the project, and
#              Maya Chen, the team lead who approves access, on the organization's workspace (her address is printed
#              as "Approver (Maya Chen): ..."). The replay script is demo/agents/onboarding.json (the mentor's answer,
#              the goal of DREAM-12).
#   --step 4   The shared review queue on Dream: Step 3's project and organization, one core owned by Ravi Patel
#              (an approver), and two more people who sign in to it through the organization's identity provider
#              (test/e2e/fixtures/idp.mjs, a local fixture): Maya Chen (approver) and Sam Okafor (builder). The policy
#              wants two approvals, one of them Maya's (CODEOWNERS gives her every path), and never the asker's.
#   --project  the same by project name: taxonomy (step 1), dream (step 2), onboarding (step 3), team (step 4), or kaiten, the
#              fictional Kaiten app (demo/project) with the Kaiten demo world and every demo widget.
#   --simulate runs the simulator (test/sandbox) instead of the core: its scripted goals play by themselves.
#   --drip     adds the widgets one by one instead of all at once (in the simulator).
#   --install  installs the project's npm dependencies, so TypeScript LSP resolves imports;
#              for taxonomy also creates and seeds its SQLite database. Step 2 needs no install: the setup script
#              built it, and the scratch copy reuses that build.
# Another model: write .teaide/model.json in the scratch copy ({"provider":"command","command":"claude","args":["-p"]}
# or {"provider":"anthropic"} with ANTHROPIC_API_KEY) and restart.
# TEAIDE_DEMO_DIR=<empty or new folder> makes the scratch copy there instead of in a fresh temporary folder.
# Neither app is started here: for taxonomy the DevServer and Preview widgets start its `npm: dev` task; for Dream the
# HTTP widget starts an example server through the terminal integration.
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$here")
# The demo's scratch copy is built here from the demo's own sources, so the cores trust it at start (core/trust).
export TEAIDE_TRUST="${TEAIDE_TRUST:-yes}"
project=taxonomy
drip=no
simulate=no
install=no
usage="usage: demo/run.sh [--step 1|2|3|4] [--project taxonomy|dream|onboarding|team|kaiten] [--simulate] [--drip] [--install]"
while [ $# -gt 0 ]; do
  case "$1" in
    --step)
      case "$2" in
        1) project=taxonomy ;;
        2) project=dream ;;
        3) project=onboarding ;;
        4) project=team ;;
        *) echo "$usage" >&2; exit 2 ;;
      esac
      shift 2 ;;
    --project) project=$2; shift 2 ;;
    --drip) drip=yes; simulate=yes; shift ;;
    --simulate) simulate=yes; shift ;;
    --install) install=yes; shift ;;
    *) echo "$usage" >&2; exit 2 ;;
  esac
done
widgets="$here/widgets"
script="$here/agents/taxonomy.json"
work=${TEAIDE_DEMO_DIR:-$(mktemp -d)}
mkdir -p "$work"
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
    printf '/.teaide/*\n!/.teaide/threads/\nwidgets/\npackage-lock.json\nprisma/dev.db\nprisma/dev.db-journal\nsrc/report.ml\nsrc/csv.ml\nsrc/auth/\nsrc/http/\n' >> "$work/.git/info/exclude"
    mocks="$here/projects/taxonomy-mocks"
    git -C "$work" apply "$mocks/taxonomy.patch"
    cp -R "$mocks/files/." "$work/"
    git -C "$work" add -A
    git -C "$work" -c user.name=Taxonomy -c user.email=dev@example.com commit -qm "Run locally on mocks (DEMO=1)"
    node "$here/agents/threads.mjs" "$script" "$work"
    git -C "$work" add .teaide/threads
    git -C "$work" -c user.name="Maya Chen" -c user.email=maya@example.com commit -qm "Share the Ask thread on silent 500s in the API routes"
    # The demo world's repository, so the review queue reads its pull requests (Claude Code, Codex, Cursor, Copilot, Devin)
    git -C "$work" remote add github https://github.com/taxonomy-team/taxonomy.git
    export TEAIDE_DEMO_WORLD="${TEAIDE_DEMO_WORLD:-taxonomy}"
    # Waiting for you stands at the demo world's morning, with what came overnight still new
    export TEAIDE_WAITING_NOW="${TEAIDE_WAITING_NOW:-2026-11-19T06:00:00Z}"
    mkdir -p "$work/.teaide"
    printf '{"following":["sentry","github","linear","datadog","stripe"],"muted":[],"later":[],"seen":"2026-11-19T00:00:00Z"}\n' > "$work/.teaide/waiting.json"
    ;;
  dream|onboarding|team)
    source="$here/projects/dream"
    switch=${TEAIDE_DREAM_SWITCH:-teaide-dream}
    if [ -n "$TEAIDE_CACHE" ]; then cache=$TEAIDE_CACHE
    elif [ "$(uname)" = Darwin ]; then cache=$HOME/Library/Caches/teaide
    else cache=${XDG_CACHE_HOME:-$HOME/.cache}/teaide; fi
    if [ ! -f "$source/dream.opam" ]; then
      echo "demo/projects/dream is empty: run git submodule update --init demo/projects/dream" >&2
      exit 1
    fi
    if [ ! -d "$cache/dream-build/_build" ] || ! opam switch list --short 2>/dev/null | grep -qx "$switch"; then
      echo "Step 2 is not set up: run demo/projects/dream-setup.sh (once, about 13 minutes)" >&2
      exit 1
    fi
    rmdir "$work"
    git clone -q "$source" "$work"
    printf '/.teaide/*\n!/.teaide/threads/\nwidgets/\n_build/\n' >> "$work/.git/info/exclude"
    git -C "$work" apply "$here/projects/dream-demo/dream.patch"
    git -C "$work" add -A
    git -C "$work" -c user.name=Dream -c user.email=dev@example.com commit -qm "Build the demo's subset (no Mirage, no cram, examples with installed deps)"
    cp -Rc "$cache/dream-build/_build" "$work/_build" 2>/dev/null || cp -R "$cache/dream-build/_build" "$work/_build"
    mkdir -p "$work/.teaide"
    printf '{"opam_switch":"%s"}\n' "$switch" > "$work/.teaide/toolchain.json"
    "$root/_build/default/integrations/teaide_mcp.exe" catalog | python3 -c '
import json, sys
catalog = json.load(sys.stdin)
code = {"workspace", "git", "lsp", "terminal", "tests", "debug", "ocaml", "http"}
for entry in catalog["integrations"]:
    if entry["name"] not in code:
        entry["use"] = "off"
json.dump(catalog, sys.stdout, indent=2)
' > "$work/.teaide/integrations.json"
    widgets="$here/widgets/dream"
    script="$here/agents/dream.json"
    if [ "$project" = team ]; then
      export TEAIDE_DEMO_WORLD="${TEAIDE_DEMO_WORLD:-dream}"
      mkdir -p "$work/.github"
      cp "$here/projects/dream-demo/CODEOWNERS" "$work/.github/CODEOWNERS"
      git -C "$work" add .github/CODEOWNERS
      git -C "$work" -c user.name="Maya Chen" -c user.email=maya@dream.dev commit -qm "Name who reviews what (CODEOWNERS)"
      # The demo world's repository, so the shared queue reads its agents' pull requests
      git -C "$work" remote add github https://github.com/taxonomy-team/taxonomy.git
      python3 - "$work/.teaide/integrations.json" <<'PY'
import json, sys
path = sys.argv[1]
catalog = json.load(open(path))
for entry in catalog["integrations"]:
    if entry["name"] == "github":
        entry.update({"use": "live", "needs": [], "live": {"transport": "stdio", "command": "teaide-mcp", "args": ["github"], "env": {}}})
json.dump(catalog, open(path, "w"), indent=2)
PY
      team="$work-team"
      mkdir -p "$team/ravi/people/maya-chen/workspace"
      cp -R "$here/org/dream" "$team/ravi/org"
      python3 - "$team/ravi/org/policy.json" <<'PY'
import json, sys
path = sys.argv[1]
policy = json.load(open(path))
policy["review"] = [{"approvals": 1}, {"owned_by": "@maya-chen", "approvals": 2}, {"independent": True}]
json.dump(policy, open(path, "w"), indent=2)
PY
      git -C "$team/ravi/org" init -q
      git -C "$team/ravi/org" add -A
      git -C "$team/ravi/org" -c user.name="Maya Chen" -c user.email=maya@dream.dev commit -qm "The Dream team's workspace, with its review policy"
      printf '{"person":"ravi-patel","role":"Backend","team":"web"}\n' > "$team/ravi/profile.json"
      cp "$here/org/team/MayaPersonal.elm" "$team/ravi/people/maya-chen/workspace/Personal.elm"
      idp_port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
      client_secret=$(python3 -c 'import secrets; print(secrets.token_hex(24))')
      printf '{"issuer":"http://127.0.0.1:%s","client_id":"teaide","groups_claim":"groups","roles":{"dream-approvers":"approver","dream-builders":"builder","dream-staff":"member"}}\n' "$idp_port" > "$team/ravi/org/sso.json"
      (umask 077 && mkdir -p "$work/.teaide/team/secrets" && printf '%s' "$client_secret" > "$work/.teaide/team/secrets/sso-client")
      node "$root/test/e2e/fixtures/idp.mjs" "$idp_port" "$client_secret" "$here/org/team/idp-people.json" &
      idp=$!
    fi
    if [ "$project" = onboarding ]; then
      script="$here/agents/onboarding.json"
      export TEAIDE_DEMO_WORLD="${TEAIDE_DEMO_WORLD:-dream}"
      mkdir -p "$work/.github"
      cp "$here/projects/dream-demo/CODEOWNERS" "$work/.github/CODEOWNERS"
      git -C "$work" add .github/CODEOWNERS
      git -C "$work" -c user.name="Maya Chen" -c user.email=maya@dream.dev commit -qm "Name who reviews what (CODEOWNERS)"
      node "$here/agents/threads.mjs" "$script" "$work"
      git -C "$work" add .teaide/threads
      git -C "$work" -c user.name="Maya Chen" -c user.email=maya@dream.dev commit -qm "Share the thread on adding a route to dream-web"
      # The organization's workspace: a git repository the team owns, and each person's TeaIDE folder that joins it.
      team="$work-team"
      mkdir -p "$team/sam" "$team/maya"
      cp -R "$here/org/dream" "$team/org"
      git -C "$team/org" init -q
      git -C "$team/org" add -A
      git -C "$team/org" -c user.name="Maya Chen" -c user.email=maya@dream.dev commit -qm "The Dream team's workspace: layers, people, policy, docs, the Jira and Notion exports"
      mkdir -p "$team/org/.teaide"
      printf '/.teaide/\n' >> "$team/org/.git/info/exclude"
      "$root/_build/default/integrations/teaide_mcp.exe" catalog | python3 -c '
import json, sys
catalog = json.load(sys.stdin)
for entry in catalog["integrations"]:
    if entry["name"] not in {"workspace", "git"}:
        entry["use"] = "off"
json.dump(catalog, sys.stdout, indent=2)
' > "$team/org/.teaide/integrations.json"
      printf '{"provider":"replay","script":"%s"}\n' "$script" > "$team/org/.teaide/model.json"
      ln -s "$team/org" "$team/sam/org"
      ln -s "$team/org" "$team/maya/org"
      printf '{"person":"sam-okafor","role":"Backend","team":"web"}\n' > "$team/sam/profile.json"
      printf '{"person":"maya-chen","role":"Lead","team":"web"}\n' > "$team/maya/profile.json"
    fi
    ;;
  *) echo "unknown project: $project" >&2; exit 2 ;;
esac
if [ "$install" = yes ] && [ -f "$work/package.json" ]; then
  (cd "$work" && npm install --no-audit --no-fund --ignore-scripts --legacy-peer-deps >/dev/null 2>&1) || echo "npm install failed; LSP will run without dependencies" >&2
  if [ "$project" = taxonomy ]; then
    (cd "$work" && node_modules/.bin/prisma db push && node_modules/.bin/prisma db seed) >/dev/null 2>&1 || echo "prisma db push or seed failed; the taxonomy app will have no demo data" >&2
  fi
fi
mkdir -p "$work/widgets" "$work/.teaide"
printf '{"provider":"replay","script":"%s"}\n' "$script" > "$work/.teaide/model.json"
if [ "$drip" = yes ]; then
  exec "$root/_build/default/test/sandbox/sandbox.exe" "$work" "$root/_build/default/shell/www" --drip "$widgets"
fi
for folder in $widgets; do
  for file in "$folder"/*.elm; do cp "$file" "$work/widgets/$(basename "$file" .elm | sed -E 's/^[0-9]+-//').elm"; done
done
if [ "$simulate" = yes ]; then
  exec "$root/_build/default/test/sandbox/sandbox.exe" "$work" "$root/_build/default/shell/www"
fi
if [ "$project" = team ]; then
  trap 'kill $idp 2>/dev/null' EXIT INT TERM
  TEAIDE_TEAM_STORE=file TEAIDE_CONFIG="$team/ravi" TEAIDE_NAME="Ravi Patel" TEAIDE_QUEUE_EVERY=10 "$root/_build/default/core/bin/main.exe" "$work" --shell "$root/_build/default/shell/www" --packs "$root/packs" \
    | awk '/^TeaIDE: /{ origin = $2; sub(/\/\?token=.*$/, "", origin); sub(/^TeaIDE: /, "TeaIDE (Ravi Patel, owner): "); print; print "Maya Chen (approver) and Sam Okafor (builder): open " origin "/sso/start in another browser profile each, then Sign in as them"; fflush(); next } { print; fflush() }'
  exit $?
fi
if [ "$project" = onboarding ]; then
  TEAIDE_CONFIG="$team/maya" TEAIDE_NAME="Maya Chen" "$root/_build/default/core/bin/main.exe" "$team/org" --shell "$root/_build/default/shell/www" --packs "$root/packs" \
    | sed -u 's/^TeaIDE: /Approver (Maya Chen): /' &
  approver=$!
  trap 'kill $approver 2>/dev/null; pkill -f "main.exe $team/org" 2>/dev/null' EXIT INT TERM
  TEAIDE_CONFIG="$team/sam" TEAIDE_NAME="Sam Okafor" "$root/_build/default/core/bin/main.exe" "$work" --shell "$root/_build/default/shell/www" --packs "$root/packs"
  exit $?
fi
exec "$root/_build/default/core/bin/main.exe" "$work" --shell "$root/_build/default/shell/www" --packs "$root/packs"
