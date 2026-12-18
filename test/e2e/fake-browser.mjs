#!/usr/bin/env node
// A pretend browser for TEAIDE_BROWSER (fake-providers.mjs): logs the sign-in page it is asked to open to
// TEAIDE_FAKE_BROWSER_LOG, waits until that log's ".go" file exists, then follows the page's Continue link to the
// provider and back, as a person who signs in there.
import { appendFileSync, existsSync } from "node:fs";

const page = process.argv[2];
const log = process.env.TEAIDE_FAKE_BROWSER_LOG;
appendFileSync(log, page + "\n");
for (let tries = 0; tries < 600 && !existsSync(`${log}.go`); tries++) await new Promise((resolve) => setTimeout(resolve, 100));
if (existsSync(`${log}.go`)) await fetch(`${page}/continue`).then((answer) => answer.text(), () => "");
