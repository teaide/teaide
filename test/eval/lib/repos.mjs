// The repositories the tasks run on, each laid out fresh in a temporary folder as one commit: the sqlgg-like fixture
// (the e2e one, plus a tracked CLI stand-in, a dialect module with a TODO and a regression runner), and the taxonomy
// (TypeScript) and Dream (OCaml) demo projects at the commits their submodules pin.
import { execFileSync } from "node:child_process";
import { chmodSync, cpSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { makeSqlgg } from "../../e2e/fixtures/sqlgg.mjs";

export const fixture = "fixture-1";

export const dated = { GIT_AUTHOR_DATE: "2026-11-27T10:00:00Z", GIT_COMMITTER_DATE: "2026-11-27T10:00:00Z" };

export const git = (folder, ...args) => execFileSync("git", ["-C", folder, ...args], { encoding: "utf8" }).trim();

const dialect = `(* The SQL dialects sqlgg generates code for. *)
type t = Mysql | Postgresql | Sqlite | Tidb

let of_string = function
  | "mysql" -> Some Mysql
  | "postgresql" | "postgres" -> Some Postgresql
  | "sqlite" -> Some Sqlite
  | "tidb" -> Some Tidb
  | _ -> None

let to_string = function Mysql -> "mysql" | Postgresql -> "postgresql" | Sqlite -> "sqlite" | Tidb -> "tidb"

(* TODO: TiDB has supported RETURNING since 8.0; allow it there too. *)
let supports_returning = function Postgresql | Sqlite -> true | Mysql | Tidb -> false
`;

const gen = `(* Checks a statement against its dialect before any code is generated. *)
let check_returning dialect =
  if Dialect.supports_returning dialect then Ok ()
  else Error ("RETURNING is not supported in " ^ Dialect.to_string dialect)
`;

const runner = `#!/bin/sh
# Every test/*.sql through bin/sqlgg -gen xml, compared with its expected test/out/<name>.xml.
status=0
for sql in test/*.sql; do
  name=$(basename "$sql" .sql)
  if [ "$(bin/sqlgg -gen xml "$sql")" = "$(cat "test/out/$name.xml")" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name"
    status=1
  fi
done
exit $status
`;

const sqlgg = (project) => {
  makeSqlgg(project);
  mkdirSync(join(project, "bin"), { recursive: true });
  writeFileSync(join(project, "bin/sqlgg"), readFileSync(join(project, "_build/default/src/cli.exe"), "utf8"));
  chmodSync(join(project, "bin/sqlgg"), 0o755);
  writeFileSync(join(project, "dune-project"), "(lang dune 3.0)\n");
  writeFileSync(join(project, "src/dune"), "(library\n (name sqlgg))\n");
  writeFileSync(join(project, "src/dialect.ml"), dialect);
  writeFileSync(join(project, "src/gen.ml"), gen);
  writeFileSync(join(project, "test/run.sh"), runner);
  chmodSync(join(project, "test/run.sh"), 0o755);
  git(project, "add", "bin", "dune-project", "src", "test/run.sh");
  git(project, "commit", "-qm", "Track the CLI stand-in, the dialects and the regression runner");
};

const copied = (root, path) => (project) => {
  const source = join(root, path);
  if (!existsSync(join(source, "README.md"))) throw new Error(`${path} is not checked out: git submodule update --init ${path}`);
  cpSync(source, project, { recursive: true, filter: (from) => !/\/(\.git|node_modules|_build|_opam)(\/|$)/.test(from.slice(source.length)) });
  git(project, "init", "-q", "-b", "main");
  git(project, "config", "user.name", "Tester");
  git(project, "config", "user.email", "tester@example.com");
  git(project, "add", "-A");
  git(project, "commit", "-qm", `${path} at its pinned commit`);
};

export const pinned = (root, path) => git(root, "ls-tree", "HEAD", path).split(/\s+/)[2] ?? "";

export const sources = (root) => ({
  sqlgg: { pin: () => fixture, lay: sqlgg },
  taxonomy: { pin: () => pinned(root, "demo/projects/taxonomy"), lay: copied(root, "demo/projects/taxonomy") },
  dream: { pin: () => pinned(root, "demo/projects/dream"), lay: copied(root, "demo/projects/dream") },
});

export const laid = (root, task, project) => {
  const source = sources(root)[task.repo];
  const pin = source.pin();
  if (!(pin === task.commit || pin.startsWith(task.commit))) return { problem: `${task.repo} is at ${pin || "nothing"}, the task names ${task.commit}` };
  mkdirSync(project, { recursive: true });
  source.lay(project);
  writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
  return { head: git(project, "rev-parse", "HEAD"), status: git(project, "status", "--porcelain") };
};
