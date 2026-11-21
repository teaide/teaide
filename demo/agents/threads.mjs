// Seeds a scratch copy of a demo project with the Ask threads its replay script records under "threads": the
// checkout's id in .teaide/project.json (the core adds the project's identity, derived from the first commit), private threads in .teaide/chat/journal.jsonl, and shared threads as
// sheets in .teaide/threads/ (one event per line, sorted by time and id), the way the core writes them.
// "@owner" in an author's name becomes the person who runs the demo (TEAIDE_NAME, else USER).
// Usage: node demo/agents/threads.mjs <replay script> <project folder>
import { mkdirSync, readFileSync, writeFileSync, existsSync } from "node:fs";
import { join } from "node:path";

const [script, project] = process.argv.slice(2);
const recorded = JSON.parse(readFileSync(script, "utf8")).threads;
if (recorded === undefined) process.exit(0);
const owner = process.env.TEAIDE_NAME || process.env.USER || process.env.LOGNAME || "owner";
const line = (event) => JSON.stringify(event).replaceAll('"name":"@owner"', `"name":${JSON.stringify(owner)}`) + "\n";
const sorted = (events) =>
  [...events].sort((one, other) => one.time - other.time || one.count - other.count || (one.id < other.id ? -1 : one.id > other.id ? 1 : 0));
const teaide = join(project, ".teaide");
mkdirSync(join(teaide, "chat"), { recursive: true });
mkdirSync(join(teaide, "threads"), { recursive: true });
if (!existsSync(join(teaide, "project.json"))) writeFileSync(join(teaide, "project.json"), JSON.stringify({ checkout: recorded.replica }, null, 2) + "\n");
writeFileSync(
  join(teaide, "chat", "journal.jsonl"),
  recorded.conversations
    .filter((conversation) => !conversation.shared)
    .flatMap((conversation) => sorted(conversation.events))
    .map(line)
    .join(""),
);
for (const conversation of recorded.conversations.filter((conversation) => conversation.shared))
  writeFileSync(join(teaide, "threads", `${conversation.id}.jsonl`), sorted(conversation.events).map(line).join(""));
writeFileSync(join(teaide, "threads", ".gitattributes"), "*.jsonl merge=union\n");
