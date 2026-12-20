# The Store's integrations

Checked 2026-12-18 against the vendors' own docs, their GitHub organisations and the npm and PyPI registries. They follow
the rules in `docs/research/2026-12-18-store-integrations.md`:
- each is the vendor's official MCP server;
- each acts as the person, with their own sign-in, kept on their machine;
- each reads what a turn needs, with no bulk copies.

The apps are in `examples/store/apps/<name>` and ship in the bundled catalog (`examples/store/build.sh`, signed with
the bundled catalog's key). How a server runs, and where its secrets are kept, is in `docs/store.md` ("MCP apps").

Titles are the vendors' names alone, with no "for TeaIDE". Icons are plain lettermarks, not the vendors' logos: no
logo is used until its owner's brand rules have been read for an app store listing. The apps have no screenshots yet,
because there are no real accounts to take them from.

## Shipped

"OAuth" means the person signs in on the vendor's site. TeaIDE registers itself there on the fly (RFC 7591) and uses
PKCE S256. The tokens stay in the app's `secrets/` folder.

On 2026-12-18 `probe oauth URL` (`core/integration/probe`) ran TeaIDE's own client against every OAuth server:
- each answered 401;
- discovery, registration and the authorization address all worked;
- nobody signed in.

| App | Official server | Licence | Version | Sign-in | Rights on the card | Notes |
|---|---|---|---|---|---|---|
| GitHub | remote `https://api.githubcopilot.com/mcp/` ([docs](https://github.com/github/github-mcp-server/blob/main/docs/remote-server.md)) | server code MIT ([repo](https://github.com/github/github-mcp-server)); GitHub runs it | remote | the person's token `GITHUB_PERSONAL_ACCESS_TOKEN` | connects to api.githubcopilot.com; asks for the token | No dynamic registration, so OAuth would need a GitHub OAuth App of TeaIDE's own. The local server is a Go binary or Docker image, which TeaIDE cannot run yet; `@modelcontextprotocol/server-github` is deprecated. |
| GitLab | remote `https://gitlab.com/api/v4/mcp` ([docs](https://docs.gitlab.com/user/gitlab_duo/model_context_protocol/mcp_server/)) | part of GitLab; GitLab runs it | remote | OAuth | connects to gitlab.com; sign-in there | On gitlab.com, a top-level group owner must allow MCP. Self-managed GitLab needs its own address (later). |
| Linear | remote `https://mcp.linear.app/mcp` ([docs](https://linear.app/docs/mcp)) | Linear runs it | remote | OAuth | connects to mcp.linear.app; sign-in there | |
| Jira and Confluence | remote `https://mcp.atlassian.com/v2/mcp` ([docs](https://support.atlassian.com/atlassian-rovo-mcp-server/docs/getting-started-with-the-atlassian-remote-mcp-server/)) | Atlassian runs it | remote | OAuth | connects to mcp.atlassian.com; sign-in there | An org admin may have to allow TeaIDE's redirect address in Atlassian's domain controls. |
| Notion | remote `https://mcp.notion.com/mcp` ([docs](https://developers.notion.com/docs/get-started-with-mcp)) | Notion runs it | remote | OAuth | connects to mcp.notion.com; sign-in there | Notion says it may retire its local server (`@notionhq/notion-mcp-server`, MIT). |
| Sentry | remote `https://mcp.sentry.dev/mcp` ([docs](https://mcp.sentry.dev/)) | Sentry runs it | remote | OAuth | connects to mcp.sentry.dev; sign-in there | The local `@sentry/mcp-server` is FSL-1.1-Apache-2.0 and is not used. |
| Datadog | remote `https://mcp.datadoghq.com/v1/mcp` ([docs](https://docs.datadoghq.com/bits_ai/mcp_server/setup/)) | Datadog runs it | remote | OAuth | connects to mcp.datadoghq.com; sign-in there | US1 only. The other sites (`us3.`, `us5.`, `datadoghq.eu`, `ap1.`, `ap2.`, `uk1.`) come later. Admins may have to allowlist the redirect address. |
| Grafana | `uvx mcp-grafana==2.7.0 --usage-stats=disabled` ([repo](https://github.com/grafana/mcp-grafana)) | Apache-2.0 | 2.7.0 | asks for `GRAFANA_URL` and `GRAFANA_SERVICE_ACCOUNT_TOKEN` | runs mcp-grafana from PyPI; any site (the person's Grafana); asks for both values | The PyPI wheels are builds of the Go binary. Its anonymous usage statistics to Grafana Labs are on by default; the app turns them off. |
| Netlify | remote `https://mcp.netlify.com/mcp` ([docs](https://docs.netlify.com/build/build-with-ai/netlify-mcp-server/)) | Netlify runs it | remote | OAuth | connects to mcp.netlify.com; sign-in there | The local `@netlify/mcp` says ISC on npm, but its repository has no licence file, so the remote server is used. |
| Cloudflare | remote `https://mcp.cloudflare.com/mcp` ([repo](https://github.com/cloudflare/mcp)) | Apache-2.0; Cloudflare runs it | remote | OAuth | connects to mcp.cloudflare.com; sign-in there | The per-product servers are deprecated in favour of this one. |
| AWS | `uvx mcp-proxy-for-aws==2.0.1 https://aws-mcp.us-east-1.api.aws/mcp` ([docs](https://docs.aws.amazon.com/agent-toolkit/latest/userguide/getting-started-aws-mcp-server.html), [repo](https://github.com/aws/mcp-proxy-for-aws)) | Apache-2.0 | 2.0.1 | the person's `~/.aws` (SigV4 on this machine) | runs mcp-proxy-for-aws from PyPI; network aws-mcp.us-east-1.api.aws and *.amazonaws.com; uses ~/.aws | AWS's own proxy to its managed AWS MCP Server. Keys never leave the machine. It does not start without credentials. |
| Google Cloud | `npx -y @google-cloud/gcloud-mcp@0.5.3` ([repo](https://github.com/googleapis/gcloud-mcp)) | Apache-2.0 | 0.5.3 | the person's gcloud sign-in, `~/.config/gcloud` | runs it from npm; network *.googleapis.com; uses ~/.config/gcloud | Needs the gcloud CLI installed. Google's repository calls it a preview. |
| Azure | `npx -y @azure/mcp@3.0.3 server start` ([repo](https://github.com/microsoft/mcp/tree/main/servers/Azure.Mcp.Server)) | MIT | 3.0.3 (npm `latest` is a 4.0 beta) | the person's `az login`, `~/.azure` | runs it from npm; network *.azure.com, *.azure.net, *.windows.net, login.microsoftonline.com; uses ~/.azure | It sends telemetry to Microsoft unless `AZURE_MCP_COLLECT_TELEMETRY=false`. Its app view says so. |
| Postgres | `npx -y @toolbox-sdk/server@1.21.0 --prebuilt postgres --stdio` ([docs](https://mcp-toolbox.dev/integrations/postgres/prebuilt-configs/postgresql/), [repo](https://github.com/googleapis/mcp-toolbox)) | Apache-2.0 | 1.21.0 | asks for `POSTGRES_HOST`, `POSTGRES_PORT`, `POSTGRES_DATABASE`, `POSTGRES_USER`, `POSTGRES_PASSWORD` | runs it from npm; any site (the person's database); asks for the five values | Postgres has no vendor. Google's MCP Toolbox is the best-kept permissive server. `@modelcontextprotocol/server-postgres` is archived, and `postgres-mcp` does not install today. No linux-arm64 build. |
| Supabase | remote `https://mcp.supabase.com/mcp` ([docs](https://supabase.com/docs/guides/getting-started/mcp)) | server code Apache-2.0; Supabase runs it | remote | OAuth | connects to mcp.supabase.com; sign-in there | |
| Stripe | remote `https://mcp.stripe.com` ([docs](https://docs.stripe.com/mcp)) | Stripe runs it | remote | OAuth | connects to mcp.stripe.com; sign-in there | The person picks a sandbox (test mode) on Stripe's consent page. `@stripe/mcp` is deprecated. From 2027-01-11 Stripe refuses full-access secret keys, so OAuth is the lasting way. |
| Kubernetes | `npx -y kubernetes-mcp-server@0.2.0` ([repo](https://github.com/containers/kubernetes-mcp-server)) | Apache-2.0 | 0.2.0 | the person's kubeconfig, `~/.kube/config` | runs it from npm; any site (the clusters it names); uses ~/.kube/config | From the containers project (Red Hat), not the Kubernetes project, which has none. |
| Playwright | `npx -y @playwright/mcp@0.0.86` (already in the store) | Apache-2.0 | 0.0.86 (0.0.88 is out) | none | see `docs/store.md` | |

## Page, connecting and first screen (board N)

Each app's `store.json` has its page (`docs/store.md`). How it connects comes from its server; its first screen once
connected is either its own entry or rows from `core/store/first.ml`, read through its server:

| App | Connect | First screen |
|---|---|---|
| GitHub | token: two steps, github.com's fine-grained token page with name, description, 90 days and contents read, pull requests write, issues write, actions read, checks read filled in (`/settings/personal-access-tokens/new?…`); the repositories are picked there by hand | its own entry, `GitHubKit`'s pull requests |
| GitLab | Sign in with GitLab | open merge requests of the first project |
| Jira and Confluence | Sign in with Atlassian | my open Jira issues |
| Linear | Sign in with Linear | my issues, not done |
| Notion | Sign in with Notion | recent pages |
| Sentry | Sign in with Sentry | unresolved issues |
| Datadog | Sign in with Datadog | monitors in alert |
| Grafana | two fields: the Grafana address and a service account token | firing alert rules |
| Netlify | Sign in with Netlify | none yet: its entry (no demo server to map against) |
| Cloudflare | Sign in with Cloudflare | none yet: its entry |
| AWS | its own sign-in (`~/.aws`) | none yet: its entry |
| Google Cloud | its own sign-in (gcloud) | none yet: its entry |
| Azure | its own sign-in (`az login`) | none yet: its entry |
| Postgres | five fields: host, port, database, user, password | tables, with rows and size |
| Supabase | Sign in with Supabase | none yet: its entry |
| Stripe | Sign in with Stripe | failed payments |
| Kubernetes | its own sign-in (kubeconfig) | pods, those not running first |
| Playwright, Library docs, Web reader, World clock | nothing to connect | their own entry |

The sample screens on the pages are rows written in `store.json`, not screenshots of real accounts.

## Left out, and what each would take

| Asked for | Why not now | What it would take |
|---|---|---|
| Figma | Its remote server admits only clients in Figma's MCP catalog; new ones join a waitlist. The desktop app's server (`http://127.0.0.1:3845/mcp`) needs a paid Dev or Full seat. | Join Figma's waitlist. Or allow a loopback `http://127.0.0.1` address in `server.url` for the desktop server. |
| Vercel | `https://mcp.vercel.com` admits clients with a client-ID metadata document (CIMD) or clients Vercel has reviewed. TeaIDE's client registers on the fly only. | CIMD in `Integration.Oauth`: an https client-metadata URL on TeaIDE's domain. Or Vercel's review. |
| PagerDuty | Its remote server has no dynamic registration; it needs CIMD or a pre-registered client. The local `pagerduty-mcp` is archived. | CIMD as for Vercel, or a PagerDuty OAuth app of TeaIDE's own. |
| Docker | No npm or PyPI server. Docker's MCP Gateway is a `docker` CLI plugin and is now archived; the catalog is invite-only. The popular `mcp-server-docker` is GPL-3.0. | Running a local binary or CLI plugin from an app (`server.command`), or a server of ours over the Docker API. |
| An HTTP client | No vendor. The reference Fetch server (Web reader) only does GET. TeaIDE's built-in `http` integration reaches only the local app. | A small server of ours for any method, headers and body, with hosts on the card. |
| Google Drive (`drive.file`), Google Calendar | Google's MCP servers (`drivemcp.googleapis.com`, `calendarmcp.googleapis.com`) have no dynamic registration. | A Google Cloud OAuth client of TeaIDE's own. `drive.file` needs brand verification. Calendar scopes need data-access verification. App support for a configured client ID (`Oauth.Configured`). |
| Outlook Calendar | Microsoft's only official servers (Agent 365, Work IQ) are for work and school tenants. They need a pre-registered Entra app, tenant admin approval and publisher verification. | Publisher verification and an Entra app. |
