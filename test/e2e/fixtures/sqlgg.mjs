// A small sqlgg-like repository in a fresh folder: a stand-in for _build/default/src/cli.exe with sqlgg's -gen and
// -dialect flags, test/*.sql with their expected test/out/*.xml (posts.xml is stale), and an edit to test/posts.sql
// that is not committed. The real sqlgg is never read or run.
import { execFileSync } from "node:child_process";
import { mkdirSync, writeFileSync, chmodSync } from "node:fs";
import { join } from "node:path";

const cli = String.raw`#!/usr/bin/env node
// A stand-in for sqlgg's command line: -gen caml|cxx|java|xml, -dialect mysql|postgresql|sqlite|tidb, files or - for stdin.
const fs = require("fs");
const args = process.argv.slice(2);
let gen = "caml";
let dialect = "mysql";
const files = [];
for (let i = 0; i < args.length; i++) {
  if (args[i] === "-gen") gen = args[++i];
  else if (args[i] === "-dialect") dialect = args[++i];
  else files.push(args[i]);
}
if (!["caml", "cxx", "java", "xml"].includes(gen)) { console.error("Error: unknown generator " + gen); process.exit(2); }
if (!["mysql", "postgresql", "sqlite", "tidb"].includes(dialect)) { console.error("Error: unknown dialect " + dialect); process.exit(2); }
if (files.length === 0) { console.error("usage: cli.exe [-gen caml|cxx|java|xml] [-dialect mysql|postgresql|sqlite|tidb] file.sql|-"); process.exit(2); }
const text = files.map((file) => (file === "-" ? fs.readFileSync(0, "utf8") : fs.readFileSync(file, "utf8"))).join("\n");
const typeOf = (name) => (/^(id|.*_id|count|total|limit|offset)$/.test(name) ? "Int" : /_at$/.test(name) ? "Datetime" : "Text");
const statements = [];
const errors = [];
let line = 1;
let pending = null;
for (const chunk of text.split(";")) {
  const start = line;
  line += (chunk.match(/\n/g) || []).length;
  const lines = chunk.split("\n");
  const named = lines.map((l) => l.match(/^\s*--\s*@(\w+)/)).find(Boolean);
  if (named) pending = named[1];
  const body = lines.filter((l) => !/^\s*--/.test(l)).join("\n").trim();
  if (body === "") continue;
  const at = start + lines.findIndex((l) => l.trim() !== "" && !/^\s*--/.test(l));
  const lineOf = (word) => start + Math.max(0, lines.findIndex((l) => new RegExp(word, "i").test(l)));
  const keyword = body.split(/\s+/)[0].toUpperCase();
  const name = pending || "stmt" + (statements.length + 1);
  pending = null;
  const sql = body.replace(/\s+/g, " ");
  const params = [];
  for (const found of sql.matchAll(/[@:](\w+)|\?/g)) {
    const param = found[1] || "p" + (params.length + 1);
    if (!params.includes(param)) params.push(param);
  }
  if (!["SELECT", "INSERT", "UPDATE", "DELETE", "CREATE"].includes(keyword)) { errors.push("Error: line " + at + ": expected a statement, found " + body.split(/\s+/)[0]); continue; }
  if (/\bRETURNING\b/i.test(sql) && (dialect === "mysql" || dialect === "tidb")) { errors.push("Error: line " + lineOf("RETURNING") + ": RETURNING is not supported in " + dialect); continue; }
  let row = [];
  if (keyword === "SELECT") {
    const columns = sql.match(/^SELECT\s+(.*?)\s+FROM\s/i);
    if (!columns) { errors.push("Error: line " + at + ": SELECT needs FROM"); continue; }
    if (columns[1].trim() === "*") { errors.push("Error: line " + at + ": SELECT * needs the schema; list the columns"); continue; }
    row = columns[1].split(",").map((column) => {
      const alias = column.match(/\bAS\s+(\w+)\s*$/i);
      const plain = column.trim().split(".").pop();
      return alias ? alias[1] : /^COUNT\(/i.test(plain) ? "count" : plain;
    });
  }
  const returning = sql.match(/\bRETURNING\s+(.*)$/i);
  if (returning) row = returning[1].split(",").map((column) => column.trim());
  const kind = keyword.toLowerCase();
  statements.push({ name, sql, kind, params, row, cardinality: keyword === "SELECT" ? (/WHERE\s+id\s*=/i.test(sql) ? "0,1" : "n") : row.length > 0 ? "1" : "0" });
}
if (errors.length > 0) { for (const error of errors) console.error(error); process.exit(1); }
const ocaml = { Int: "Int64.t", Text: "string", Datetime: "string" };
const cxx = { Int: "int64_t", Text: "std::string", Datetime: "std::string" };
const java = { Int: "long", Text: "String", Datetime: "String" };
const escape = (text) => text.replace(/&/g, "&amp;").replace(/"/g, "&quot;").replace(/</g, "&lt;");
const out = [];
if (gen === "xml") {
  out.push('<?xml version="1.0"?>', "<sqlgg>");
  for (const s of statements) {
    out.push(' <stmt name="' + s.name + '" sql="' + escape(s.sql) + '" kind="' + s.kind + '" cardinality="' + s.cardinality + '">');
    out.push("  <in>", ...s.params.map((p) => '   <value name="' + p + '" type="' + typeOf(p) + '"/>'), "  </in>");
    out.push("  <out>", ...s.row.map((c) => '   <value name="' + c + '" type="' + typeOf(c) + '"/>'), "  </out>");
    out.push(" </stmt>");
  }
  out.push("</sqlgg>");
} else if (gen === "caml") {
  out.push("module Make (T : Sqlgg_traits.M) = struct");
  for (const s of statements) {
    const labels = s.params.map((p) => p + ":" + ocaml[typeOf(p)]);
    const row = s.row.length > 0 ? "(" + s.row.map((c) => c + ":" + ocaml[typeOf(c)]).join(" -> ") + " -> 'a) -> " : "";
    out.push("", "  (* " + s.name + " : T.t -> " + labels.map((l) => l + " -> ").join("") + row + (s.row.length > 0 ? "'a list" : "T.execute_response") + " *)");
    out.push("  let " + s.name + " db " + s.params.map((p) => "~" + p).join(" ") + (s.row.length > 0 ? " callback" : "") + " =");
    out.push("    T.select db " + JSON.stringify(s.sql) + " (fun p -> " + (s.params.map((p) => "T.set_param_" + typeOf(p) + " p " + p).join("; ") || "()") + ")");
  }
  out.push("", "end");
} else if (gen === "cxx") {
  out.push("template <class Traits>", "struct sqlgg {");
  for (const s of statements) {
    out.push("  // " + s.name + "(" + s.params.map((p) => cxx[typeOf(p)] + " " + p).join(", ") + ")" + (s.row.length > 0 ? " -> {" + s.row.map((c) => cxx[typeOf(c)] + " " + c).join("; ") + "}" : ""));
    out.push("  bool " + s.name + "(" + ["typename Traits::connection db"].concat(s.params.map((p) => cxx[typeOf(p)] + " " + p)).join(", ") + ");");
  }
  out.push("};");
} else {
  out.push("public class Sqlgg {");
  for (const s of statements) {
    out.push("  // " + s.name + "(" + s.params.map((p) => java[typeOf(p)] + " " + p).join(", ") + ")" + (s.row.length > 0 ? " -> (" + s.row.map((c) => java[typeOf(c)] + " " + c).join(", ") + ")" : ""));
    out.push("  public " + (s.row.length > 0 ? "List<Row>" : "int") + " " + s.name + "(" + s.params.map((p) => java[typeOf(p)] + " " + p).join(", ") + ") { ... }");
  }
  out.push("}");
}
console.log(out.join("\n"));
`;

