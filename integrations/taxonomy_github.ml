let github =
  let open World.Github in
  let lines = String.concat "\n" in
  let comment id author at body = { id; author; at; body } in
  let step ?(output = []) name progress seconds = { name; progress; seconds; output } in
  let done_ = Completed Success in
  let setup = [ step "Set up job" done_ 2; step "Run actions/checkout@v4" done_ 3; step "Run pnpm/action-setup@v4" done_ 2; step "Run actions/setup-node@v4" done_ 6 ] in
  let install progress = step "Run pnpm install --frozen-lockfile" progress (match progress with Completed _ -> 21 | _ -> 0) in
  let finish progress = [ step "Post Run actions/checkout@v4" progress 1; step "Complete job" progress 0 ] in
  let ci id run name last = { id; run; name; steps = setup @ [ install done_; last ] @ finish done_ } in
  let waiting id run name command = { id; run; name; steps = List.map (fun s -> { s with progress = Queued; seconds = 0 }) (setup @ [ install Queued; step command Queued 0 ] @ finish Queued) } in
  let skipped_after progress = finish progress in
  let mode_toggle_error =
    [
      "> taxonomy@1.4.0-rc.1 typecheck /home/runner/work/taxonomy/taxonomy";
      "> tsc --noEmit";
      "";
      "components/mode-toggle.tsx(21,43): error TS2322: Type '\"icon\"' is not assignable to type '\"default\" | \"sm\" | \"lg\" | null | undefined'.";
      "";
      "Found 1 error in components/mode-toggle.tsx:21";
      "";
      " ELIFECYCLE  Command failed with exit code 2.";
      "##[error]Process completed with exit code 2.";
    ]
  in
  let vercel_error =
    [
      "prisma migrate deploy";
      "Applying migration `20261118083500_posts_author_id_snake_case`";
      "All migrations have been successfully applied.";
      "Vercel CLI 33.0.1";
      "> contentlayer build && next build";
      "❌ Invalid environment variables: { STRIPE_PRO_PRICE_ID: [ 'Required' ] }";
      "Error: Command \"vercel build --prod\" exited with 1";
      "##[error]The migration is applied but production still serves dpl_5Ft8iP (1.3.2)";
    ]
  in
  let playwright_error =
    [
      "Running 18 tests using 4 workers";
      "  ✓  1 [chromium] › login.spec.ts:5:1 › sign in as the demo user (2.1s)";
      "  ✓  2 [chromium] › dashboard.spec.ts:8:1 › lists posts (1.8s)";
      "  ✘  3 [chromium] › editor.spec.ts:14:1 › keeps the first block after a reload (5.0s)";
      "";
      "    Error: element with ID «editor» is missing. Pass correct holder's ID.";
      "      at initializeEditor (components/editor.tsx:48:24)";
      "";
      "  1 failed";
      "  17 passed (2.4m)";
      "##[error]Process completed with exit code 1.";
    ]
  in
  let editor_patch =
    lines
      [
        "@@ -30,6 +30,9 @@ export function Editor({ post }: EditorProps) {";
        "   const ref = React.useRef<EditorJS>()";
        "   const router = useRouter()";
        "   const [isSaving, setIsSaving] = React.useState<boolean>(false)";
        "+  const [savedAt, setSavedAt] = React.useState<Date | null>(null)";
        "+  const lastSaved = React.useRef<string>(JSON.stringify(post.content))";
        "+  const AUTOSAVE_INTERVAL = 10_000";
        "   const [isMounted, setIsMounted] = React.useState<boolean>(false)";
        " ";
        "   const initializeEditor = React.useCallback(async () => {";
        "@@ -82,7 +85,35 @@ export function Editor({ post }: EditorProps) {";
        "       }";
        "     }";
        "   }, [isMounted, initializeEditor])";
        " ";
        "+  React.useEffect(() => {";
        "+    if (!isMounted) {";
        "+      return";
        "+    }";
        "+";
        "+    const timer = window.setInterval(async () => {";
        "+      const blocks = await ref.current?.save()";
        "+      const content = JSON.stringify(blocks)";
        "+";
        "+      if (!blocks || content === lastSaved.current) {";
        "+        return";
        "+      }";
        "+";
        "+      const response = await fetch(`/api/posts/${post.id}`, {";
        "+        method: \"PATCH\",";
        "+        headers: { \"Content-Type\": \"application/json\" },";
        "+        body: JSON.stringify({ content: blocks }),";
        "+      })";
        "+";
        "+      if (response.ok) {";
        "+        lastSaved.current = content";
        "+        setSavedAt(new Date())";
        "+      }";
        "+    }, AUTOSAVE_INTERVAL)";
        "+";
        "+    return () => window.clearInterval(timer)";
        "+  }, [isMounted, post.id])";
        "+";
        "   async function onSubmit(data: FormData) {";
        "     setIsSaving(true)";
        " ";
      ]
  in
  let patch_route_patch =
    lines
      [
        "@@ -64,10 +64,10 @@ export async function PATCH(";
        "       where: {";
        "         id: params.postId,";
        "       },";
        "       data: {";
        "-        title: body.title,";
        "-        content: body.content,";
        "+        ...(body.title !== undefined && { title: body.title }),";
        "+        ...(body.content !== undefined && { content: body.content }),";
        "       },";
        "     })";
        " ";
        "     return new Response(null, { status: 200 })";
      ]
  in
  let posts_patch =
    lines
      [
        "@@ -1,5 +1,6 @@";
        " import { getServerSession } from \"next-auth/next\"";
        "+import { Prisma } from \"@prisma/client\"";
        " import * as z from \"zod\"";
        " ";
        " import { authOptions } from \"@/lib/auth\"";
        " import { db } from \"@/lib/db\"";
        "@@ -20,20 +21,30 @@ export async function GET() {";
        "     }";
        " ";
        "     const { user } = session";
        "     const posts = await db.post.findMany({";
        "       select: {";
        "         id: true,";
        "         title: true,";
        "         published: true,";
        "         createdAt: true,";
        "       },";
        "       where: {";
        "         authorId: user.id,";
        "       },";
        "     })";
        " ";
        "     return new Response(JSON.stringify(posts))";
        "   } catch (error) {";
        "+    if (";
        "+      error instanceof Prisma.PrismaClientKnownRequestError &&";
        "+      error.code === \"P2022\"";
        "+    ) {";
        "+      console.error(\"posts.list: schema out of date\", error.meta)";
        "+      return new Response(\"Service Unavailable\", {";
        "+        status: 503,";
        "+        headers: { \"Retry-After\": \"30\" },";
        "+      })";
        "+    }";
        "     return new Response(null, { status: 500 })";
        "   }";
        " }";
      ]
  in
  let access_patch =
    lines
      [
        "@@ -82,12 +82,14 @@ export async function PATCH(";
        " ";
        " async function verifyCurrentUserHasAccessToPost(postId: string) {";
        "   const session = await getServerSession(authOptions)";
        "-  const count = await db.post.count({";
        "-    where: {";
        "-      id: postId,";
        "-      authorId: session?.user.id,";
        "-    },";
        "-  })";
        "-";
        "-  return count > 0";
        "+  const post = await db.post.findUnique({";
        "+    where: { id: postId },";
        "+    select: { authorId: true },";
        "+  })";
        "+";
        "+  if (!post) {";
        "+    return false";
        "+  }";
        "+";
        "+  return post.authorId === session?.user.id";
        " }";
      ]
  in
  let toggle_patch =
    lines
      [
        "@@ -18,7 +18,7 @@ export function ModeToggle() {";
        "   return (";
        "     <DropdownMenu>";
        "       <DropdownMenuTrigger asChild>";
        "-        <Button variant=\"ghost\" size=\"sm\" className=\"h-8 w-8 px-0\">";
        "+        <Button variant=\"ghost\" size=\"icon\" className=\"h-8 w-8 px-0\">";
        "           <Icons.sun className=\"rotate-0 scale-100 transition-all dark:-rotate-90 dark:scale-0\" />";
        "           <Icons.moon className=\"absolute rotate-90 scale-0 transition-all dark:rotate-0 dark:scale-100\" />";
        "           <span className=\"sr-only\">Toggle theme</span>";
      ]
  in
  let layout_patch =
    lines
      [
        "@@ -25,13 +25,16 @@ export default async function DashboardLayout({";
        "       <header className=\"sticky top-0 z-40 border-b bg-background\">";
        "         <div className=\"container flex h-16 items-center justify-between py-4\">";
        "           <MainNav items={dashboardConfig.mainNav} />";
        "-          <UserAccountNav";
        "-            user={{";
        "-              name: user.name,";
        "-              image: user.image,";
        "-              email: user.email,";
        "-            }}";
        "-          />";
        "+          <div className=\"flex items-center gap-2\">";
        "+            <ModeToggle />";
        "+            <UserAccountNav";
        "+              user={{";
        "+                name: user.name,";
        "+                image: user.image,";
        "+                email: user.email,";
        "+              }}";
        "+            />";
        "+          </div>";
        "         </div>";
        "       </header>";
        "       <div className=\"container grid flex-1 gap-12 md:grid-cols-[200px_1fr]\">";
      ]
  in
  let billing_patch =
    lines
      [
        "@@ -31,6 +31,6 @@ export function BillingForm({";
        " ";
        "   async function onSubmit(event) {";
        "     event.preventDefault()";
        "-    setIsLoading(!isLoading)";
        "+    setIsLoading(true)";
        " ";
        "     // Get a Stripe session URL.";
        "@@ -37,6 +37,7 @@ export function BillingForm({";
        "     const response = await fetch(\"/api/users/stripe\")";
        " ";
        "     if (!response?.ok) {";
        "+      setIsLoading(false)";
        "       return toast({";
        "         title: \"Something went wrong.\",";
        "         description: \"Please refresh the page and try again.\",";
      ]
  in
  let docs_patch =
    lines
      [
        "@@ -0,0 +1,12 @@";
        "+---";
        "+title: Writing posts";
        "+description: Write and format posts with the Editor.js blocks.";
        "+---";
        "+";
        "+The editor at `/editor/[postId]` saves drafts every 10 seconds.";
        "+";
        "+## Blocks";
        "+";
        "+- **Header**, **List**, **Code**, **Table** and **Embed** come from `components/editor.tsx`.";
        "+- Inline code uses the `inlineCode` tool.";
        "+- Posts are built by `contentlayer.config.js` into `.contentlayer`.";
      ]
  in
  let mount_patch =
    lines
      [
        "@@ -44,7 +44,8 @@ export function Editor({ post }: EditorProps) {";
        " ";
        "     const body = postPatchSchema.parse(post)";
        " ";
        "-    if (!ref.current) {";
        "+    if (!ref.current && !mounting.current) {";
        "+      mounting.current = true";
        "       const editor = new EditorJS({";
        "         holder: \"editor\",";
        "         onReady() {";
        "@@ -76,6 +77,7 @@ export function Editor({ post }: EditorProps) {";
        "       initializeEditor()";
        " ";
        "       return () => {";
        "+        mounting.current = false";
        "         ref.current?.destroy()";
        "         ref.current = undefined";
        "       }";
      ]
  in
  let og_patch =
    lines
      [
        "@@ -25,8 +25,10 @@ export async function GET(req: Request) {";
        "         : values.heading";
        " ";
        "     const { mode } = values";
        "-    const paint = mode === \"dark\" ? \"#fff\" : \"#000\"";
        "+    const paint = mode === \"dark\" ? \"#fafafa\" : \"#000\"";
        "+    const background = mode === \"dark\" ? \"#09090b\" : \"#fff\"";
        " ";
        "     const fontSize = heading.length > 100 ? \"70px\" : \"100px\"";
        "+    const border = mode === \"dark\" ? \"#27272a\" : \"#e4e4e7\"";
      ]
  in
  let og_test_patch =
    lines
      [
        "@@ -0,0 +1,9 @@";
        "+import { ogImageSchema } from \"@/lib/validations/og\"";
        "+";
        "+describe(\"ogImageSchema\", () => {";
        "+  it(\"accepts mode=dark\", () => {";
        "+    expect(ogImageSchema.parse({ heading: \"Hello\", type: \"Blog Post\", mode: \"dark\" }).mode).toBe(";
        "+      \"dark\"";
        "+    )";
        "+  })";
        "+})";
      ]
  in
  let empty_patch =
    lines
      [
        "@@ -50,9 +50,11 @@ export default async function DashboardPage() {";
        "         ) : (";
        "           <EmptyPlaceholder>";
        "             <EmptyPlaceholder.Icon name=\"post\" />";
        "-            <EmptyPlaceholder.Title>No posts created</EmptyPlaceholder.Title>";
        "+            <EmptyPlaceholder.Title>Write your first post</EmptyPlaceholder.Title>";
        "             <EmptyPlaceholder.Description>";
        "-              You don&apos;t have any posts yet. Start creating content.";
        "+              Posts you write show up here. Drafts save every 10 seconds.";
        "             </EmptyPlaceholder.Description>";
        "-            <PostCreateButton variant=\"outline\" />";
        "+            <PostCreateButton />";
        "+            <p className=\"text-sm text-muted-foreground\">Or import Markdown from a file.</p>";
        "           </EmptyPlaceholder>";
      ]
  in
  let mounted_patch =
    lines
      [
        "@@ -13,8 +13,14 @@ import { Icons } from \"@/components/icons\"";
        " ";
        " export function ModeToggle() {";
        "-  const { setTheme } = useTheme()";
        "+  const { setTheme, resolvedTheme } = useTheme()";
        "+  const [mounted, setMounted] = React.useState(false)";
        "+";
        "+  React.useEffect(() => setMounted(true), [])";
        "+";
        "+  if (!mounted) return <span className=\"h-8 w-8\" aria-hidden />";
        " ";
        "   return (";
        "     <DropdownMenu>";
      ]
  in
  let template_patch =
    lines
      [
        "@@ -38,9 +38,11 @@ export const authOptions: NextAuthOptions = {";
        "         })";
        " ";
        "         const templateId = user?.emailVerified";
        "           ? env.POSTMARK_SIGN_IN_TEMPLATE";
        "           : env.POSTMARK_ACTIVATION_TEMPLATE";
        "-        if (!templateId) {";
        "-          throw new Error(\"Missing template id\")";
        "+        const fallback = env.POSTMARK_SIGN_IN_TEMPLATE";
        "+        if (!templateId && !fallback) {";
        "+          throw new Error(\"Missing template id: set POSTMARK_SIGN_IN_TEMPLATE\")";
        "         }";
        "+";
      ]
  in
  let env_patch =
    lines
      [
        "@@ -14,7 +14,7 @@ export const env = createEnv({";
        "     POSTMARK_API_TOKEN: z.string().min(1),";
        "     POSTMARK_SIGN_IN_TEMPLATE: z.string().min(1),";
        "-    POSTMARK_ACTIVATION_TEMPLATE: z.string().min(1),";
        "+    POSTMARK_ACTIVATION_TEMPLATE: z.string().min(1).optional(),";
        "     STRIPE_API_KEY: z.string().min(1),";
        "     STRIPE_WEBHOOK_SECRET: z.string().min(1),";
        "     STRIPE_PRO_MONTHLY_PLAN_ID: z.string().min(1),";
      ]
  in
  let commit seed message author date files = { sha = sha seed; message; author; date; files } in
  {
    repository = "taxonomy-team/taxonomy";
    me = "anya";
    description = "An open source application built using the new router, server components and everything new in Next.js 13.";
    homepage = "https://taxonomy.dev";
    topics = [ "nextjs"; "react"; "prisma"; "tailwindcss"; "radix-ui"; "nextauth"; "stripe"; "contentlayer" ];
    stars = 412;
    forks = 38;
    watchers = 21;
    default_branch = "main";
    branches =
      [
        ("main", sha "merge-87", `Protected);
        ("release/1.4", sha "release-1.4.0-rc.1", `Protected);
        ("feat/editor-autosave", sha "pr91-3", `Open);
        ("feat/dark-mode-toggle", sha "pr90-2", `Open);
        ("fix/posts-author-id", sha "pr92-2", `Open);
        ("fix/billing-double-upgrade", sha "pr93-1", `Open);
        ("docs/contentlayer-guide", sha "pr89-1", `Open);
      ];
    tags = [ ("v1.4.0-rc.1", sha "release-1.4.0-rc.1"); ("v1.3.2", sha "release-1.3.2"); ("v1.3.1", sha "release-1.3.1"); ("v1.3.0", sha "release-1.3.0") ];
    commits =
      [
        commit "merge-87" "Merge pull request #87 from taxonomy-team/feat/stripe-api-2023-10-16\n\nStripe API 2023-10-16 and STRIPE_PRO_PRICE_ID" "igor" "2026-11-18T08:31:00Z"
          [ "lib/stripe.ts"; "env.mjs"; "config/subscriptions.ts" ];
        commit "merge-85" "Merge pull request #85 from taxonomy-team/fix/posts-author-id-column\n\nPrisma: map Post.authorId to author_id" "igor" "2026-11-17T16:10:00Z"
          [ "prisma/schema.prisma"; "prisma/migrations/20261118083500_posts_author_id_snake_case/migration.sql" ];
        commit "merge-84" "Merge pull request #84 from taxonomy-team/fix/login-redirect-from\n\nMiddleware: keep ?from= on the login redirect" "misha" "2026-11-17T11:02:00Z"
          [ "middleware.ts" ];
        commit "release-1.4.0-rc.1" "Release 1.4.0-rc.1" "anya" "2026-11-17T09:00:00Z" [ "package.json" ];
        commit "pr83" "Billing page: renewal date and cancel state (#83)" "misha" "2026-11-14T15:20:00Z" [ "app/(dashboard)/dashboard/billing/page.tsx"; "lib/subscription.ts" ];
        commit "pr81" "Docs: Contentlayer config for editor guides (#81)" "anya" "2026-11-12T10:45:00Z" [ "contentlayer.config.js"; "content/docs/index.mdx" ];
        commit "release-1.3.2" "Release 1.3.2" "anya" "2026-11-04T12:00:00Z" [ "package.json" ];
        commit "pr78" "OG: accept mode=dark (#78)" "lena" "2026-11-03T17:30:00Z" [ "app/api/og/route.tsx" ];
        commit "pr76" "Editor: guard against a missing #editor holder (#76)" "misha" "2026-10-29T13:05:00Z" [ "components/editor.tsx" ];
        commit "release-1.3.1" "Release 1.3.1" "anya" "2026-10-21T12:00:00Z" [ "package.json" ];
        commit "pr72" "Posts: verify access before PATCH and DELETE (#72)" "igor" "2026-10-20T09:40:00Z" [ "app/api/posts/[postId]/route.ts" ];
        commit "release-1.3.0" "Release 1.3.0" "anya" "2026-10-02T12:00:00Z" [ "package.json" ];
      ];
    labels =
      [
        ("bug", "d73a4a", "Something isn't working");
        ("enhancement", "a2eeef", "New feature or request");
        ("documentation", "0075ca", "Improvements or additions to documentation");
        ("good first issue", "7057ff", "Good for newcomers");
        ("priority: critical", "b60205", "Breaks production");
        ("api", "1d76db", "Route handlers under app/api");
        ("editor", "5319e7", "Editor.js and the post editor");
        ("billing", "fbca04", "Stripe, plans and the billing page");
        ("auth", "0e8a16", "NextAuth, magic links and GitHub sign-in");
        ("ui", "c5def5", "Components, themes and layout");
        ("dependencies", "0366d6", "Pull requests that update a dependency file");
      ];
    collaborators = [ ("anya", "admin"); ("igor", "maintain"); ("misha", "write"); ("lena", "write"); ("oleg", "triage") ];
    issues =
      [
        {
          number = 94;
          title = "GET /api/posts returns 500: column posts.authorId does not exist";
          author = "sentry-io[bot]";
          state = Open;
          labels = [ "bug"; "api"; "priority: critical" ];
          assignees = [ "igor" ];
          milestone = Some "1.4";
          created = "2026-11-18T08:55:00Z";
          body =
            lines
              [
                "**Sentry issue [TAXONOMY-4F](https://taxonomy.sentry.io/issues/TAXONOMY-4F/)**: 1240 events, 386 users since the 08:40 deploy.";
                "";
                "```";
                "PrismaClientKnownRequestError: The column `posts.authorId` does not exist in the current database.";
                "  at GET (app/api/posts/route.ts:23:33)";
                "```";
                "";
                "Migration `20261118083500_posts_author_id_snake_case` renamed the column to `author_id`, but the production build failed, so the 1.3.2 Prisma client still queries `authorId`.";
              ];
          comments =
            [
              comment 940001 "igor" "2026-11-18T09:03:00Z"
                "Acked. The Vercel build `dpl_9Kx2mT` failed on `STRIPE_PRO_PRICE_ID`, so the old client is live. Adding the variable and redeploying; #92 makes `GET /api/posts` answer 503 instead of 500 while the schema is out of date.";
              comment 940002 "misha" "2026-11-18T09:12:00Z" "`app/api/posts/[postId]/route.ts:85` fails the same way (TAXONOMY-4G). Can #92 cover `verifyCurrentUserHasAccessToPost` too?";
              comment 940003 "igor" "2026-11-18T09:20:00Z" "Yes, pushed: it reads the post with `findUnique` and compares `authorId` itself.";
            ];
          closing = [ 92 ];
        };
        {
          number = 95;
          title = "Editor.js mounts twice and loses the first block";
          author = "oleg";
          state = Open;
          labels = [ "bug"; "editor" ];
          assignees = [ "misha" ];
          milestone = Some "1.4";
          created = "2026-11-16T14:10:00Z";
          body =
            lines
              [
                "Under React strict mode `initializeEditor` in `components/editor.tsx` runs twice; the second `new EditorJS` finds no `#editor` holder.";
                "";
                "Steps:";
                "1. Open `/editor/[postId]` in dev";
                "2. Type a heading and reload";
                "3. The first block is gone";
                "";
                "Sentry TAXONOMY-3K, 214 events.";
              ];
          comments = [ comment 950001 "misha" "2026-11-16T15:00:00Z" "The nightly E2E reproduces it in `editor.spec.ts:14`. I'll guard on `ref.current` before creating the editor." ];
          closing = [];
        };
        {
          number = 96;
          title = "Two PRO subscriptions when Upgrade is clicked twice";
          author = "oleg";
          state = Open;
          labels = [ "bug"; "billing"; "priority: critical" ];
          assignees = [ "misha" ];
          milestone = Some "1.4";
          created = "2026-11-18T10:05:00Z";
          body =
            "`setIsLoading(!isLoading)` in `components/billing-form.tsx:34` re-enables the button on the second click, so `/api/users/stripe` opens two checkout sessions.";
          comments = [ comment 960001 "misha" "2026-11-18T10:20:00Z" "Draft fix in #93." ];
          closing = [ 93 ];
        };
        {
          number = 97;
          title = "Magic link sign-in fails in preview deployments: Missing template id";
          author = "igor";
          state = Open;
          labels = [ "bug"; "auth" ];
          assignees = [ "igor" ];
          milestone = Some "1.4";
          created = "2026-11-15T11:30:00Z";
          body = "`sendVerificationRequest` in `lib/auth.ts:45` throws when `POSTMARK_SIGN_IN_TEMPLATE` is not set, which is the case in preview deployments. Sentry TAXONOMY-3P.";
          comments = [];
          closing = [];
        };
        {
          number = 88;
          title = "Dark mode toggle in the dashboard header";
          author = "lena";
          state = Open;
          labels = [ "enhancement"; "ui" ];
          assignees = [ "lena" ];
          milestone = Some "1.4";
          created = "2026-11-10T10:00:00Z";
          body = "Move `ModeToggle` from `components/site-footer.tsx` to the dashboard header next to `UserAccountNav`. Screens in Figma \"Taxonomy — Dashboard 1.4\".";
          comments = [];
          closing = [ 90 ];
        };
        {
          number = 86;
          title = "Autosave drafts in the editor";
          author = "anya";
          state = Open;
          labels = [ "enhancement"; "editor" ];
          assignees = [ "misha" ];
          milestone = Some "1.4";
          created = "2026-11-09T09:15:00Z";
          body = "People lose drafts when they close the tab. Save every 10 seconds instead of waiting for **Save**, behind the `editor-autosave` flag.";
          comments = [ comment 860001 "misha" "2026-11-17T18:00:00Z" "Up in #91." ];
          closing = [ 91 ];
        };
        {
          number = 98;
          title = "Dark variant for blog post OG images";
          author = "lena";
          state = Open;
          labels = [ "enhancement"; "ui" ];
          assignees = [ "lena" ];
          milestone = Some "1.5";
          created = "2026-11-17T13:00:00Z";
          body = "`app/api/og/route.tsx` already accepts `mode=dark`; blog posts need to pass it.";
          comments = [];
          closing = [];
        };
        {
          number = 80;
          title = "Hydration warning: className did not match in ModeToggle";
          author = "sentry-io[bot]";
          state = Open;
          labels = [ "bug"; "ui" ];
          assignees = [];
          milestone = Some "1.5";
          created = "2026-11-05T08:00:00Z";
          body = "Sentry TAXONOMY-2X: `Prop className did not match. Server: \"light\" Client: \"dark\"` at `components/mode-toggle.tsx:16`, 3120 events.";
          comments = [];
          closing = [];
        };
        {
          number = 79;
          title = "Empty dashboard: a Create post call to action";
          author = "lena";
          state = Open;
          labels = [ "enhancement"; "good first issue" ];
          assignees = [];
          milestone = Some "1.5";
          created = "2026-11-04T16:00:00Z";
          body = "`components/empty-placeholder.tsx` on `/dashboard` with a `PostCreateButton`, from the Miro board \"Onboarding and editor UX\".";
          comments = [];
          closing = [];
        };
        {
          number = 82;
          title = "Keep ?from= on the login redirect";
          author = "oleg";
          state = Closed { by = "misha"; at = "2026-11-17T11:02:00Z"; reason = Completed };
          labels = [ "bug"; "auth" ];
          assignees = [ "misha" ];
          milestone = Some "1.4";
          created = "2026-11-06T09:00:00Z";
          body = "Signed-out visits to `/dashboard` land on `/login` and lose where they were going.";
          comments = [];
          closing = [ 84 ];
        };
        {
          number = 75;
          title = "Support MySQL on PlanetScale again";
          author = "oleg";
          state = Closed { by = "anya"; at = "2026-10-15T10:00:00Z"; reason = Not_planned };
          labels = [ "enhancement" ];
          assignees = [];
          milestone = None;
          created = "2026-10-10T10:00:00Z";
          body = "The team moved to Postgres; PlanetScale's free plan is gone.";
          comments = [ comment 750001 "anya" "2026-10-15T10:00:00Z" "Closing: we stay on Postgres for 1.x." ];
          closing = [];
        };
      ];
    pulls =
      [
        {
          number = 91;
          title = "Editor: autosave drafts every 10 seconds";
          author = "misha";
          state = Ready;
          head = "feat/editor-autosave";
          base = "main";
          labels = [ "enhancement"; "editor" ];
          assignees = [ "misha" ];
          requested = [ "anya" ];
          milestone = Some "1.4";
          created = "2026-11-17T17:55:00Z";
          body =
            lines
              [
                "Closes #86 (TAX-128).";
                "";
                "## What changes";
                "- `components/editor.tsx` saves `ref.current.save()` to `PATCH /api/posts/[postId]` every 10 seconds, only when the blocks changed.";
                "- `PATCH /api/posts/[postId]` updates only the fields it gets, so an autosave never clears the title.";
                "";
                "## How to test";
                "1. Turn on the `editor-autosave` flag";
                "2. Edit a post and wait 10 seconds";
                "3. Reload: the edit is there";
              ];
          commits =
            [
              commit "pr91-1" "Editor: save the blocks on a timer" "misha" "2026-11-17T17:20:00Z" [ "components/editor.tsx" ];
              commit "pr91-2" "Posts: PATCH only the fields it gets" "misha" "2026-11-17T17:40:00Z" [ "app/api/posts/[postId]/route.ts" ];
              commit "pr91-3" "Editor: skip the autosave when nothing changed" "misha" "2026-11-18T09:30:00Z" [ "components/editor.tsx" ];
            ];
          files =
            [
              { path = "components/editor.tsx"; change = Modified; patch = editor_patch };
              { path = "app/api/posts/[postId]/route.ts"; change = Modified; patch = patch_route_patch };
            ];
          reviews =
            [
              { reviewer = "lena"; verdict = Approved; at = "2026-11-18T09:38:00Z"; body = "Works on the preview: I closed the tab mid-sentence and it was all there." };
              { reviewer = "igor"; verdict = Commented; at = "2026-11-18T09:45:00Z"; body = "One question about failures, otherwise good." };
            ];
          threads =
            [
              {
                path = "components/editor.tsx";
                line = 35;
                side = Right;
                resolution = Resolved;
                replies =
                  [
                    comment 910101 "lena" "2026-11-18T09:35:00Z" "Could this come from `siteConfig`? 10 s is fine for drafts, but we may want it longer on the free plan.";
                    comment 910102 "misha" "2026-11-18T09:37:00Z" "Kept it a constant for 1.4: TAX-128 says every 10 seconds. I'll open a follow-up for 1.5.";
                  ];
              };
              {
                path = "components/editor.tsx";
                line = 108;
                side = Right;
                resolution = Unresolved;
                replies =
                  [
                    comment 910201 "igor" "2026-11-18T09:44:00Z"
                      (lines
                         [
                           "A failed autosave is silent. If the PATCH starts failing (like `/api/posts` today) the person keeps typing and loses work. Show the toast once?";
                           "";
                           "```suggestion";
                           "      if (!response.ok) {";
                           "        return toast({ title: \"Autosave failed.\", description: \"We will keep trying.\", variant: \"destructive\" })";
                           "      }";
                           "```";
                         ]);
                  ];
              };
              {
                path = "app/api/posts/[postId]/route.ts";
                line = 68;
                side = Right;
                resolution = Resolved;
                replies = [ comment 910301 "lena" "2026-11-18T09:36:00Z" "Nice, this is what stops the autosave from wiping the title." ];
              };
            ];
          comments =
            [
              comment 910001 "vercel[bot]" "2026-11-17T18:02:00Z" "**Preview**: https://taxonomy-git-feat-editor-autosave-taxonomy-team.vercel.app";
              comment 910002 "misha" "2026-11-18T09:41:00Z" "@anya could you take the second review? Lena approved; Igor's question is open in the files.";
            ];
        };
        {
          number = 92;
          title = "Posts API: read author_id with a fallback";
          author = "igor";
          state = Ready;
          head = "fix/posts-author-id";
          base = "main";
          labels = [ "bug"; "api"; "priority: critical" ];
          assignees = [ "igor" ];
          requested = [ "misha" ];
          milestone = Some "1.4";
          created = "2026-11-18T09:18:00Z";
          body =
            lines
              [
                "Fixes #94 (TAX-131, Sentry TAXONOMY-4F and TAXONOMY-4G).";
                "";
                "While production runs the 1.3.2 Prisma client against the migrated schema, `GET /api/posts` answers **503 with Retry-After** instead of a bare 500, and `verifyCurrentUserHasAccessToPost` stops filtering on the renamed column.";
              ];
          commits =
            [
              commit "pr92-1" "Posts: 503 with Retry-After when the schema is out of date" "igor" "2026-11-18T09:16:00Z" [ "app/api/posts/route.ts" ];
              commit "pr92-2" "Posts: compare authorId after findUnique in the access check" "igor" "2026-11-18T09:50:00Z" [ "app/api/posts/[postId]/route.ts" ];
            ];
          files =
            [
              { path = "app/api/posts/route.ts"; change = Modified; patch = posts_patch };
              { path = "app/api/posts/[postId]/route.ts"; change = Modified; patch = access_patch };
            ];
          reviews = [];
          threads = [];
          comments = [ comment 920001 "igor" "2026-11-18T09:52:00Z" "CI is queued; @misha this is the incident fix, a quick look please." ];
        };
        {
          number = 90;
          title = "Dark mode toggle in the dashboard header";
          author = "lena";
          state = Ready;
          head = "feat/dark-mode-toggle";
          base = "main";
          labels = [ "enhancement"; "ui" ];
          assignees = [ "lena" ];
          requested = [];
          milestone = Some "1.4";
          created = "2026-11-18T09:05:00Z";
          body = "Closes #88 (TAX-136). Moves `ModeToggle` into the dashboard header, next to `UserAccountNav`.";
          commits =
            [
              commit "pr90-1" "Dashboard: ModeToggle next to UserAccountNav" "lena" "2026-11-18T09:00:00Z" [ "app/(dashboard)/dashboard/layout.tsx" ];
              commit "pr90-2" "ModeToggle: icon-sized button" "lena" "2026-11-18T09:10:00Z" [ "components/mode-toggle.tsx" ];
            ];
          files =
            [
              { path = "components/mode-toggle.tsx"; change = Modified; patch = toggle_patch };
              { path = "app/(dashboard)/dashboard/layout.tsx"; change = Modified; patch = layout_patch };
            ];
          reviews = [];
          threads = [];
          comments = [ comment 900001 "lena" "2026-11-18T10:31:00Z" "tsc fails: `button.tsx` has no `size=\"icon\"`. Will fix after the editor review." ];
        };
        {
          number = 93;
          title = "Billing: keep Upgrade disabled while redirecting";
          author = "misha";
          state = Draft;
          head = "fix/billing-double-upgrade";
          base = "main";
          labels = [ "bug"; "billing" ];
          assignees = [ "misha" ];
          requested = [];
          milestone = Some "1.4";
          created = "2026-11-18T09:47:00Z";
          body = "Fixes #96 (TAX-138). `setIsLoading(true)` instead of toggling, and back to false only when the request fails.";
          commits = [ commit "pr93-1" "Billing: keep Upgrade disabled while redirecting" "misha" "2026-11-18T09:46:00Z" [ "components/billing-form.tsx" ] ];
          files = [ { path = "components/billing-form.tsx"; change = Modified; patch = billing_patch } ];
          reviews = [];
          threads = [];
          comments = [];
        };
        {
          number = 89;
          title = "Docs: writing posts with the editor";
          author = "anya";
          state = Ready;
          head = "docs/contentlayer-guide";
          base = "main";
          labels = [ "documentation" ];
          assignees = [ "anya" ];
          requested = [ "misha" ];
          milestone = Some "1.5";
          created = "2026-11-17T11:30:00Z";
          body = "TAX-135. A docs page on writing posts with Editor.js blocks.";
          commits = [ commit "pr89-1" "Docs: writing posts" "anya" "2026-11-17T11:29:00Z" [ "content/docs/writing-posts.mdx" ] ];
          files = [ { path = "content/docs/writing-posts.mdx"; change = Added; patch = docs_patch } ];
          reviews = [];
          threads = [];
          comments = [];
        };
        {
          number = 87;
          title = "Stripe API 2023-10-16 and STRIPE_PRO_PRICE_ID";
          author = "igor";
          state = Merged { by = "igor"; at = "2026-11-18T08:31:00Z" };
          head = "feat/stripe-api-2023-10-16";
          base = "main";
          labels = [ "billing"; "dependencies" ];
          assignees = [ "igor" ];
          requested = [];
          milestone = Some "1.4";
          created = "2026-11-16T10:00:00Z";
          body = "TAX-124. Bumps `apiVersion` in `lib/stripe.ts` and renames `STRIPE_PRO_MONTHLY_PLAN_ID` to `STRIPE_PRO_PRICE_ID`.";
          commits = [ commit "pr87-1" "Stripe API 2023-10-16" "igor" "2026-11-16T09:50:00Z" [ "lib/stripe.ts"; "env.mjs"; "config/subscriptions.ts" ] ];
          files = [];
          reviews = [ { reviewer = "misha"; verdict = Approved; at = "2026-11-17T15:00:00Z"; body = "" } ];
          threads = [];
          comments = [];
        };
        {
          number = 85;
          title = "Prisma: map Post.authorId to author_id";
          author = "igor";
          state = Merged { by = "igor"; at = "2026-11-17T16:10:00Z" };
          head = "fix/posts-author-id-column";
          base = "main";
          labels = [ "api" ];
          assignees = [ "igor" ];
          requested = [];
          milestone = Some "1.4";
          created = "2026-11-15T12:00:00Z";
          body = "TAX-125. `@map(\"author_id\")` on `Post.authorId`, migration `20261118083500_posts_author_id_snake_case`.";
          commits = [ commit "pr85-1" "Prisma: snake_case author_id" "igor" "2026-11-15T11:55:00Z" [ "prisma/schema.prisma" ] ];
          files = [];
          reviews = [ { reviewer = "anya"; verdict = Approved; at = "2026-11-17T15:30:00Z"; body = "" } ];
          threads = [];
          comments = [];
        };
        {
          number = 84;
          title = "Middleware: keep ?from= on the login redirect";
          author = "misha";
          state = Merged { by = "misha"; at = "2026-11-17T11:02:00Z" };
          head = "fix/login-redirect-from";
          base = "main";
          labels = [ "bug"; "auth" ];
          assignees = [ "misha" ];
          requested = [];
          milestone = Some "1.4";
          created = "2026-11-16T16:00:00Z";
          body = "Closes #82 (TAX-134).";
          commits = [ commit "pr84-1" "Middleware: keep ?from=" "misha" "2026-11-16T15:58:00Z" [ "middleware.ts" ] ];
          files = [];
          reviews = [ { reviewer = "igor"; verdict = Approved; at = "2026-11-17T10:00:00Z"; body = "" } ];
          threads = [];
          comments = [];
        };
        {
          number = 106;
          title = "Auth: fall back to the sign-in template in preview deployments";
          author = "devin-ai-integration[bot]";
          state = Ready;
          head = "devin/1763459120-magic-link-preview";
          base = "main";
          labels = [ "bug"; "auth" ];
          assignees = [];
          requested = [ "igor"; "anya" ];
          milestone = Some "1.4";
          created = "2026-11-18T10:12:00Z";
          body =
            lines
              [
                "Fixes #97.";
                "";
                "Preview deployments have no `POSTMARK_ACTIVATION_TEMPLATE`, so the magic link for a new account threw `Missing template id`. The activation template is now optional and falls back to the sign-in one.";
                "";
                "- `lib/auth.ts`: fall back to `POSTMARK_SIGN_IN_TEMPLATE`";
                "- `env.mjs`: `POSTMARK_ACTIVATION_TEMPLATE` is optional";
                "";
                "Link to Devin run: https://app.devin.ai/sessions/4f0c2b7e9d1a4e6f8b3c5a7d9e1f2a4b";
                "Requested by: Igor (@igor)";
              ];
          commits =
            [
              commit "pr106-1" "Auth: fall back to the sign-in template when the activation one is missing" "devin-ai-integration[bot]" "2026-11-18T10:09:00Z" [ "lib/auth.ts" ];
              commit "pr106-2" "env: POSTMARK_ACTIVATION_TEMPLATE is optional" "devin-ai-integration[bot]" "2026-11-18T10:11:00Z" [ "env.mjs" ];
            ];
          files = [ { path = "lib/auth.ts"; change = Modified; patch = template_patch }; { path = "env.mjs"; change = Modified; patch = env_patch } ];
          reviews = [];
          threads = [];
          comments = [];
        };
        {
          number = 105;
          title = "ModeToggle: render the icon only after mount";
          author = "Copilot";
          state = Ready;
          head = "copilot/fix-80";
          base = "main";
          labels = [ "bug"; "ui" ];
          assignees = [ "lena"; "Copilot" ];
          requested = [ "lena" ];
          milestone = Some "1.4";
          created = "2026-11-18T10:05:00Z";
          body =
            lines
              [
                "Fixes #80.";
                "";
                "`ModeToggle` read the theme during the server render, so the first client render disagreed with the server's HTML. It now renders a placeholder of the same size until it has mounted.";
                "";
                "💡 You can make Copilot smarter by setting up custom instructions, customizing its development environment and configuring Model Context Protocol (MCP) servers. Learn more in [Copilot coding agent tips](https://gh.io/copilot-coding-agent-tips) in the docs.";
              ];
          commits =
            [
              commit "pr105-1" "Initial plan" "copilot-swe-agent[bot]" "2026-11-18T09:58:00Z" [];
              commit "pr105-2" "ModeToggle: render the icon only after mount\n\nCo-authored-by: lena <lena@users.noreply.github.com>" "copilot-swe-agent[bot]" "2026-11-18T10:04:00Z" [ "components/mode-toggle.tsx" ];
            ];
          files = [ { path = "components/mode-toggle.tsx"; change = Modified; patch = mounted_patch } ];
          reviews = [];
          threads = [];
          comments = [ comment 1050001 "Copilot" "2026-11-18T10:05:00Z" "I've fixed the hydration warning in `ModeToggle`; `pnpm lint` and `pnpm typecheck` pass." ];
        };
        {
          number = 104;
          title = "Dashboard: a clearer empty state with a Create post call to action";
          author = "oleg";
          state = Ready;
          head = "cursor/empty-dashboard-cta-7f3a";
          base = "main";
          labels = [ "enhancement"; "ui" ];
          assignees = [ "oleg" ];
          requested = [ "anya" ];
          milestone = Some "1.5";
          created = "2026-11-18T09:55:00Z";
          body =
            lines
              [
                "Closes #79.";
                "";
                "## Prompt";
                "Make the empty dashboard invite the first post: a primary Create post button, and say that drafts save on their own.";
                "";
                "## Changes";
                "- The empty state's title and description speak to a first post";
                "- `PostCreateButton` is the primary button there";
                "";
                "[Open in Cursor](https://cursor.com/background-agent?bcId=bc-5d1e3c2a-7a43-4f0e-9a0c-2b8d6e4f1a90) · [Open in Web](https://cursor.com/agents?id=bc-5d1e3c2a-7a43-4f0e-9a0c-2b8d6e4f1a90)";
              ];
          commits =
            [
              commit "pr104-1" "Dashboard: empty state invites the first post\n\nCo-authored-by: Cursor Agent <cursoragent@cursor.com>" "oleg" "2026-11-18T09:54:00Z" [ "app/(dashboard)/dashboard/page.tsx" ];
            ];
          files = [ { path = "app/(dashboard)/dashboard/page.tsx"; change = Modified; patch = empty_patch } ];
          reviews = [];
          threads = [];
          comments = [];
        };
        {
          number = 103;
          title = "OG: dark variant for blog post images";
          author = "lena";
          state = Ready;
          head = "codex/og-dark-variant";
          base = "main";
          labels = [ "enhancement"; "codex" ];
          assignees = [ "lena" ];
          requested = [ "anya" ];
          milestone = Some "1.5";
          created = "2026-11-18T09:40:00Z";
          body =
            lines
              [
                "Closes #98.";
                "";
                "## Summary";
                "- `mode=dark` paints the OG image on a dark background with a light heading";
                "- a unit test for the schema's `mode`";
                "";
                "## Testing";
                "- ✅ `pnpm lint`";
                "- ✅ `pnpm test`";
                "";
                "------";
                "https://chatgpt.com/codex/tasks/task_e_6740b2f1c8a48332a91d1d2e0f4b7a9c";
              ];
          commits = [ commit "pr103-1" "OG: dark variant for blog post images" "lena" "2026-11-18T09:38:00Z" [ "app/api/og/route.tsx"; "__tests__/og.test.ts" ] ];
          files = [ { path = "app/api/og/route.tsx"; change = Modified; patch = og_patch }; { path = "__tests__/og.test.ts"; change = Added; patch = og_test_patch } ];
          reviews = [];
          threads = [];
          comments = [];
        };
        {
          number = 102;
          title = "Editor: mount Editor.js once and keep the first block";
          author = "misha";
          state = Ready;
          head = "misha/editor-mount-once";
          base = "main";
          labels = [ "bug"; "editor" ];
          assignees = [ "misha" ];
          requested = [ "anya" ];
          milestone = Some "1.4";
          created = "2026-11-18T09:30:00Z";
          body =
            lines
              [
                "Fixes #95.";
                "";
                "React 18's strict mode ran `initializeEditor` twice, so two Editor.js instances raced for `#editor` and the second dropped the first block. A ref now guards the mount and is cleared on unmount.";
                "";
                "🤖 Generated with [Claude Code](https://claude.com/claude-code)";
              ];
          commits =
            [
              commit "pr102-1" "Editor: mount Editor.js once and keep the first block\n\nCo-Authored-By: Claude <noreply@anthropic.com>" "misha" "2026-11-18T09:28:00Z" [ "components/editor.tsx" ];
            ];
          files = [ { path = "components/editor.tsx"; change = Modified; patch = mount_patch } ];
          reviews = [];
          threads =
            [
              {
                path = "components/editor.tsx";
                line = 48;
                side = Right;
                resolution = Unresolved;
                replies = [ comment 1020001 "igor" "2026-11-18T09:44:00Z" "Does the guard survive Fast Refresh? The ref resets there." ];
              };
            ];
          comments = [];
        };
      ];
    workflows =
      [
        { id = 1; name = "CI"; path = ".github/workflows/ci.yml" };
        { id = 2; name = "Deploy prod"; path = ".github/workflows/deploy.yml" };
        { id = 3; name = "E2E nightly"; path = ".github/workflows/e2e-nightly.yml" };
      ];
    runs =
      [
        { id = 4106; workflow = 1; number = 312; title = "Billing: keep Upgrade disabled while redirecting"; branch = "fix/billing-double-upgrade"; sha = sha "pr93-1"; event = "pull_request"; actor = "misha"; started = "2026-11-18T09:49:00Z"; progress = In_progress; pull = Some 93 };
        { id = 4105; workflow = 1; number = 311; title = "Posts API: read author_id with a fallback"; branch = "fix/posts-author-id"; sha = sha "pr92-2"; event = "pull_request"; actor = "igor"; started = "2026-11-18T09:52:00Z"; progress = Queued; pull = Some 92 };
        { id = 4104; workflow = 1; number = 310; title = "Editor: autosave drafts every 10 seconds"; branch = "feat/editor-autosave"; sha = sha "pr91-3"; event = "pull_request"; actor = "misha"; started = "2026-11-18T09:32:00Z"; progress = Completed Success; pull = Some 91 };
        { id = 4102; workflow = 1; number = 309; title = "Dark mode toggle in the dashboard header"; branch = "feat/dark-mode-toggle"; sha = sha "pr90-2"; event = "pull_request"; actor = "lena"; started = "2026-11-18T09:13:00Z"; progress = Completed Failure; pull = Some 90 };
        { id = 4101; workflow = 2; number = 58; title = "Merge pull request #87 from taxonomy-team/feat/stripe-api-2023-10-16"; branch = "main"; sha = sha "merge-87"; event = "push"; actor = "igor"; started = "2026-11-18T08:40:00Z"; progress = Completed Failure; pull = None };
        { id = 4100; workflow = 1; number = 308; title = "Merge pull request #87 from taxonomy-team/feat/stripe-api-2023-10-16"; branch = "main"; sha = sha "merge-87"; event = "push"; actor = "igor"; started = "2026-11-18T08:32:00Z"; progress = Completed Success; pull = None };
        { id = 4099; workflow = 3; number = 41; title = "E2E nightly"; branch = "main"; sha = sha "merge-85"; event = "schedule"; actor = "github-actions[bot]"; started = "2026-11-18T03:00:00Z"; progress = Completed Failure; pull = None };
        { id = 4097; workflow = 1; number = 306; title = "Docs: writing posts with the editor"; branch = "docs/contentlayer-guide"; sha = sha "pr89-1"; event = "pull_request"; actor = "anya"; started = "2026-11-17T11:31:00Z"; progress = Completed Cancelled; pull = Some 89 };
      ];
    jobs =
      [
        { id = 41061; run = 4106; name = "lint"; steps = setup @ [ install done_; step "Run pnpm lint" done_ 9 ~output:[ "> next lint"; "✔ No ESLint warnings or errors" ] ] @ finish done_ };
        { id = 41062; run = 4106; name = "typecheck"; steps = setup @ [ install done_; step "Run pnpm typecheck" In_progress 0 ~output:[ "> tsc --noEmit" ] ] @ finish Queued };
        waiting 41063 4106 "e2e" "Run pnpm test:e2e";
        waiting 41051 4105 "lint" "Run pnpm lint";
        waiting 41052 4105 "typecheck" "Run pnpm typecheck";
        waiting 41053 4105 "e2e" "Run pnpm test:e2e";
        ci 41041 4104 "lint" (step "Run pnpm lint" done_ 8 ~output:[ "> next lint"; "✔ No ESLint warnings or errors" ]);
        ci 41042 4104 "typecheck" (step "Run pnpm typecheck" done_ 34 ~output:[ "> tsc --noEmit" ]);
        ci 41043 4104 "e2e" (step "Run pnpm test:e2e" done_ 212 ~output:[ "Running 18 tests using 4 workers"; "  18 passed (3.4m)" ]);
        ci 41021 4102 "lint" (step "Run pnpm lint" done_ 9 ~output:[ "> next lint"; "✔ No ESLint warnings or errors" ]);
        { id = 41022; run = 4102; name = "typecheck"; steps = setup @ [ install done_; step "Run pnpm typecheck" (Completed Failure) 31 ~output:mode_toggle_error ] @ skipped_after (Completed Skipped) };
        ci 41023 4102 "e2e" (step "Run pnpm test:e2e" done_ 104 ~output:[ "Running 18 tests using 4 workers"; "  18 passed (1.7m)" ]);
        { id = 41011; run = 4101; name = "migrate"; steps = setup @ [ install done_; step "Run pnpm prisma migrate deploy" done_ 6 ~output:[ "Applying migration `20261118083500_posts_author_id_snake_case`"; "All migrations have been successfully applied." ] ] @ finish done_ };
        { id = 41012; run = 4101; name = "vercel-deploy"; steps = setup @ [ install done_; step "Run vercel build --prod" (Completed Failure) 48 ~output:vercel_error ] @ skipped_after (Completed Skipped) };
        ci 41001 4100 "lint" (step "Run pnpm lint" done_ 9 ~output:[ "> next lint"; "✔ No ESLint warnings or errors" ]);
        ci 41002 4100 "typecheck" (step "Run pnpm typecheck" done_ 36 ~output:[ "> tsc --noEmit" ]);
        ci 41003 4100 "build" (step "Run pnpm build" done_ 251 ~output:[ "> contentlayer build && next build"; "✓ Compiled successfully"; "✓ Generating static pages (24/24)" ]);
        { id = 40991; run = 4099; name = "e2e-full"; steps = setup @ [ install done_; step "Run pnpm test:e2e --project=all" (Completed Failure) 1180 ~output:playwright_error ] @ skipped_after (Completed Skipped) };
        { id = 40971; run = 4097; name = "lint"; steps = setup @ [ install done_; step "Run pnpm lint" (Completed Cancelled) 27 ~output:[ "> next lint"; "##[error]The operation was canceled." ] ] @ skipped_after (Completed Skipped) };
      ];
    checks =
      [
        { pull = 106; name = "CI / lint"; app = "github-actions"; conclusion = Success };
        { pull = 106; name = "CI / typecheck"; app = "github-actions"; conclusion = Failure };
        { pull = 105; name = "Copilot"; app = "copilot-swe-agent"; conclusion = Success };
        { pull = 105; name = "CI / typecheck"; app = "github-actions"; conclusion = Success };
        { pull = 104; name = "CI / lint"; app = "github-actions"; conclusion = Success };
        { pull = 104; name = "CI / typecheck"; app = "github-actions"; conclusion = Success };
        { pull = 103; name = "CI / test"; app = "github-actions"; conclusion = Success };
        { pull = 102; name = "CI / lint"; app = "github-actions"; conclusion = Success };
        { pull = 102; name = "CI / e2e"; app = "github-actions"; conclusion = Success };
      ];
    artifacts =
      [
        { id = 9101; run = 4104; name = "playwright-report"; bytes = 2_184_000 };
        { id = 9102; run = 4102; name = "playwright-report"; bytes = 2_040_000 };
        { id = 9103; run = 4100; name = "next-build"; bytes = 48_600_000 };
        { id = 9104; run = 4099; name = "playwright-report"; bytes = 12_800_000 };
        { id = 9105; run = 4099; name = "playwright-traces"; bytes = 31_200_000 };
      ];
    releases =
      [
        {
          id = 7104;
          tag = "v1.4.0";
          name = "Taxonomy 1.4.0";
          author = "anya";
          publication = Unpublished;
          body = lines [ "## What's changed"; "- Editor: autosave drafts every 10 seconds (#91)"; "- Dark mode toggle in the dashboard header (#90)"; "- Stripe API 2023-10-16 (#87)" ];
        };
        {
          id = 7103;
          tag = "v1.4.0-rc.1";
          name = "1.4.0 release candidate 1";
          author = "anya";
          publication = Prerelease "2026-11-17T09:10:00Z";
          body =
            lines
              [
                "First release candidate for 1.4. Code freeze is Thursday 18:00.";
                "";
                "## What's changed";
                "- Middleware: keep ?from= on the login redirect by @misha in #84";
                "- Prisma: map Post.authorId to author_id by @igor in #85";
                "- Billing page: renewal date and cancel state by @misha in #83";
                "";
                "**Full changelog**: v1.3.2...v1.4.0-rc.1";
              ];
        };
        {
          id = 7102;
          tag = "v1.3.2";
          name = "1.3.2";
          author = "anya";
          publication = Published "2026-11-04T12:10:00Z";
          body = lines [ "## What's changed"; "- OG: accept mode=dark by @lena in #78"; "- Editor: guard against a missing #editor holder by @misha in #76"; ""; "**Full changelog**: v1.3.1...v1.3.2" ];
        };
        {
          id = 7101;
          tag = "v1.3.1";
          name = "1.3.1";
          author = "anya";
          publication = Published "2026-10-21T12:10:00Z";
          body = lines [ "## What's changed"; "- Posts: verify access before PATCH and DELETE by @igor in #72" ];
        };
        { id = 7100; tag = "v1.3.0"; name = "1.3.0"; author = "anya"; publication = Published "2026-10-02T12:10:00Z"; body = "Contentlayer docs, the billing page and Stripe checkout." };
      ];
    notifications =
      [
        { thread = "18110091"; subject = Pull 91; title = "Editor: autosave drafts every 10 seconds"; reason = "review_requested"; unread = `Unread; updated = "2026-11-18T09:41:00Z" };
        { thread = "18110094"; subject = Issue 94; title = "GET /api/posts returns 500: column posts.authorId does not exist"; reason = "mention"; unread = `Unread; updated = "2026-11-18T09:20:00Z" };
        { thread = "18110092"; subject = Pull 92; title = "Posts API: read author_id with a fallback"; reason = "subscribed"; unread = `Unread; updated = "2026-11-18T09:52:00Z" };
        { thread = "18114102"; subject = Run 4102; title = "CI workflow run failed for feat/dark-mode-toggle branch"; reason = "ci_activity"; unread = `Unread; updated = "2026-11-18T09:17:00Z" };
        { thread = "18110099"; subject = Discussion 99; title = "Release 1.4 plan and code freeze"; reason = "author"; unread = `Read; updated = "2026-11-17T18:20:00Z" };
        { thread = "18117103"; subject = Tagged "v1.4.0-rc.1"; title = "1.4.0 release candidate 1"; reason = "subscribed"; unread = `Read; updated = "2026-11-17T09:10:00Z" };
      ];
    categories = [ "Announcements"; "General"; "Ideas"; "Q&A" ];
    discussions =
      [
        {
          number = 99;
          title = "Release 1.4 plan and code freeze";
          category = "Announcements";
          author = "anya";
          created = "2026-11-16T10:00:00Z";
          body =
            lines
              [
                "1.4 ships **Friday**. Code freeze is **Thursday 18:00**.";
                "";
                "- Fri 10:00: `editor-autosave` to 50 %";
                "- Fri 12:00: 100 % if Sentry shows no new errors";
                "- Migrations run only after a green Vercel build";
              ];
          answers =
            [
              {
                said = comment 990001 "igor" "2026-11-17T17:40:00Z" "Agreed on migrations after a green build: #85 taught us that one.";
                chosen = `Reply;
                replies = [ comment 990002 "anya" "2026-11-17T18:20:00Z" "Added to the release checklist in Notion." ];
              };
            ];
        };
        {
          number = 100;
          title = "How do I seed the local SQLite database?";
          category = "Q&A";
          author = "oleg";
          created = "2026-11-14T12:00:00Z";
          body = "After `pnpm install` the dashboard is empty. Is there a seed for the demo user?";
          answers =
            [
              {
                said = comment 1000001 "misha" "2026-11-14T12:30:00Z" "Run `pnpm prisma db push && pnpm prisma db seed`; the seed creates the demo user and three posts.";
                chosen = `Answer;
                replies = [ comment 1000002 "oleg" "2026-11-14T12:41:00Z" "That did it, thanks." ];
              };
            ];
        };
        {
          number = 101;
          title = "RFC: render OG images on the edge runtime";
          category = "Ideas";
          author = "lena";
          created = "2026-11-17T15:00:00Z";
          body = "`app/api/og/route.tsx` runs on Node. On the edge it would start faster and could pass `mode=dark` from the post's theme.";
          answers = [];
        };
      ];
    project =
      {
        number = 1;
        title = "Taxonomy 1.4";
        about = "Release 1.4: everything that ships Friday";
        statuses = [ "Todo"; "In progress"; "In review"; "Done" ];
        priorities = [ "P0"; "P1"; "P2" ];
        cards =
          [
            { item = 30094; content = Issue 94; status = "In progress"; priority = "P0" };
            { item = 30092; content = Pull 92; status = "In review"; priority = "P0" };
            { item = 30096; content = Issue 96; status = "In progress"; priority = "P0" };
            { item = 30091; content = Pull 91; status = "In review"; priority = "P1" };
            { item = 30095; content = Issue 95; status = "In progress"; priority = "P1" };
            { item = 30097; content = Issue 97; status = "Todo"; priority = "P1" };
            { item = 30090; content = Pull 90; status = "In progress"; priority = "P2" };
            { item = 30098; content = Issue 98; status = "Todo"; priority = "P2" };
            { item = 30082; content = Issue 82; status = "Done"; priority = "P1" };
            { item = 30087; content = Pull 87; status = "Done"; priority = "P0" };
          ];
      };
  }
