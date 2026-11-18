# Taxonomy on local mocks

[shadcn-ui/taxonomy](https://github.com/shadcn-ui/taxonomy) (the `demo/projects/taxonomy` submodule) normally needs
MySQL/PlanetScale, a GitHub OAuth app, Postmark and Stripe. This folder makes a scratch copy of it run on one machine
with no account, so a person can click through every page. The submodule itself is never changed.

| Path | What it is |
| --- | --- |
| `taxonomy.patch` | Source changes, applied with `git apply` to a clone of the submodule. |
| `files/.env` | A complete environment for demo mode (`DEMO=1`); every value is a placeholder, not a secret. |
| `files/prisma/seed.mjs` | Demo data: Anya (`anya@taxonomy.dev`), six posts (three published, three drafts) and a PRO subscription. |
| `screens/` | Screenshots from the verification run. |

## Running it

In TeaIDE:

```sh
demo/run.sh --project taxonomy --install
```

The script clones the submodule into a scratch dir, applies the patch, copies `files/` in and commits the result as
"Run locally on mocks (DEMO=1)" (so the Changes widget starts clean). `--install` then runs `npm install`,
`prisma db push` (creates `prisma/dev.db`) and `prisma db seed`. The script does not start the app: the DevServer and
Preview widgets offer the project's `npm: dev` task, which runs `npm run dev` (`next dev -H 127.0.0.1`). Next prints
`url: http://127.0.0.1:3000` (or the next free port, `Port 3000 is in use, trying 3001 instead.`), the terminal
integration reports that URL, and the Preview frames it.

By hand, from the TeaIDE repo root:

```sh
git clone demo/projects/taxonomy /tmp/taxonomy
git -C /tmp/taxonomy apply "$PWD/demo/projects/taxonomy-mocks/taxonomy.patch"
cp -R demo/projects/taxonomy-mocks/files/. /tmp/taxonomy/
cd /tmp/taxonomy
npm install --no-audit --no-fund --ignore-scripts --legacy-peer-deps
node_modules/.bin/prisma db push
node_modules/.bin/prisma db seed      # rerun any time to reset the demo data
npm run dev                           # http://127.0.0.1:3000; on another port: npm run dev -- -p 3100
```

Sign in on `/login` with **Sign in as demo user**.

## What the patch changes

- **Database:** the Prisma datasource is SQLite (`file:./dev.db`). MySQL-only bits are gone: `@db.Text`, and
  `Post.content` is a `String` holding the Editor.js JSON (Prisma 4 has no `Json` on SQLite), so the PATCH route
  stringifies it and the editor parses it. `package.json` gets the `prisma.seed` command. The old MySQL migrations
  stay in `prisma/migrations`; use `prisma db push`, not `prisma migrate`.
- **Demo mode:** `env.mjs` accepts `DEMO` (`"0"` or `"1"`); `lib/demo.ts` exports `demo`, the demo user, or `null`
  when `DEMO` is not `1`. Without `DEMO=1` the app behaves as upstream.
- **Auth:** with `DEMO=1`, a NextAuth Credentials provider `demo` signs in as Anya (creating her if the seed has not
  run), and the login and register pages show **Sign in as demo user**. GitHub and email sign-in stay as they are and
  are inert with the placeholder keys: GitHub rejects the fake client id, and email sign-in sends nothing.
- **Host and port:** `npm run dev` binds `127.0.0.1`, the host TeaIDE serves on. The Preview then frames a same-site
  page, so NextAuth's `SameSite=Lax` cookies work inside it (framed from `localhost`, cross-site to the IDE, the
  browser drops them and sign-in fails). Binding the loopback address also makes Next move to the next port when
  another program holds 3000 (on a wildcard bind Next does not notice and prints a URL that reaches the other
  program). Redirects do not depend on `NEXTAUTH_URL` or the port: NextAuth's go through a demo `redirect` callback
  that keeps only the path, the Stripe stub and `/api/demo/stripe` answer with paths, and in demo mode the middleware
  redirects on `http://127.0.0.1:<port>` with `skipMiddlewareUrlNormalize` on, so Next turns its `Location` into a
  path (Next 13.4 rewrites `127.0.0.1` in middleware URLs to `localhost`, which would send a 127.0.0.1 page to
  another host without its cookies).