const users = `-- @create_users
CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT, email TEXT);

-- @add_user
INSERT INTO users (name, email) VALUES (@name, @email);

-- @user_by_id
SELECT id, name, email FROM users WHERE id = @id;
`;
const posts = `-- @posts_of
SELECT id, title FROM posts WHERE user_id = @user_id;

-- @count_posts
SELECT COUNT(*) AS total FROM posts;
`;
const tags = `-- @tags_of
SELECT name FROM tags WHERE post_id = @post_id;
`;

export const makeSqlgg = (project) => {
  const git = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
  git("init", "-q", "-b", "main");
  git("config", "user.name", "Tester");
  git("config", "user.email", "tester@example.com");
  mkdirSync(join(project, "src"), { recursive: true });
  mkdirSync(join(project, "test/out"), { recursive: true });
  mkdirSync(join(project, "_build/default/src"), { recursive: true });
  writeFileSync(join(project, "README.md"), "# sqlgg\n\nSQL guided (code) generator.\n");
  writeFileSync(join(project, ".gitignore"), "_build/\nwidgets/\n");
  writeFileSync(join(project, "src/cli.ml"), "(* The command line: -gen, -dialect, files. *)\nlet () = Sqlgg.main ()\n");
  writeFileSync(join(project, "_build/default/src/cli.exe"), cli);
  chmodSync(join(project, "_build/default/src/cli.exe"), 0o755);
  const sql = { users, posts, tags };
  for (const [name, text] of Object.entries(sql)) writeFileSync(join(project, `test/${name}.sql`), text);
  for (const name of Object.keys(sql))
    writeFileSync(join(project, `test/out/${name}.xml`), execFileSync(join(project, "_build/default/src/cli.exe"), ["-gen", "xml", `test/${name}.sql`], { cwd: project, encoding: "utf8" }));
  writeFileSync(join(project, "test/out/tags.xml"), execFileSync(join(project, "_build/default/src/cli.exe"), ["-gen", "xml", "test/tags.sql"], { cwd: project, encoding: "utf8" }).replace('type="Text"', 'type="Datetime"'));
  git("add", "-A");
  git("commit", "-qm", "Start");
  writeFileSync(join(project, "test/posts.sql"), posts.replace("WHERE user_id = @user_id;", "WHERE user_id = @user_id LIMIT @limit;"));
  return git;
};
