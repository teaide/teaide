// Running a task's acceptance checks once its goal ended, against the tree its result lives in: the goal's worktree
// (what the agents merged) for project work, the repository itself otherwise; and the diff the goal made.
import { spawnSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { git } from "./repos.mjs";
import { caseOf, ofGoal } from "./journal.mjs";

export const changes = ({ project, goal, base, before }) => {
  const branch = `teaide/${goal}`;
  const branched = spawnSync("git", ["-C", project, "rev-parse", "--verify", "--quiet", branch], { encoding: "utf8" }).status === 0;
  const files = branched
    ? git(project, "diff", "--numstat", base, branch)
        .split("\n")
        .filter(Boolean)
        .map((line) => {
          const [added, removed, ...path] = line.split("\t");
          return { path: path.join("\t"), added: Number(added) || 0, removed: Number(removed) || 0 };
        })
    : [];
  const status = git(project, "status", "--porcelain");
  return { branch: branched ? branch : null, files, tree: status === before ? "unchanged" : "changed" };
};

const label = (check) =>
  ({
    command: () => `\`${check.run}\` passes`,
    file: () => `${check.path} exists${check.contains.length > 0 ? ` with ${check.contains.map((piece) => JSON.stringify(piece)).join(", ")}` : ""}${check.lacks.length > 0 ? ` without ${check.lacks.map((piece) => JSON.stringify(piece)).join(", ")}` : ""}`,
    absent: () => `${check.path} is gone`,
    widget: () => `widget ${check.name} runs${check.trial === "fine" ? " and draws live data" : ""}`,
    no_widget: () => "no widget is made",
    diff: () => `the change stays within ${check.within.join(", ")}${check.maxFiles === null ? "" : `, at most ${check.maxFiles} files`}`,
    untouched: () => "the repository is untouched",
    ended: () => `the goal ends ${check.ending}`,
    journal: () => `the journal has ${check.kind}${check.contains ? ` with ${JSON.stringify(check.contains)}` : ""}`,
  })[check.tag]();

export const widgetsOf = (config) => {
  const folder = join(config, "widgets");
  return existsSync(folder) ? readdirSync(folder).filter((name) => name.endsWith(".elm")).map((name) => name.slice(0, -4)) : [];
};

export const checked = ({ check, events, goal, project, result, config, diff, widgetsBefore }) => {
  const mine = ofGoal(events, goal);
  const problems = (() => {
    switch (check.tag) {
      case "command": {
        const ran = spawnSync("sh", ["-c", check.run], { cwd: check.place === "result" ? result : project, encoding: "utf8", timeout: 120000 });
        const said = `${ran.stdout ?? ""}${ran.stderr ?? ""}`.trim().split("\n").slice(-6).join(" / ");
        return ran.status === 0 ? [] : [`exit ${ran.status ?? ran.signal}: ${said}`];
      }
      case "file": {
        const path = join(result, check.path);
        if (!existsSync(path)) return ["missing"];
        const text = readFileSync(path, "utf8");
        return [
          ...check.contains.filter((piece) => !text.includes(piece)).map((piece) => `no ${JSON.stringify(piece)}`),
          ...check.lacks.filter((piece) => text.includes(piece)).map((piece) => `still ${JSON.stringify(piece)}`),
        ];
      }
      case "absent":
        return existsSync(join(result, check.path)) ? ["still there"] : [];
      case "widget": {
        const since = mine[0]?.seq ?? Infinity;
        const last = events.filter((event) => (event.kind === "widget.live" || event.kind === "widget.failed") && event.payload.widget === check.name && event.seq > since).at(-1);
        const namedTrial = mine.findLast((event) => event.kind === "agent.step" && event.payload.description.startsWith(`Tried ${check.name} with live data`));
        const made = events.find((event) => event.kind === "widget.made" && event.payload.goal === goal && event.payload.widget === check.name);
        const trial = namedTrial ?? (made && last && mine.find((event) =>
          event.kind === "agent.step" && event.seq > last.seq && event.seq < made.seq &&
          (event.payload.description === "The widget displayed live data" || event.payload.description.startsWith("Live data check: ")),
        ));
        if (!existsSync(join(config, "widgets", `${check.name}.elm`))) return [`${check.name}.elm is not in the person's widgets`];
        if (last === undefined) return ["it never ran"];
        if (last.kind === "widget.failed") return [`it fails: ${JSON.stringify(last.payload.failure).slice(0, 160)}`];
        if (check.trial === "any") return [];
        if (trial === undefined) return ["no trial on live data"];
        const description = trial.payload.description;
        return description === "The widget displayed live data" || description.endsWith("it drew their data") ? [] : [description];
      }
      case "no_widget":
        return widgetsOf(config)
          .filter((name) => !widgetsBefore.includes(name))
          .map((name) => `made ${name}`);
      case "diff": {
        const inside = (path) => check.within.some((allowed) => path === allowed || (allowed.endsWith("/") && path.startsWith(allowed)));
        if (diff.files.length === 0) return ["nothing changed"];
        return [
          ...diff.files.filter((file) => !inside(file.path)).map((file) => `also changed ${file.path}`),
          ...(check.maxFiles !== null && diff.files.length > check.maxFiles ? [`${diff.files.length} files`] : []),
        ];
      }
      case "untouched":
        return [...diff.files.map((file) => `the goal's branch changed ${file.path}`), ...(diff.tree === "changed" ? ["the working tree changed"] : [])];
      case "ended": {
        const ending = caseOf(mine.filter((event) => event.kind === "goal.ended").at(-1)?.payload.ending) ?? "never";
        return ending === check.ending ? [] : [`ended ${ending}`];
      }
      case "journal":
        return mine.some((event) => event.kind === check.kind && JSON.stringify(event.payload).includes(check.contains))
          ? []
          : [`no ${check.kind}${check.contains ? ` with ${JSON.stringify(check.contains)}` : ""}`];
    }
    return [`unknown check ${check.tag}`];
  })();
  return { check: label(check), outcome: problems.length === 0 ? "pass" : "fail", detail: problems.join("; ") };
};