- **Postmark:** with `DEMO=1`, the client is a stub that sends nothing and logs the would-be email (including the
  sign-in link) to the server console.
- **Stripe:** with `DEMO=1`, the real Stripe SDK runs on a fake HTTP client: checkout and billing-portal sessions point
  to `/demo/stripe`, and subscription lookups return an active, not-cancelled subscription. `/demo/stripe` is a local
  stand-in page: on the PRO plan it offers **Cancel plan**, on the Free plan **Subscribe**; both post to
  `/api/demo/stripe`, which updates the user's plan the way the webhook would and returns to the billing page.
- **Node 26:** `next` is pinned to 13.4.19 (13.3's dev server throws `DataCloneError` on every page with
  `generateMetadata`, because newer Node cannot `structuredClone` a `URL`). The `contentlayer` CLI exits with
  `ERR_INVALID_ARG_TYPE` on Node 20+, so `dev` and `build` are plain `next dev` / `next build`: `next-contentlayer`
  generates the content in-process. `components/mdx-components.tsx` is a client component (Next 13.4 refuses
  `Image.propTypes` on the server), and the docs sidebar gets a missing React `key`.
- **Pins:** `@radix-ui/react-dialog` and `@radix-ui/react-alert-dialog` 1.0.3 and `eslint-plugin-tailwindcss` 3.11.0,
  the versions from upstream's `pnpm-lock.yaml`, so `tsc` and `npm run build` (lint, types, Contentlayer) pass with npm.

## Verified

On Node v26.13.1 with `npm run dev -- -p 3100` (the `.env` URLs left at port 3000) and headless Chrome
(playwright-core) on `http://127.0.0.1:3100`, no console or page errors and no failed requests on any page:

- signed out, `/dashboard` redirects to `/login?from=%2Fdashboard` on the same host
- `/`, `/pricing`, `/blog`, `/blog/server-client-components`, `/docs`, `/docs/documentation/code-blocks`, `/guides`,
  `/login` (screens 01 to 08)
- email sign-in reports "Check your email" and sends nothing
- demo sign-in lands on `/dashboard` (09) with the six seeded posts; signed in, `/login` redirects there
- `/editor/<id>`: title and body edited, saved, still there after a reload (10, 11)
- `/dashboard/billing` on the PRO plan (12); Manage Subscription opens the fake portal (13); Cancel plan returns on
  the Free plan; Upgrade to PRO opens the fake checkout (14); Subscribe returns on PRO
- `/dashboard/settings` (15): the name is saved
- in TeaIDE (sandbox, `TEAIDE_DEMO_WORLD=taxonomy`, a `demo/run.sh --project taxonomy --install` copy): `list_tasks`
  offers `npm: dev`; the Preview's Start runs it; with port 3000 held by another program Next moved to 3001 and the
  terminal integration reported `http://127.0.0.1:3001/`; the Preview framed it, and demo sign-in, billing and the
  fake portal work inside the frame (16); `stop_process` ends it

`npm run build` also passes.

## Still needs real accounts

- GitHub sign-in: `GITHUB_CLIENT_ID` and `GITHUB_CLIENT_SECRET` of a GitHub OAuth app.
- Email sign-in that delivers mail: `POSTMARK_API_TOKEN` and the two template ids, with `DEMO` unset.
- Real Stripe checkout, portal and webhooks: `STRIPE_API_KEY`, `STRIPE_WEBHOOK_SECRET`, `STRIPE_PRO_MONTHLY_PLAN_ID`,
  with `DEMO` unset.
- GitHub stars on the home page: `GITHUB_ACCESS_TOKEN` (with the placeholder the count is simply hidden).
- The network is still used for `npm install`, Prisma's engine download and the Inter font from Google Fonts.
