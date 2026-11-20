let world =
  let editor title = `Assoc [ ("time", `Int 1763452800000); ("version", `String "2.26.5"); ("blocks", `List [ `Assoc [ ("type", `String "header"); ("data", `Assoc [ ("text", `String title); ("level", `Int 1) ]) ] ]) ] in
  let account id user provider subject created =
    [ `String id; `String user; `String (if provider = "github" then "oauth" else "email"); `String provider; `String subject; `Null; `Null; `Null; `String "bearer"; `String "read:user,user:email"; `Null; `Null; `String created; `String created ]
  in
  {
    World.slack =
      {
        World.Slack.channels =
          [
            ("C01", "taxonomy-dev", "Taxonomy development. Release 1.4 ships Friday");
            ("C02", "design", "Dashboard, editor and components/ui reviews");
            ("C03", "incidents", "Prod is on fire? Post here");
          ];
        history =
          [
            ( "C01",
              [
                ("09:12", "Anya", "Morning! Reminder: release 1.4 ships Friday, code freeze Thursday at 18:00", 2, [ "👍 4" ]);
                ("09:35", "Igor", "GET /api/posts returns 500 since the 08:40 deploy: the author_id migration ran but the Vercel build failed, so prod still queries posts.authorId. On it, TAX-131", 3, [ "👀 3" ]);
                ("09:41", "Misha", "Editor autosave (TAX-128) preview is up, PR #91 needs a second review", 1, []);
                ("10:05", "Oleg", "Clicking Upgrade to PRO twice creates two Stripe subscriptions: setIsLoading(!isLoading) in billing-form.tsx re-enables the button. Filed TAX-138", 2, [ "😬 2" ]);
                ("10:31", "Lena", "Dark mode toggle PR #90 fails tsc: button.tsx has no size=\"icon\". Will fix after the editor review", 0, []);
                ("11:15", "Anya", "Let's decide at standup whether the dark OG images (TAX-137) move to 1.5", 5, [ "🙏 3" ]);
              ] );
            ( "C02",
              [
                ("10:00", "Lena", "Dark dashboard and editor screens are in Figma, \"Taxonomy — Dashboard 1.4\"", 1, [ "🔥 3" ]);
                ("10:20", "Misha", "Does the ModeToggle move from the site footer to the dashboard header, or into the user menu?", 2, []);
                ("10:44", "Lena", "Header, next to UserAccountNav. On mobile it goes into mobile-nav.tsx", 0, []);
              ] );
            ( "C03",
              [
                ("08:52", "PagerDuty", "🔴 [Datadog] api: 5xx on /api/posts > 5%, assigned to Igor", 1, []);
                ("08:55", "Sentry", "🔴 PrismaClientKnownRequestError: The column `posts.authorId` does not exist — app/api/posts/route.ts:23, 1240 events", 4, []);
                ("09:03", "Igor", "Acked. Migration 20261118083500 renamed the column to author_id, prod build dpl_9Kx2mT failed on STRIPE_PRO_PRICE_ID, so the 1.3.2 Prisma client is still live", 0, [ "👀 1" ]);
                ("09:20", "Igor", "Fix: add STRIPE_PRO_PRICE_ID to Vercel production and redeploy. PR #92 keeps posts working whichever client runs", 2, []);
              ] );
          ];
      };
    jira =
      {
        World.Jira.issues =
          [
            ( "TAX-121",
              "Story",
              "Billing page: renewal date and cancel state",
              "Done",
              "Misha",
              "Medium",
              3,
              "app/(dashboard)/dashboard/billing/page.tsx reads cancel_at_period_end from stripe.subscriptions.retrieve and shows when the PRO plan renews or ends." );
            ( "TAX-124",
              "Story",
              "Stripe API 2023-10-16 and STRIPE_PRO_PRICE_ID",
              "Done",
              "Igor",
              "High",
              5,
              "Bump apiVersion in lib/stripe.ts and rename STRIPE_PRO_MONTHLY_PLAN_ID to STRIPE_PRO_PRICE_ID in env.mjs and config/subscriptions.ts. Merged in PR #87." );
            ( "TAX-125",
              "Task",
              "Prisma: snake_case column for Post.authorId",
              "Done",
              "Igor",
              "Medium",
              2,
              "@map(\"author_id\") on Post.authorId in prisma/schema.prisma, migration 20261118083500_posts_author_id_snake_case. PR #85." );
            ( "TAX-128",
              "Story",
              "Editor: autosave drafts every 10 seconds",
              "In Review",
              "Misha",
              "High",
              5,
              "components/editor.tsx sends ref.current.save() to PATCH /api/posts/[postId] on a timer instead of waiting for Save. PR #91, flag editor-autosave." );
            ( "TAX-129",
              "Bug",
              "Editor.js mounts twice and loses the first block",
              "Testing",
              "Misha",
              "High",
              3,
              "initializeEditor in components/editor.tsx runs twice under React strict mode; the second new EditorJS finds no #editor holder. Sentry TAXONOMY-3K." );
            ( "TAX-131",
              "Bug",
              "GET /api/posts returns 500 after the author_id migration",
              "In Progress",
              "Igor",
              "Critical",
              3,
              "Prod still runs the 1.3.2 Prisma client, which queries posts.authorId in app/api/posts/route.ts:23 and verifyCurrentUserHasAccessToPost. Sentry TAXONOMY-4F, PagerDuty Q3TAX8P1." );
            ( "TAX-133",
              "Bug",
              "Magic link sign-in fails: Missing template id",
              "To Do",
              "Igor",
              "Medium",
              2,
              "sendVerificationRequest in lib/auth.ts:45 throws when POSTMARK_SIGN_IN_TEMPLATE is not set, which is the case in preview deployments. Sentry TAXONOMY-3P." );
            ( "TAX-134",
              "Story",
              "Keep ?from= on the login redirect",
              "Done",
              "Misha",
              "Low",
              2,
              "middleware.ts sends signed-out visits to /dashboard and /editor to /login?from=… and back after sign-in. PR #84." );
            ("TAX-135", "Task", "Docs: Contentlayer guide for the editor", "In Progress", "Anya", "Low", 2, "A new page in content/docs on writing posts with Editor.js blocks, built by contentlayer.config.js.");
            ( "TAX-136",
              "Story",
              "Dark mode toggle in the dashboard header",
              "In Progress",
              "Lena",
              "Medium",
              3,
              "Move ModeToggle from components/site-footer.tsx to the dashboard header next to UserAccountNav. Screens in Figma \"Taxonomy — Dashboard 1.4\". PR #90." );
            ("TAX-137", "Task", "OG images: dark variant for blog posts", "To Do", "Lena", "Low", 2, "app/api/og/route.tsx already accepts mode=dark; blog posts need to pass it. Candidate to move to 1.5.");
            ( "TAX-138",
              "Bug",
              "Two PRO subscriptions when Upgrade is clicked twice",
              "Testing",
              "Oleg",
              "Critical",
              3,
              "setIsLoading(!isLoading) in components/billing-form.tsx:34 re-enables the button on the second click, so /api/users/stripe opens two checkout sessions. PR #93." );
            ( "TAX-140",
              "Task",
              "Empty dashboard: a Create post call to action",
              "To Do",
              "Lena",
              "Medium",
              2,
              "components/empty-placeholder.tsx on /dashboard with a PostCreateButton, from the Miro board \"Onboarding and editor UX\"." );
          ];
      };
    miro =
      {
        World.Miro.boards = [ ("B1", "Sprint 21 retro"); ("B2", "Onboarding and editor UX") ];
        items =
          [
            ("B1", "f1", "frame", "What went well", "gray", 0, 0, 300, 420, "");
            ("B1", "f2", "frame", "What slowed us down", "gray", 340, 0, 300, 420, "");
            ("B1", "f3", "frame", "Action items", "gray", 680, 0, 300, 420, "");
            ("B1", "s1", "sticky", "Billing page shipped early", "green", 20, 60, 120, 90, "f1");
            ("B1", "s2", "sticky", "Contentlayer docs build in 9 s", "green", 160, 60, 120, 90, "f1");
            ("B1", "s3", "sticky", "Prisma migrations surprised prod twice", "red", 360, 60, 120, 90, "f2");
            ("B1", "s4", "sticky", "Stripe test and live keys mixed up", "red", 500, 60, 120, 90, "f2");
            ("B1", "s5", "sticky", "Migrations only after a green build: Igor", "yellow", 700, 60, 120, 90, "f3");
            ("B1", "s6", "sticky", "Editor e2e on every PR: Oleg", "yellow", 840, 60, 120, 90, "f3");
            ("B1", "s7", "sticky", "Freeze one day before release", "yellow", 700, 170, 120, 90, "f3");
            ("B2", "o1", "sticky", "Sign in: magic link or GitHub", "blue", 0, 0, 140, 90, "");
            ("B2", "o2", "sticky", "Empty dashboard", "blue", 180, 0, 140, 90, "");
            ("B2", "o3", "sticky", "First post in the editor", "blue", 360, 0, 140, 90, "");
            ("B2", "o4", "sticky", "Publish", "blue", 540, 0, 140, 90, "");
            ("B2", "o5", "sticky", "Upgrade to PRO after 3 posts", "blue", 720, 0, 140, 90, "");
            ("B2", "o6", "sticky", "Create post call to action (TAX-140)", "yellow", 180, 130, 140, 90, "");
            ("B2", "o7", "sticky", "Autosave so drafts never get lost (TAX-128)", "yellow", 360, 130, 140, 90, "");
            ("B2", "o8", "sticky", "Toggle dark mode from the header (TAX-136)", "yellow", 540, 130, 140, 90, "");
          ];
      };
    github =
      {
        World.Github.repository = "taxonomy-team/taxonomy";
        pulls =
          [
            (91, "Editor: autosave drafts every 10 seconds", "Misha", "open", "passing", "1 approval, waiting for a second", "TAX-128");
            (90, "Dark mode toggle in the dashboard header", "Lena", "open", "failing", "no reviews", "TAX-136");
            (93, "Billing: keep Upgrade disabled while redirecting", "Misha", "draft", "pending", "draft", "TAX-138");
            (92, "Posts API: read author_id with a fallback", "Igor", "open", "pending", "review requested from Misha", "TAX-131");
            (87, "Stripe API 2023-10-16 and STRIPE_PRO_PRICE_ID", "Igor", "merged", "passing", "merged", "TAX-124");
            (85, "Prisma: map Post.authorId to author_id", "Igor", "merged", "passing", "merged", "TAX-125");
            (84, "Middleware: keep ?from= on the login redirect", "Misha", "merged", "passing", "merged", "TAX-134");
          ];
      };
    calendar =
      {
        World.Calendar.events =
          [
            ("10:00", "10:15", "Taxonomy standup", "Anya, Igor, Lena, Misha, Oleg", "Zoom");
            ("12:00", "13:00", "Editor UX review", "Lena, Anya, Misha", "Design room");
            ("15:00", "15:30", "1.5 grooming", "Anya, Igor, Misha", "Zoom");
            ("17:30", "18:00", "Release 1.4 go/no-go", "Everyone", "Zoom");
          ];
      };
    sentry =
      (let frame file call line column code = { World.Sentry.file; call; line; column; code; before = []; after = [] } in
       let prisma =
         frame "node_modules/@prisma/client/runtime/library.js" "In.handleRequestError" 123 6877
           "throw new PrismaClientKnownRequestError(message, { code, clientVersion, meta })"
       in
       let renamed =
         {
           World.Sentry.sha = "a41c9e27d0b3f5e8c2a6b1d94f7e03c58b2d6a10";
           message = "Prisma: map Post.authorId to author_id (#85)";
           author = "Igor";
           date = "2026-11-17T15:12:00Z";
         }
       in
       let stripe =
         {
           World.Sentry.sha = "c93b0e1f4a7d2c68e5b9f03a1d74c2e8b6f05d39";
           message = "Stripe API 2023-10-16 and STRIPE_PRO_PRICE_ID (#87)";
           author = "Igor";
           date = "2026-11-18T08:31:00Z";
         }
       in
       let redirect =
         {
           World.Sentry.sha = "5e2d8a0c7b4f1e93d6a2c5b8f0e7d14a3c9b6e27";
           message = "Middleware: keep ?from= on the login redirect (#84)";
           author = "Misha";
           date = "2026-11-17T16:48:00Z";
         }
       in
       let browsers total =
         ("browser", [ ("Chrome 131", total * 52 / 100); ("Safari 18.1", total * 27 / 100); ("Firefox 132", total * 14 / 100); ("Edge 131", total * 7 / 100) ])
       in
       {
         World.Sentry.organization = "taxonomy";
         region = "https://us.sentry.io";
         project = "taxonomy";
         tracker = "https://taxonomy.atlassian.net";
         you = { id = "2000"; name = "You"; email = "you@taxonomy.dev" };
         members =
           [
             { id = "2001"; name = "Anya"; email = "anya@taxonomy.dev" };
             { id = "2002"; name = "Igor"; email = "igor@taxonomy.dev" };
             { id = "2003"; name = "Lena"; email = "lena@taxonomy.dev" };
             { id = "2004"; name = "Misha"; email = "misha@taxonomy.dev" };
             { id = "2005"; name = "Oleg"; email = "oleg@taxonomy.dev" };
           ];
         teams = [ ("backend", "41"); ("frontend", "42") ];
         reporters =
           [
             ("Devon King", "devon@writersguild.io", "Berlin");
             ("Sam Lee", "sam.lee@example.com", "Toronto");
             ("Tom Becker", "tom@becker.dev", "Munich");
             ("Priya Nair", "priya@inkwell.app", "Bengaluru");
             ("Ana Souza", "ana.souza@example.com", "Lisbon");
             ("Kenji Ito", "kenji@notes.jp", "Osaka");
           ];
         issues =
           [
             {
               id = "TAXONOMY-4F";
               title = "PrismaClientKnownRequestError: The column `posts.authorId` does not exist in the current database.";
               culprit = "app/api/posts/route.ts in GET";
               level = Error;
               status = Unresolved;
               priority = High;
               assignee = Some "Igor";
               events = 1240;
               users = 386;
               first_seen = "2026-11-18T08:45:12Z";
               last_seen = "2026-11-18T09:58:40Z";
               release = "taxonomy@1.3.2";
               request = "GET https://taxonomy.dev/api/posts";
               frames =
                 [
                   frame "node_modules/next/dist/server/future/route-modules/app-route/module.js" "AppRouteRouteModule.execute" 247 28
                     "const res = await handler(request, context)";
                   {
                     (frame "app/api/posts/route.ts" "GET" 23 33 "    const posts = await db.post.findMany({") with
                     before = [ "    }"; ""; "    const { user } = session" ];
                     after = [ "      select: {"; "        id: true,"; "        title: true," ];
                   };
                   prisma;
                 ];
               tags =
                 [
                   ("environment", [ ("production", 1240) ]);
                   ("release", [ ("taxonomy@1.3.2", 1240) ]);
                   ("url", [ ("https://taxonomy.dev/api/posts", 1240) ]);
                   browsers 1240;
                   ("runtime", [ ("node 20.11.1", 1240) ]);
                   ("prisma.client", [ ("5.6.0", 1240) ]);
                 ];
               cause =
                 Some
                   "Migration 20261118083500 renamed posts.authorId to author_id at 08:40, but the production build dpl_9Kx2mT failed on \
                    STRIPE_PRO_PRICE_ID, so release 1.3.2 still runs a Prisma client that selects posts.authorId in db.post.findMany \
                    (app/api/posts/route.ts:23).";
               suspect = Some renamed;
               ticket = Some "TAX-131";
               notes =
                 [
                   { author = "Igor"; time = "2026-11-18T09:05:00Z"; text = "Paged by PagerDuty Q3TAX8P1. Same column as TAXONOMY-4G, tracking it in TAX-131." };
                   { author = "Igor"; time = "2026-11-18T09:22:00Z"; text = "PR #92 reads author_id with a fallback; the real fix is a green production build with STRIPE_PRO_PRICE_ID set." };
                 ];
             };
             {
               id = "TAXONOMY-4G";
               title = "PrismaClientKnownRequestError: The column `posts.authorId` does not exist in the current database.";
               culprit = "app/api/posts/[postId]/route.ts in verifyCurrentUserHasAccessToPost";
               level = Error;
               status = Unresolved;
               priority = High;
               assignee = None;
               events = 212;
               users = 94;
               first_seen = "2026-11-18T08:46:03Z";
               last_seen = "2026-11-18T09:54:18Z";
               release = "taxonomy@1.3.2";
               request = "PATCH https://taxonomy.dev/api/posts/clp2x9k0w0001";
               frames =
                 [
                   {
                     (frame "app/api/posts/[postId]/route.ts" "PATCH" 53 17 "    if (!(await verifyCurrentUserHasAccessToPost(params.postId))) {") with
                     before = [ ""; "    // Check if the user has access to this post." ];
                     after = [ "      return new Response(null, { status: 403 })"; "    }" ];
                   };
                   {
                     (frame "app/api/posts/[postId]/route.ts" "verifyCurrentUserHasAccessToPost" 85 31 "  const count = await db.post.count({") with
                     before = [ "async function verifyCurrentUserHasAccessToPost(postId: string) {"; "  const session = await getServerSession(authOptions)" ];
                     after = [ "    where: {"; "      id: postId," ];
                   };
                   prisma;
                 ];
               tags =
                 [
                   ("environment", [ ("production", 212) ]);
                   ("release", [ ("taxonomy@1.3.2", 212) ]);
                   ("url", [ ("https://taxonomy.dev/api/posts/[postId]", 212) ]);
                   browsers 212;
                   ("runtime", [ ("node 20.11.1", 212) ]);
                 ];
               cause = Some "The same rename as TAXONOMY-4F: db.post.count in verifyCurrentUserHasAccessToPost filters on posts.authorId, which no longer exists.";
               suspect = Some renamed;
               ticket = Some "TAX-131";
               notes = [];
             };
             {
               id = "TAXONOMY-2X";
               title = "Warning: Prop `className` did not match. Server: \"light\" Client: \"dark\"";
               culprit = "components/mode-toggle.tsx in ModeToggle";
               level = Warning;
               status = Unresolved;
               priority = Low;
               assignee = Some "Lena";
               events = 3120;
               users = 1402;
               first_seen = "2026-11-02T11:20:00Z";
               last_seen = "2026-11-18T09:59:30Z";
               release = "taxonomy@1.3.0";
               request = "GET https://taxonomy.dev/dashboard";
               frames =
                 [
                   frame "components/theme-provider.tsx" "ThemeProvider" 9 10 "  return <NextThemesProvider {...props}>{children}</NextThemesProvider>";
                   {
                     (frame "components/mode-toggle.tsx" "ModeToggle" 16 24 "  const { setTheme } = useTheme()") with
                     before = [ ""; "export function ModeToggle() {" ];
                     after = [ ""; "  return (" ];
                   };
                 ];
               tags =
                 [
                   ("environment", [ ("production", 2980); ("preview", 140) ]);
                   ("release", [ ("taxonomy@1.3.2", 1710); ("taxonomy@1.3.1", 1090); ("taxonomy@1.3.0", 320) ]);
                   ("url", [ ("https://taxonomy.dev/dashboard", 2240); ("https://taxonomy.dev/editor", 880) ]);
                   browsers 3120;
                   ("os", [ ("macOS 15.1", 1530); ("Windows 11", 1090); ("iOS 18.1", 500) ]);
                 ];
               cause = None;
               suspect = None;
               ticket = Some "TAX-136";
               notes = [ { author = "Lena"; time = "2026-11-17T10:40:00Z"; text = "Goes away with the header ModeToggle in PR #90." } ];
             };
             {
               id = "TAXONOMY-3K";
               title = "Error: element with ID «editor» is missing. Pass correct holder's ID.";
               culprit = "components/editor.tsx in initializeEditor";
               level = Error;
               status = Unresolved;
               priority = Medium;
               assignee = Some "Misha";
               events = 214;
               users = 97;
               first_seen = "2026-11-10T14:02:00Z";
               last_seen = "2026-11-18T09:47:55Z";
               release = "taxonomy@1.3.1";
               request = "GET https://taxonomy.dev/editor/clp2x9k0w0001";
               frames =
                 [
                   frame "components/editor.tsx" "Editor.useEffect" 77 7 "      initializeEditor()";
                   {
                     (frame "components/editor.tsx" "initializeEditor" 48 22 "      const editor = new EditorJS({") with
                     before = [ ""; "    if (!ref.current) {" ];
                     after = [ "        holder: \"editor\","; "        onReady() {" ];
                   };
                   frame "node_modules/@editorjs/editorjs/dist/editorjs.mjs" "Ui.make" 2412 13
                     "throw Error(`element with ID «${holder}» is missing. Pass correct holder's ID.`)";
                 ];
               tags =
                 [
                   ("environment", [ ("production", 198); ("preview", 16) ]);
                   ("release", [ ("taxonomy@1.3.2", 121); ("taxonomy@1.3.1", 93) ]);
                   ("url", [ ("https://taxonomy.dev/editor/[postId]", 214) ]);
                   browsers 214;
                 ];
               cause = Some "React 18 strict mode mounts Editor twice; the second EditorJS instance starts before the holder div is in the DOM.";
               suspect = None;
               ticket = Some "TAX-129";
               notes = [];
             };
             {
               id = "TAXONOMY-3Z";
               title = "StripeInvalidRequestError: No such subscription: 'sub_1OdTest42'; a similar object exists in test mode, but a live mode key was used";
               culprit = "app/(dashboard)/dashboard/billing/page.tsx in BillingPage";
               level = Error;
               status = Unresolved;
               priority = Medium;
               assignee = None;
               events = 58;
               users = 21;
               first_seen = "2026-11-17T17:31:00Z";
               last_seen = "2026-11-18T08:52:10Z";
               release = "taxonomy@1.3.2";
               request = "GET https://taxonomy.dev/dashboard/billing";
               frames =
                 [
                   {
                     (frame "app/(dashboard)/dashboard/billing/page.tsx" "BillingPage" 37 51 "    const stripePlan = await stripe.subscriptions.retrieve(") with
                     before = [ "  let isCanceled = false"; "  if (subscriptionPlan.isPro && subscriptionPlan.stripeSubscriptionId) {" ];
                     after = [ "      subscriptionPlan.stripeSubscriptionId"; "    )" ];
                   };
                   frame "node_modules/stripe/cjs/RequestSender.js" "IncomingMessage.<anonymous>" 112 23 "throw StripeError.generate(jsonResponse.error)";
                 ];
               tags =
                 [
                   ("environment", [ ("production", 58) ]);
                   ("release", [ ("taxonomy@1.3.2", 58) ]);
                   ("url", [ ("https://taxonomy.dev/dashboard/billing", 58) ]);
                   browsers 58;
                 ];
               cause = None;
               suspect = Some redirect;
               ticket = Some "TAX-138";
               notes = [];
             };
             {
               id = "TAXONOMY-3P";
               title = "Error: Missing template id";
               culprit = "lib/auth.ts in Object.sendVerificationRequest";
               level = Error;
               status = Unresolved;
               priority = Medium;
               assignee = None;
               events = 31;
               users = 29;
               first_seen = "2026-11-16T09:10:00Z";
               last_seen = "2026-11-18T07:02:44Z";
               release = "taxonomy@1.4.0-rc1";
               request = "POST https://taxonomy-git-feat-editor-autosave.vercel.app/api/auth/signin/email";
               frames =
                 [
                   frame "node_modules/next-auth/core/lib/email/signin.js" "email" 41 19
                     "await provider.sendVerificationRequest({ identifier, token, expires, url, provider, theme })";
                   {
                     (frame "lib/auth.ts" "Object.sendVerificationRequest" 45 11 "          throw new Error(\"Missing template id\")") with
                     before = [ "          : env.POSTMARK_ACTIVATION_TEMPLATE"; "        if (!templateId) {" ];
                     after = [ "        }"; "" ];
                   };
                 ];
               tags =
                 [
                   ("environment", [ ("preview", 31) ]);
                   ("release", [ ("taxonomy@1.4.0-rc1", 31) ]);
                   ("url", [ ("https://taxonomy-git-feat-editor-autosave.vercel.app/api/auth/signin/email", 31) ]);
                   browsers 31;
                 ];
               cause = Some "POSTMARK_SIGN_IN_TEMPLATE is not set in preview deployments, so sendVerificationRequest has no template id.";
               suspect = None;
               ticket = Some "TAX-133";
               notes = [];
             };
             {
               id = "TAXONOMY-2M";
               title = "ZodError: heading: Required";
               culprit = "app/api/og/route.tsx in GET";
               level = Warning;
               status = Ignored;
               priority = Low;
               assignee = None;
               events = 12;
               users = 9;
               first_seen = "2026-11-12T08:00:00Z";
               last_seen = "2026-11-17T21:14:00Z";
               release = "taxonomy@1.3.1";
               request = "GET https://taxonomy.dev/api/og";
               frames =
                 [
                   {
                     (frame "app/api/og/route.tsx" "GET" 21 34 "    const values = ogImageSchema.parse(Object.fromEntries(url.searchParams))") with
                     before = [ ""; "    const url = new URL(req.url)" ];
                     after = [ "    const heading ="; "      values.heading.length > 140" ];
                   };
                 ];
               tags =
                 [
                   ("environment", [ ("production", 12) ]);
                   ("release", [ ("taxonomy@1.3.2", 7); ("taxonomy@1.3.1", 5) ]);
                   ("url", [ ("https://taxonomy.dev/api/og", 12) ]);
                   browsers 12;
                 ];
               cause = None;
               suspect = None;
               ticket = Some "TAX-137";
               notes = [ { author = "Lena"; time = "2026-11-13T09:30:00Z"; text = "Crawlers calling /api/og without a heading. Ignoring until it escalates." } ];
             };
           ];
         releases =
           [
             {
               version = "taxonomy@1.4.0-rc2";
               created = "2026-11-18T08:38:00Z";
               released = None;
               commits = [ stripe; renamed ];
               deploys = [ { environment = "preview"; started = "2026-11-18T08:33:00Z"; finished = "2026-11-18T08:37:40Z" } ];
             };
             {
               version = "taxonomy@1.4.0-rc1";
               created = "2026-11-16T08:55:00Z";
               released = None;
               commits =
                 [
                   {
                     sha = "8b1f6d3e0a9c4b72e5d8f1a03c6b9e2d7f40a5c1";
                     message = "Billing page with the renewal date (#80)";
                     author = "Misha";
                     date = "2026-11-15T17:40:00Z";
                   };
                 ];
               deploys = [ { environment = "preview"; started = "2026-11-16T08:50:00Z"; finished = "2026-11-16T08:54:30Z" } ];
             };
             {
               version = "taxonomy@1.3.2";
               created = "2026-11-17T17:10:00Z";
               released = Some "2026-11-17T17:20:00Z";
               commits = [ redirect ];
               deploys = [ { environment = "production"; started = "2026-11-17T17:16:00Z"; finished = "2026-11-17T17:20:00Z" } ];
             };
             {
               version = "taxonomy@1.3.1";
               created = "2026-11-10T12:00:00Z";
               released = Some "2026-11-10T12:09:00Z";
               commits =
                 [
                   {
                     sha = "f04a2c7e9d1b5e38a6c0f2d74b9e1a5c3d8f6b20";
                     message = "Editor: lazy-load Editor.js tools (#78)";
                     author = "Misha";
                     date = "2026-11-10T10:30:00Z";
                   };
                 ];
               deploys = [ { environment = "production"; started = "2026-11-10T12:05:00Z"; finished = "2026-11-10T12:09:00Z" } ];
             };
             {
               version = "taxonomy@1.3.0";
               created = "2026-11-02T10:00:00Z";
               released = Some "2026-11-02T10:12:00Z";
               commits =
                 [
                   {
                     sha = "2c7e1b9f5a3d0e84c6b2f9a1d7e3c05b8a4f6d12";
                     message = "Dark mode with next-themes (#71)";
                     author = "Lena";
                     date = "2026-11-01T16:20:00Z";
                   };
                 ];
               deploys = [ { environment = "production"; started = "2026-11-02T10:08:00Z"; finished = "2026-11-02T10:12:00Z" } ];
             };
           ];
       });
    notion =
      {
        World.Notion.pages =
          [
            ("N1", "Release 1.4 checklist", "Anya", "yesterday", "Freeze Thursday 18:00. Run prisma migrate deploy only after a green Vercel build. Go/no-go today 17:30. Release owner: Igor.");
            ("N2", "Editor UX research", "Lena", "3 days ago", "7 of 10 writers lost a draft at least once. Hypothesis: autosave every 10 seconds (TAX-128).");
            ("N3", "Prod on-call rota", "Igor", "a week ago", "Week 47: Igor, week 48: Misha.");
            ("N4", "Postmortem draft: posts API 500s", "Igor", "today", "08:40 migration renamed posts.authorId to author_id; the production build failed, so the old Prisma client kept querying authorId.");
          ];
      };
    linear =
      {
        World.Linear.issues =
          [
            ("UI-12", "Dialog: focus ring invisible in dark mode", "In Progress", "Lena", "Medium", "Release 1.4", "TAX-136", "components/ui/dialog.tsx uses ring-offset-background, which blends into the dark background.");
            ("UI-13", "ModeToggle: Light, Dark and System items", "Done", "Misha", "High", "Release 1.4", "TAX-136", "components/mode-toggle.tsx renders DropdownMenu from components/ui/dropdown-menu.tsx.");
            ("UI-14", "Quiet Saved toast after autosave", "In Review", "Misha", "Medium", "Release 1.4", "TAX-128", "components/ui/use-toast.ts instead of the \"Your post has been saved.\" toast on every save.");
            ("UI-15", "Posts list skeleton while /api/posts recovers", "To Do", "Misha", "Urgent", "Release 1.4", "TAX-131", "components/card-skeleton.tsx in app/(dashboard)/dashboard/loading.tsx instead of an empty list.");
            ("UI-16", "Billing: Upgrade stays disabled while redirecting", "In Review", "Misha", "Urgent", "Release 1.4", "TAX-138", "Set isLoading to true, not !isLoading, in components/billing-form.tsx.");
            ("UI-17", "EmptyPlaceholder illustration in dark mode", "Backlog", "Lena", "Medium", "Release 1.5", "TAX-140", "components/empty-placeholder.tsx icon circle is too bright on the dark dashboard.");
            ("UI-18", "OG template: dark gradient for blog posts", "Backlog", "Lena", "Low", "Release 1.5", "TAX-137", "app/api/og/route.tsx paints #fff on the dark gradient when mode=dark.");
            ("UI-19", "Smoke test of the 1.4 preview", "To Do", "Oleg", "High", "Release 1.4", "TAX-138", "Run the Airtable checklist on the preview, especially Upgrade clicked twice.");
          ];
      };
    asana =
      {
        World.Asana.projects = [ ("1301", "Launch 1.4"); ("1302", "Taxonomy PRO: marketing") ];
        tasks =
          [
            ("9901", "\"What's new in 1.4\" blog post", "In Progress", "Anya", "2026-11-19", "1301", "A content/blog post: autosave, the billing page, the dark mode toggle.");
            ("9902", "Pricing page screenshots in dark mode", "To Do", "Lena", "2026-11-19", "1301", "app/(marketing)/pricing, after TAX-136 lands.");
            ("9903", "Email Free users about autosave", "To Do", "Anya", "2026-11-21", "1301", "Only once editor-autosave is at 100% (TAX-128).");
            ("9904", "PRO launch coupon", "Done", "Anya", "2026-11-17", "1302", "Stripe coupon PRO1-4: 30% off the first month, monthly plan only.");
            ("9905", "Support macro: refund a double PRO subscription", "In Progress", "Oleg", "2026-11-20", "1301", "Script in Confluence, bug TAX-138.");
            ("9906", "Docs: Contentlayer guide for the editor", "In Progress", "Anya", "2026-11-20", "1301", "TAX-135, content/docs.");
            ("9907", "Post the 1.4 changelog on Discord", "To Do", "Anya", "2026-11-20", "1302", "After the go/no-go.");
            ("9908", "Case study with three PRO customers", "To Do", "Anya", "2026-11-25", "1302", "Northwind Notes, Lumen Docs, Paperplane Blog.");
          ];
      };
    trello =
      {
        World.Trello.board = "Taxonomy: release 1.4 checklist";
        lists = [ ("L1", "To Do"); ("L2", "In Progress"); ("L3", "Done") ];
        cards =
          [
            ("c1", "L1", "Freeze the release/1.4 branch (Thu 18:00)", "Igor", "2026-11-19", [ "Release" ]);
            ("c2", "L2", "1.4 regression on the preview", "Oleg", "2026-11-19", [ "QA" ]);
            ("c3", "L1", "Fix TAX-131 before the freeze", "Igor", "2026-11-19", [ "Blocker" ]);
            ("c4", "L1", "Add STRIPE_PRO_PRICE_ID to Vercel production", "Igor", "2026-11-18", [ "Blocker" ]);
            ("c5", "L2", "Release notes 1.4 in Confluence", "Anya", "2026-11-20", [ "Docs" ]);
            ("c6", "L1", "Release 1.4 go/no-go (17:30)", "Anya", "2026-11-18", [ "Release" ]);
            ("c7", "L3", "Migrations only after a green build (retro action item)", "Igor", "2026-11-14", [ "Process" ]);
            ("c8", "L3", "Dark dashboard mockups approved", "Lena", "2026-11-16", [ "Design" ]);
            ("c9", "L2", "Editor e2e on every PR", "Oleg", "2026-11-19", [ "QA" ]);
          ];
      };
    confluence =
      {
        World.Confluence.spaces = [ ("TAX", "Taxonomy"); ("SUP", "Support") ];
        pages =
          [
            ("101", "TAX", "Release notes 1.4", "Anya", "2026-11-17", "Editor autosave (TAX-128). Billing page with the renewal date (TAX-121). Dark mode toggle in the header (TAX-136). Stripe API 2023-10-16 (TAX-124). Fixed the Editor.js double mount (TAX-129).");
            ( "102",
              "TAX",
              "Stripe billing: checkout, portal and webhooks",
              "Igor",
              "2026-11-12",
              "BillingForm → GET /api/users/stripe → Stripe Checkout or the billing portal → POST /api/webhooks/stripe. checkout.session.completed stores the subscription on users; invoice.payment_succeeded moves stripe_current_period_end. lib/subscription.ts treats the plan as PRO for a day after the period ends." );
            ("103", "TAX", "Editor 1.4: requirements", "Lena", "2026-11-15", "Autosave every 10 seconds, a quiet Saved toast, no lost first block (TAX-129). 7 of 10 writers lost a draft at least once.");
            ("104", "TAX", "Release 1.4 test plan", "Oleg", "2026-11-17", "Regression on the preview Thursday before the freeze. Blockers: TAX-131 (posts API) and TAX-138 (double PRO). Cases are in Airtable \"1.4 test cases\".");
            ( "105",
              "TAX",
              "Postmortem: posts API 500s after the author_id migration",
              "Igor",
              "2026-11-18",
              "08:40 Deploy prod ran prisma migrate deploy, then vercel build failed on STRIPE_PRO_PRICE_ID. Production kept the 1.3.2 Prisma client, which queries posts.authorId in app/api/posts/route.ts:23. 1240 events in Sentry (TAXONOMY-4F)." );
            ("106", "SUP", "Support macro: double PRO subscription", "Oleg", "2026-11-16", "Apologize, cancel the second subscription in Stripe and refund it. Bug TAX-138 is fixed in 1.4.");
            ("107", "TAX", "Auth: magic links and GitHub", "Igor", "2026-11-10", "lib/auth.ts: GitHubProvider and EmailProvider through Postmark, JWT sessions; middleware.ts guards /dashboard and /editor. Previews need POSTMARK_SIGN_IN_TEMPLATE (TAX-133).");
          ];
      };
    figma =
      {
        World.Figma.files =
          [
            ( "fTX14d",
              "Taxonomy — Dashboard 1.4",
              "2026-11-17T16:40",
              "Lena",
              [
                ("0:1", "Screens", [ "Posts"; "Empty state"; "Editor"; "Billing"; "Settings"; "Dark mode: posts"; "Dark mode: editor" ]);
                ("0:2", "Components", [ "ModeToggle"; "Button"; "Card"; "Toast" ]);
              ] );
            ("fTXbil", "Taxonomy — Billing and PRO", "2026-11-12T11:05", "Lena", [ ("0:1", "Billing", [ "Free plan"; "PRO plan"; "Upgrade redirect"; "Canceled subscription" ]) ]);
            ("fTXui0", "Taxonomy — components/ui", "2026-11-03T09:30", "Lena", [ ("0:1", "Tokens", [ "Colors"; "Typography"; "Radius" ]); ("0:2", "Components", [ "Dialog"; "DropdownMenu"; "Skeleton" ]) ]);
          ];
        comments =
          [
            ("1", "fTX14d", "Anya", "Is the toggle discoverable in the header, or should it live in the user menu?", "Dark mode: posts", "2026-11-17T10:20", `Resolved);
            ("2", "fTX14d", "Lena", "Kept it in the header next to the avatar, see TAX-136", "Dark mode: posts", "2026-11-17T10:44", `Open);
            ("3", "fTX14d", "Misha", "prose-invert makes the code blocks in the dark editor too dark, can we lift them a step?", "Dark mode: editor", "2026-11-17T12:10", `Open);
            ("4", "fTX14d", "Oleg", "What does the dashboard show before the first post? TAX-140", "Empty state", "2026-11-17T15:02", `Open);
            ("5", "fTX14d", "Misha", "Autosave indicator: next to the Draft label or a toast?", "Editor", "2026-11-17T15:30", `Open);
            ("6", "fTXbil", "Igor", "Upgrade redirects to Stripe Checkout, so the button needs a loading state that stays on", "Upgrade redirect", "2026-11-11T14:30", `Open);
            ("7", "fTXbil", "Oleg", "No state for a canceled subscription that is active until the period end", "Canceled subscription", "2026-11-12T09:15", `Resolved);
            ("8", "fTXbil", "Lena", "Drew the canceled state, Igor, take a look", "Canceled subscription", "2026-11-12T11:05", `Open);
          ];
      };
    gdrive =
      {
        World.Gdrive.files =
          [
            ( "d1",
              "Taxonomy — signup funnel (November)",
              "application/vnd.google-apps.spreadsheet",
              "Anya",
              "2026-11-17T18:20",
              "Step,Users,Conversion\nVisited /,18400,100%\nOpened /register,4200,23%\nSigned in,3100,17%\nCreated first post,1240,7%\nUpgraded to PRO,96,0.5%" );
            ("d2", "Release 1.4 rollout plan", "application/vnd.google-apps.document", "Anya", "2026-11-17T12:00", "Thu 18:00: freeze. Fri 10:00: editor-autosave to 50%, 12:00: 100% if Sentry shows no new errors. Migrations run only after a green Vercel build.");
            ("d3", "Stripe: PRO plan pricing", "application/vnd.google-apps.spreadsheet", "Igor", "2026-11-10T15:45", "Plan,Price,Stripe price\nFree,$0 (3 posts),—\nPRO monthly,$10,price_1OPro14Monthly\nPRO yearly,$96,price_1OPro14Yearly");
            ("d4", "Research: why writers lose drafts", "application/vnd.google-apps.document", "Lena", "2026-11-14T11:30", "10 interviews. 7 lost a draft: they closed the tab before pressing Save. Recommendation: autosave every 10 seconds (TAX-128).");
            ("d5", "TAX-131: posts API logs", "text/plain", "Oleg", "2026-11-18T09:10", "PrismaClientKnownRequestError P2022: The column `posts.authorId` does not exist in the current database.\n  at GET (app/api/posts/route.ts:23:33)\n1240 failed requests since 08:45");
            ("d6", "Sprint 21 retro: summary", "application/vnd.google-apps.document", "Anya", "2026-11-14T17:00", "Went well: the billing page shipped early, docs build fast. Slowed us down: Prisma migrations surprised prod twice, Stripe test and live keys mixed up. Action items: migrations only after a green build, editor e2e on every PR.");
            ("d7", "Taxonomy — 1.5 roadmap", "application/vnd.google-apps.document", "Anya", "2026-11-16T10:00", "Dark OG images (TAX-137), the empty dashboard call to action (TAX-140), team workspaces.");
          ];
      };
    gmail =
      {
        World.Gmail.address = "you@taxonomy.dev";
        emails =
          [
            ("m1", "Vercel <notifications@vercel.com>", "you@taxonomy.dev", "Failed production deployment on taxonomy", "2026-11-18 08:44", "dpl_9Kx2mT failed: Invalid environment variables: STRIPE_PRO_PRICE_ID Required.", [ "INBOX"; "UNREAD" ]);
            ("m2", "Stripe <support@stripe.com>", "you@taxonomy.dev", "Your live mode PRO price is active", "2026-11-14 16:30", "price_1OPro14Monthly is active in live mode. Test mode subscriptions do not exist in live mode.", [ "INBOX" ]);
            ("m3", "Sentry <noreply@sentry.io>", "you@taxonomy.dev", "taxonomy: 3 new issues this week", "2026-11-18 07:00", "StripeInvalidRequestError in BillingPage: 58 events; Editor.js holder missing: 214; Missing template id: 31.", [ "INBOX"; "UNREAD" ]);
            ("m4", "Anya <anya@taxonomy.dev>", "team@taxonomy.dev", "1.4 rollout plan", "2026-11-17 12:05", "Team, the plan is in Google Drive, \"Release 1.4 rollout plan\". Go/no-go today at 17:30, we decide on TAX-131 and TAX-138.", [ "INBOX" ]);
            ("m5", "Maya Chen <maya@northwindnotes.io>", "you@taxonomy.dev", "Charged twice for PRO", "2026-11-17 19:40", "We clicked Upgrade twice and now have two PRO subscriptions on our card. Can you refund one?", [ "INBOX"; "UNREAD" ]);
            ("m6", "Figma <comments@figma.com>", "you@taxonomy.dev", "Oleg commented on \"Taxonomy — Dashboard 1.4\"", "2026-11-17 15:02", "\"What does the dashboard show before the first post? TAX-140\" on the frame \"Empty state\".", [ "INBOX" ]);
            ("m7", "Oleg <oleg@taxonomy.dev>", "team@taxonomy.dev", "1.4 regression: two blockers", "2026-11-18 09:30", "Failed cases: the posts list on the dashboard (TAX-131) and Upgrade clicked twice (TAX-138). Everything else is green.", [ "INBOX"; "UNREAD" ]);
            ("m8", "Zoom <no-reply@zoom.us>", "you@taxonomy.dev", "\"Editor UX review\" recording is ready", "2026-11-17 13:10", "The meeting recording and transcript are available in the Zoom cloud.", [ "INBOX" ]);
          ];
      };
    zoom =
      {
        World.Zoom.meetings =
          [
            (86410021, "Taxonomy standup", "2026-11-18T10:00", 15, "Anya", "Who is doing what, release 1.4 blockers.");
            (86410022, "1.5 grooming", "2026-11-18T15:00", 30, "Anya", "Dark OG images (TAX-137), the empty dashboard call to action (TAX-140).");
            (86410023, "Release 1.4 go/no-go", "2026-11-18T17:30", 30, "Anya", "Status of TAX-131 and TAX-138, the failed production build, the rollout plan.");
            (86410024, "Stripe live mode review", "2026-11-19T11:00", 45, "Igor", "Test and live keys, webhook secret rotation, STRIPE_PRO_PRICE_ID.");
            (86410025, "Editor demo for PRO customers", "2026-11-20T14:00", 60, "Lena", "Show autosave and dark mode to Northwind Notes and Lumen Docs.");
          ];
        recordings =
          [
            (86410011, "Editor UX review", "2026-11-17T12:00", 52, "Autosave every 10 seconds with a quiet toast. Lena will draw the dark editor toolbar.");
            (86410012, "Taxonomy standup", "2026-11-17T10:00", 14, "Dark OG images (TAX-137) likely move to 1.5. Igor takes the author_id migration first thing.");
            (86410009, "Sprint 21 retro", "2026-11-14T16:00", 58, "Prisma migrations surprised prod twice: run them only after a green build. Editor e2e on every PR.");
          ];
      };
    discord =
      {
        World.Discord.server = "Taxonomy community";
        members = 2210;
        channels = [ ("1001", "announcements", "Taxonomy news"); ("1002", "bugs", "Found a bug? Post here"); ("1003", "ideas", "What Taxonomy is missing") ];
        messages =
          [
            ( "1001",
              [
                ("m11", "Anya (Taxonomy)", "1.4 ships on Friday: editor autosave, a billing page and a dark mode toggle 🎉", "2026-11-17T12:00");
                ("m12", "Anya (Taxonomy)", "Code PRO1-4: 30% off your first PRO month", "2026-11-17T12:05");
              ] );
            ( "1002",
              [
                ("m21", "sam_writes", "My posts list on /dashboard is empty this morning 😩", "2026-11-18T09:01");
                ("m22", "devon_k", "The editor ate my first paragraph when I opened an old post", "2026-11-18T09:20");
                ("m23", "Oleg (Taxonomy)", "Thanks! Both are known: TAX-131 and TAX-129, fixing them for 1.4", "2026-11-18T09:30");
                ("m24", "rita.p", "I clicked Upgrade twice and got charged twice for PRO", "2026-11-18T10:32");
                ("m25", "Oleg (Taxonomy)", "Sorry! Write to support and we'll refund the second subscription", "2026-11-18T10:40");
              ] );
            ( "1003",
              [
                ("m31", "sam_writes", "Autosave please, I keep losing drafts", "2026-11-16T20:14");
                ("m32", "kenji", "Dark OG images for dark-themed blogs", "2026-11-16T21:02");
                ("m33", "Lena (Taxonomy)", "Autosave lands in 1.4, dark OG images are planned for 1.5 👀", "2026-11-17T10:00");
              ] );
          ];
      };
    telegram =
      {
        World.Telegram.chats = [ (-1001, "Taxonomy: release 1.4", "group", 3); (-1002, "Taxonomy PRO customers", "group", 5); (5001, "Lena", "private", 1) ];
        messages =
          [
            ( -1001,
              [
                (1, "Igor", "Reproduced TAX-131: prod queries posts.authorId, the column is author_id now. Fix by noon", "10:20");
                (2, "Misha", "Autosave preview dpl_8Jw1lS works in my two browsers", "11:05");
                (3, "Oleg", "TAX-138 still reproduces on the preview, we don't ship without it", "12:30");
                (4, "Anya", "Ok, we decide on TAX-138 at the 17:30 go/no-go", "12:34");
              ] );
            ( -1002,
              [
                (1, "Maya (Northwind Notes)", "Our team can't see any posts on the dashboard since this morning", "09:05");
                (2, "Anya", "Known issue, the fix rolls out within the hour", "09:12");
                (3, "Leo (Lumen Docs)", "Will autosave come to PRO first?", "11:40");
                (4, "Anya", "Everyone gets it on Friday, PRO and Free", "11:52");
                (5, "Maya (Northwind Notes)", "Also, we were charged twice for PRO", "12:10");
              ] );
            (5001, [ (1, "Lena", "Updated the dark editor screens in Figma, take a look before the freeze", "11:05"); (2, "Lena", "And the empty state for TAX-140", "11:07") ]);
          ];
      };
    hubspot =
      {
        World.Hubspot.companies =
          [
            ("501", "Northwind Notes", "San Francisco", "Maya Chen", "Customer");
            ("502", "Lumen Docs", "Berlin", "Leo Hart", "Customer");
            ("503", "Paperplane Blog", "London", "Priya Nair", "Customer");
            ("504", "Atlas Handbook", "Toronto", "Sam Okafor", "Lead");
            ("505", "Quill Studio", "Lisbon", "Ines Costa", "Opportunity");
            ("506", "Brightline Wiki", "Austin", "Dana Wu", "Customer");
          ];
        deals =
          [
            ("901", "Northwind Notes: PRO for 25 writers", "Contract sent", 3000, "501", "Anya", "2026-11-25");
            ("902", "Lumen Docs: PRO yearly", "Negotiation", 2400, "502", "Anya", "2026-11-28");
            ("903", "Paperplane Blog: PRO upgrade", "Closed won", 1200, "503", "Igor", "2026-11-14");
            ("904", "Atlas Handbook: team trial", "Qualification", 4800, "504", "Anya", "2026-12-05");
            ("905", "Brightline Wiki: renewal", "Contract sent", 1800, "506", "Anya", "2026-11-30");
            ("906", "Quill Studio: dark mode pilot", "Negotiation", 600, "505", "Lena", "2026-12-01");
            ("907", "Lumen Docs: custom domain", "Closed lost", 900, "502", "Anya", "2026-11-10");
          ];
      };
    zendesk =
      {
        World.Zendesk.tickets =
          [
            (4101, "Posts list is empty", "Open", "Urgent", "Maya Chen", "Oleg", "2026-11-18T09:04", "TAX-131", "Since this morning /dashboard shows no posts and the page says Something went wrong.");
            (4102, "The editor lost my first paragraph", "Open", "High", "Devon King", "Misha", "2026-11-18T09:22", "TAX-129", "I opened an old post and the first block was empty until I reloaded the page.");
            (4103, "Charged twice for PRO", "Pending", "Urgent", "Rita Patel", "Igor", "2026-11-18T10:35", "TAX-138", "I clicked Upgrade to PRO twice and see two $10 charges.");
            (4104, "Is there autosave?", "Solved", "Low", "Sam Lee", "Anya", "2026-11-16T14:20", "TAX-128", "I keep losing drafts when I close the tab.");
            (4105, "The sign-in email never arrives", "New", "Normal", "Kenji Sato", "Igor", "2026-11-17T19:05", "TAX-133", "I enter my email on /login and nothing comes, GitHub sign-in works.");
            (4106, "Coupon PRO1-4 doesn't apply", "Open", "Normal", "Ana Ruiz", "Oleg", "2026-11-18T08:30", "", "Stripe Checkout says the coupon is invalid on the yearly plan.");
            (4107, "Dark mode resets to light on reload", "New", "High", "Tom Becker", "Lena", "2026-11-18T07:50", "TAX-136", "The page flashes light and stays light until I pick Dark again.");
            (4108, "How do I cancel PRO?", "Solved", "Normal", "Lina Park", "Oleg", "2026-11-15T21:10", "", "I can't find where to manage the subscription.");
          ];
        comments =
          [
            (4101, [ ("Oleg", "Thanks, we reproduced it. A fix rolls out within the hour.") ]);
            (4103, [ ("Igor", "We'll cancel and refund the second subscription within 3 days."); ("Rita Patel", "Waiting, thanks.") ]);
            (4104, [ ("Anya", "Autosave arrives on Friday in 1.4!") ]);
            (4106, [ ("Oleg", "PRO1-4 works on the monthly plan only, please switch the plan in Checkout.") ]);
          ];
      };
    intercom =
      {
        World.Intercom.contacts =
          [
            ("u1", "Maya Chen", "maya@northwindnotes.io", "San Francisco", 64);
            ("u2", "Devon King", "devon@lumendocs.dev", "Berlin", 41);
            ("u3", "Rita Patel", "rita@paperplane.blog", "London", 7);
            ("u4", "Sam Lee", "sam.lee@inbox.example", "Toronto", 12);
            ("u5", "Kenji Sato", "kenji@quill.studio", "Lisbon", 3);
            ("u6", "Tom Becker", "tom@brightline.wiki", "Austin", 0);
          ];
        conversations =
          [
            ("215", "u1", "Posts list empty", "open", "2026-11-18T09:50", [ ("Maya Chen", "The dashboard shows no posts", "09:41"); ("Oleg", "It's a known bug, TAX-131, the fix rolls out within the hour", "09:50") ]);
            ("216", "u3", "Double PRO charge", "open", "2026-11-18T10:40", [ ("Rita Patel", "Charged $10 twice", "10:32"); ("Igor", "We'll refund the second subscription within 3 days", "10:40") ]);
            ("217", "u2", "Editor lost a paragraph", "snoozed", "2026-11-18T10:05", [ ("Devon King", "The first block of my post disappeared", "09:58"); ("Misha", "The fix is in 1.4, we'll follow up after the release", "10:05") ]);
            ("218", "u4", "Is there autosave?", "closed", "2026-11-16T14:30", [ ("Sam Lee", "Do drafts save themselves?", "14:20"); ("Anya", "From version 1.4 on Friday", "14:30") ]);
            ("219", "u5", "No sign-in email", "open", "2026-11-17T19:05", [ ("Kenji Sato", "The magic link email never arrives", "19:05") ]);
            ("220", "u6", "Dark mode resets", "open", "2026-11-18T07:55", [ ("Tom Becker", "Dark mode goes back to light on reload", "07:50"); ("Lena", "Pick System in the toggle for now, the fix is in 1.4", "07:55") ]);
          ];
      };
    airtable =
      {
        World.Airtable.base = "Taxonomy: release 1.4";
        tables = [ ("tblTests", "1.4 test cases", [ "Case"; "Issue"; "Area"; "Status"; "Tester" ]); ("tblCustomers", "PRO customers", [ "Customer"; "City"; "Status"; "Owner"; "Renewal" ]) ];
        records =
          [
            ("tblTests", "rec01", [ "Upgrade to PRO: happy path"; "TAX-121"; "Billing"; "Passed"; "Oleg" ]);
            ("tblTests", "rec02", [ "Billing portal: cancel at period end"; "TAX-121"; "Billing"; "Passed"; "Oleg" ]);
            ("tblTests", "rec03", [ "Upgrade clicked twice creates one subscription"; "TAX-138"; "Billing"; "Failed"; "Oleg" ]);
            ("tblTests", "rec04", [ "Dashboard lists posts"; "TAX-131"; "Posts API"; "Failed"; "Oleg" ]);
            ("tblTests", "rec05", [ "Editor keeps the first block"; "TAX-129"; "Editor"; "Blocked"; "Misha" ]);
            ("tblTests", "rec06", [ "Autosave every 10 seconds"; "TAX-128"; "Editor"; "In Progress"; "Oleg" ]);
            ("tblTests", "rec07", [ "Login redirect keeps ?from="; "TAX-134"; "Auth"; "Passed"; "Oleg" ]);
            ("tblCustomers", "rec11", [ "Northwind Notes"; "San Francisco"; "Contract"; "Anya"; "2026-11-25" ]);
            ("tblCustomers", "rec12", [ "Lumen Docs"; "Berlin"; "Negotiation"; "Anya"; "2026-11-28" ]);
            ("tblCustomers", "rec13", [ "Paperplane Blog"; "London"; "Live"; "Igor"; "2026-11-20" ]);
            ("tblCustomers", "rec14", [ "Atlas Handbook"; "Toronto"; "Qualification"; "Anya"; "2026-12-05" ]);
            ("tblCustomers", "rec15", [ "Quill Studio"; "Lisbon"; "Waiting for dark mode"; "Lena"; "2026-12-01" ]);
          ];
      };
    gitlab =
      {
        World.Gitlab.repository = "taxonomy-team/infra";
        merge_requests =
          [
            (31, "Terraform: STRIPE_PRO_PRICE_ID in the Vercel production env", "Igor", "opened", "infra/stripe-price-env", "TAX-124");
            (30, "Helm: pgbouncer pool size 40 for Prisma", "Igor", "merged", "infra/pgbouncer-pool", "TAX-131");
            (29, "Datadog monitor: 5xx on /api/posts", "Oleg", "merged", "infra/posts-5xx-monitor", "TAX-131");
            (28, "Postmark templates in preview environments", "Misha", "opened", "infra/postmark-preview", "TAX-133");
            (27, "Cloudflare cache rule for /api/og", "Lena", "opened", "infra/og-cache", "TAX-137");
            (26, "Run prisma migrate deploy after vercel build", "Igor", "opened", "infra/migrate-after-build", "TAX-131");
          ];
        pipelines =
          [
            (5214, "infra/migrate-after-build", "running", "plan", 80, "Igor", "09:40");
            (5213, "infra/stripe-price-env", "failed", "apply-production", 130, "Igor", "09:31");
            (5212, "infra/postmark-preview", "success", "plan", 95, "Misha", "09:18");
            (5211, "infra/og-cache", "success", "plan", 70, "Lena", "09:05");
            (5210, "main", "success", "apply-production", 210, "Igor", "08:30");
            (5209, "infra/posts-5xx-monitor", "success", "apply-production", 120, "Oleg", "08:20");
            (5208, "infra/pgbouncer-pool", "success", "apply-production", 180, "Igor", "yesterday 19:02");
            (5207, "main", "canceled", "apply-production", 41, "Igor", "yesterday 18:40");
          ];
      };
    vercel =
      {
        World.Vercel.repository = "github.com/taxonomy-team/taxonomy";
        deployments =
          [
            ("dpl_7Hv0kR", "taxonomy", "BUILDING", "preview", "fix/billing-double-upgrade", "Billing: keep Upgrade disabled while redirecting (#93)", "Misha", "09:48");
            ("dpl_8Jw1lS", "taxonomy", "READY", "preview", "feat/editor-autosave", "Editor: autosave drafts every 10 seconds (#91)", "Misha", "09:31");
            ("dpl_6Gu9jQ", "taxonomy", "ERROR", "preview", "feat/dark-mode-toggle", "Dark mode toggle in the dashboard header (#90)", "Lena", "09:12");
            ("dpl_9Kx2mT", "taxonomy", "ERROR", "production", "main", "Release 1.4.0-rc2: Stripe API 2023-10-16 (#87)", "Igor", "08:43");
            ("dpl_5Ft8iP", "taxonomy", "READY", "production", "main", "Release 1.3.2: keep ?from= on the login redirect (#84)", "Igor", "yesterday 17:20");
            ("dpl_4Es7hN", "taxonomy-storybook", "READY", "production", "main", "components/ui: Dialog and DropdownMenu stories", "Lena", "yesterday 12:05");
            ("dpl_3Dr6gM", "taxonomy", "CANCELED", "preview", "docs/contentlayer-guide", "Docs: editor guide draft", "Anya", "yesterday 11:30");
          ];
        failures =
          [
            ( "dpl_9Kx2mT",
              [
                "> contentlayer build && next build";
                "Generated 11 documents in .contentlayer";
                "❌ Invalid environment variables: { STRIPE_PRO_PRICE_ID: [ 'Required' ] }";
                "Error: Invalid environment variables";
                "    at createEnv (env.mjs:4:20)";
                "Error: Command \"npm run build\" exited with 1";
              ] );
            ( "dpl_6Gu9jQ",
              [
                "> contentlayer build && next build";
                "Failed to compile.";
                "./components/mode-toggle.tsx:21:43";
                "Type error: Type '\"icon\"' is not assignable to type '\"default\" | \"sm\" | \"lg\" | null | undefined'.";
                "Error: Command \"npm run build\" exited with 1";
              ] );
          ];
      };
    datadog =
      (let errors = "sum:trace.next.request.errors{service:api,resource_name:get_/api/posts}.as_rate() / sum:trace.next.request.hits{service:api,resource_name:get_/api/posts}.as_rate() * 100" in
       let latency = "p95:prisma.query.duration{service:api,env:prod}" in
       let hits = "sum:trace.next.request.hits{service:api}.as_rate()" in
       let waiting = "max:pgbouncer.pools.cl_waiting{env:prod}" in
       let log time service status host message = { World.Datadog.time; service; status; host; message } in
       {
         World.Datadog.site = "https://app.datadoghq.com";
         start = "2026-11-18T08:00:00Z";
         monitors =
           [
             {
               id = 5101;
               name = "api: 5xx on /api/posts > 5%";
               kind = "metric alert";
               service = "api";
               query = "sum(last_5m):sum:trace.next.request.errors{service:api,resource_name:get_/api/posts}.as_count() / sum:trace.next.request.hits{service:api,resource_name:get_/api/posts}.as_count() > 0.05";
               message = "GET /api/posts is failing. Runbook: Notion \"Postmortem draft: posts API 500s\". @pagerduty-api";
               priority = 1;
               state = Alert;
               sound = Notifying;
               triggered = Some "2026-11-18T08:52:00Z";
             };
             {
               id = 5102;
               name = "api: Prisma P2022 errors";
               kind = "log alert";
               service = "api";
               query = "logs(\"service:api P2022\").index(\"*\").rollup(\"count\").last(\"5m\") > 20";
               message = "The Prisma client queries a column that does not exist. Check the last migration. @slack-incidents";
               priority = 2;
               state = Alert;
               sound = Notifying;
               triggered = Some "2026-11-18T08:53:00Z";
             };
             {
               id = 5106;
               name = "db: pgbouncer clients waiting > 30";
               kind = "metric alert";
               service = "db";
               query = "max(last_5m):max:pgbouncer.pools.cl_waiting{env:prod} > 30";
               message = "Clients queue for a connection. @pagerduty-db";
               priority = 2;
               state = Alert;
               sound = Notifying;
               triggered = Some "2026-11-18T09:02:00Z";
             };
             {
               id = 5103;
               name = "api: PATCH /api/posts/[postId] p95 > 1s";
               kind = "metric alert";
               service = "api";
               query = "percentile(last_10m):p95:trace.next.request.duration{resource_name:patch_/api/posts/_postid_} > 1";
               message = "Saving a post is slow. @slack-taxonomy-dev";
               priority = 3;
               state = Warn;
               sound = Notifying;
               triggered = Some "2026-11-18T09:10:00Z";
             };
             {
               id = 5104;
               name = "webhooks: Stripe signature failures";
               kind = "metric alert";
               service = "webhooks";
               query = "sum(last_15m):sum:stripe.webhook.signature_failed{env:prod}.as_count() > 5";
               message = "Stripe webhooks fail signature checks. @pagerduty-webhooks";
               priority = 2;
               state = Ok;
               sound = Notifying;
               triggered = Some "2026-11-17T20:15:00Z";
             };
             {
               id = 5105;
               name = "web: LCP p75 > 2.5s on /dashboard";
               kind = "rum alert";
               service = "web";
               query = "rum(\"@view.url_path:/dashboard\").rollup(\"pc75\", \"@view.largest_contentful_paint\").last(\"30m\") > 2500000000";
               message = "The dashboard paints slowly. @slack-design";
               priority = 3;
               state = Ok;
               sound = Muted;
               triggered = Some "2026-11-17T02:10:00Z";
             };
             {
               id = 5107;
               name = "billing: checkout sessions created";
               kind = "metric alert";
               service = "billing";
               query = "sum(last_1h):sum:stripe.checkout.session.created{env:prod}.as_count() < 1";
               message = "Nobody started a checkout for an hour.";
               priority = 4;
               state = No_data;
               sound = Notifying;
               triggered = None;
             };
           ];
         metrics =
           ( {
               words = [ "error"; "5xx" ];
               query = errors;
               name = "trace.next.request.errors";
               unit = "%";
               values = [ 0.3; 0.2; 0.3; 0.4; 0.3; 0.2; 0.3; 0.4; 0.3; 14.8; 38.2; 41.5; 40.9; 39.7; 42.3; 40.1; 37.8; 36.2; 35.9; 34.4; 33.8; 30.2; 28.7; 27.9 ];
             },
             [
               {
                 words = [ "latency"; "p95"; "prisma"; "duration" ];
                 query = latency;
                 name = "prisma.query.duration";
                 unit = "ms";
                 values = [ 38.; 41.; 40.; 42.; 39.; 44.; 43.; 40.; 45.; 180.; 640.; 910.; 1220.; 1310.; 1280.; 1190.; 1050.; 980.; 940.; 870.; 820.; 760.; 700.; 690. ];
               };
               {
                 words = [ "rps"; "hits"; "requests" ];
                 query = hits;
                 name = "trace.next.request.hits";
                 unit = "req/s";
                 values = [ 42.; 45.; 49.; 53.; 58.; 61.; 66.; 70.; 74.; 79.; 88.; 96.; 101.; 99.; 104.; 108.; 112.; 109.; 115.; 118.; 121.; 119.; 124.; 127. ];
               };
               {
                 words = [ "pgbouncer"; "waiting" ];
                 query = waiting;
                 name = "pgbouncer.pools.cl_waiting";
                 unit = "clients";
                 values = [ 0.; 0.; 1.; 0.; 0.; 1.; 0.; 2.; 1.; 9.; 21.; 30.; 34.; 38.; 37.; 36.; 36.; 35.; 34.; 33.; 33.; 32.; 31.; 31. ];
               };
             ] );
         logs =
           [
             log "2026-11-18T09:41:12Z" "api" "error" "vercel-fra1" "PrismaClientKnownRequestError P2022: The column `posts.authorId` does not exist in the current database. GET /api/posts";
             log "2026-11-18T09:40:03Z" "api" "error" "vercel-fra1" "PrismaClientKnownRequestError P2022 in verifyCurrentUserHasAccessToPost, PATCH /api/posts/clp8x2k0a0001";
             log "2026-11-18T09:38:40Z" "web" "warn" "vercel-edge" "Hydration mismatch in ThemeProvider: server light, client dark";
             log "2026-11-18T09:35:21Z" "webhooks" "info" "vercel-fra1" "POST /api/webhooks/stripe 200 invoice.payment_succeeded";
             log "2026-11-18T09:31:02Z" "db" "warn" "pgbouncer-0" "pgbouncer: 38 clients waiting, pool size 40";
             log "2026-11-18T09:20:44Z" "billing" "warn" "vercel-fra1" "Two active subscriptions for customer cus_PaperplaneRita (TAX-138)";
             log "2026-11-18T09:06:10Z" "api" "error" "vercel-fra1" "StripeInvalidRequestError: No such subscription: 'sub_1OdTest42' in BillingPage";
             log "2026-11-18T08:58:33Z" "api" "error" "vercel-fra1" "PrismaClientKnownRequestError P2022: The column `posts.authorId` does not exist in the current database. GET /api/posts";
             log "2026-11-18T08:44:05Z" "deploy" "error" "vercel-build" "dpl_9Kx2mT: Invalid environment variables: STRIPE_PRO_PRICE_ID Required";
             log "2026-11-18T08:41:00Z" "deploy" "info" "github-actions" "prisma migrate deploy: applied 20261118083500_posts_author_id_snake_case";
           ];
         dashboards =
           [
             {
               id = "tax-api-red";
               title = "Taxonomy API: requests, errors, latency";
               about = "The API routes of release 1.4";
               author = "Igor";
               modified = "2026-11-17T16:00:00Z";
               tiles =
                 [
                   { title = "Error rate on GET /api/posts"; query = errors };
                   { title = "Requests per second"; query = hits };
                   { title = "Prisma query p95"; query = latency };
                   { title = "pgbouncer clients waiting"; query = waiting };
                 ];
             };
             { id = "tax-db-pool"; title = "Postgres and pgbouncer"; about = "Connection pool health"; author = "Igor"; modified = "2026-11-10T11:00:00Z"; tiles = [ { title = "pgbouncer clients waiting"; query = waiting }; { title = "Prisma query p95"; query = latency } ] };
             { id = "tax-release"; title = "Release 1.4 rollout"; about = "What the go/no-go looks at"; author = "Anya"; modified = "2026-11-18T08:30:00Z"; tiles = [ { title = "Error rate on GET /api/posts"; query = errors }; { title = "Requests per second"; query = hits } ] };
           ];
       });
    pagerduty =
      {
        World.Pagerduty.you = "PUSER00";
        users =
          [
            { id = "PUSER00"; name = "You"; email = "you@taxonomy.dev"; role = "admin"; title = "Engineer"; team = "PTEAM01" };
            { id = "PUSER01"; name = "Anya"; email = "anya@taxonomy.dev"; role = "owner"; title = "Product manager"; team = "PTEAM03" };
            { id = "PUSER02"; name = "Igor"; email = "igor@taxonomy.dev"; role = "admin"; title = "Backend engineer"; team = "PTEAM01" };
            { id = "PUSER03"; name = "Lena"; email = "lena@taxonomy.dev"; role = "limited_user"; title = "Designer"; team = "PTEAM02" };
            { id = "PUSER04"; name = "Misha"; email = "misha@taxonomy.dev"; role = "user"; title = "Frontend engineer"; team = "PTEAM02" };
            { id = "PUSER05"; name = "Oleg"; email = "oleg@taxonomy.dev"; role = "user"; title = "QA engineer"; team = "PTEAM03" };
          ];
        teams =
          [
            { id = "PTEAM01"; name = "Backend"; about = "API routes, Prisma, Postgres and webhooks" };
            { id = "PTEAM02"; name = "Frontend"; about = "Dashboard, editor and marketing pages" };
            { id = "PTEAM03"; name = "Release"; about = "Release 1.4 go/no-go and QA" };
          ];
        policies =
          [
            {
              id = "PPOL001";
              name = "Taxonomy: backend";
              about = "Backend on-call, then frontend, then Anya";
              rules = [ { minutes = 15; targets = [ Rota "PSCHED1" ] }; { minutes = 15; targets = [ Rota "PSCHED2" ] }; { minutes = 30; targets = [ Person "PUSER01" ] } ];
            };
            {
              id = "PPOL002";
              name = "Taxonomy: frontend";
              about = "Frontend on-call, then backend, then Anya";
              rules = [ { minutes = 15; targets = [ Rota "PSCHED2" ] }; { minutes = 15; targets = [ Rota "PSCHED1" ] }; { minutes = 30; targets = [ Person "PUSER01" ] } ];
            };
            { id = "PPOL003"; name = "Taxonomy: release QA"; about = "QA during the 1.4 freeze"; rules = [ { minutes = 30; targets = [ Rota "PSCHED3" ] }; { minutes = 30; targets = [ Person "PUSER01" ] } ] };
          ];
        schedules =
          [
            { id = "PSCHED1"; name = "Taxonomy: backend"; about = "Weekly, hands off Monday 10:00"; zone = "Europe/Berlin"; turn = 7; since = "2026-11-16T09:00:00Z"; rota = [ "PUSER02"; "PUSER04"; "PUSER00" ]; handoff = "2026-11-23T09:00:00Z" };
            { id = "PSCHED2"; name = "Taxonomy: frontend"; about = "Weekly, hands off Monday 10:00"; zone = "Europe/Berlin"; turn = 7; since = "2026-11-16T09:00:00Z"; rota = [ "PUSER04"; "PUSER02"; "PUSER03" ]; handoff = "2026-11-23T09:00:00Z" };
            { id = "PSCHED3"; name = "Taxonomy: release QA"; about = "For the 1.4 freeze"; zone = "Europe/Berlin"; turn = 3; since = "2026-11-18T08:00:00Z"; rota = [ "PUSER05"; "PUSER01" ]; handoff = "2026-11-21T08:00:00Z" };
          ];
        services =
          [
            { id = "PSVCAPI"; name = "api"; about = "Next.js API routes: /api/posts, /api/users, /api/og"; policy = "PPOL001"; team = "PTEAM01" };
            { id = "PSVCDB0"; name = "db"; about = "Postgres and pgbouncer"; policy = "PPOL001"; team = "PTEAM01" };
            { id = "PSVCWEB"; name = "web"; about = "Dashboard, editor and marketing pages on Vercel"; policy = "PPOL002"; team = "PTEAM02" };
            { id = "PSVCBIL"; name = "billing"; about = "Stripe checkout and the billing page"; policy = "PPOL002"; team = "PTEAM02" };
            { id = "PSVCWHK"; name = "webhooks"; about = "Stripe webhooks"; policy = "PPOL001"; team = "PTEAM01" };
          ];
        incidents =
          [
            {
              id = "Q3TAX5B3";
              number = 418;
              title = "[Sentry] TAXONOMY-3Z StripeInvalidRequestError in BillingPage";
              service = "PSVCBIL";
              urgency = Low;
              status = Triggered;
              created = "2026-11-18T09:07:00Z";
              assignee = "PUSER04";
              priority = Some "P3";
              notes = [];
            };
            {
              id = "Q3TAX7D4";
              number = 417;
              title = "[Datadog] db: pgbouncer clients waiting > 30";
              service = "PSVCDB0";
              urgency = Low;
              status = Acknowledged "2026-11-18T09:04:00Z";
              created = "2026-11-18T09:02:00Z";
              assignee = "PUSER02";
              priority = Some "P3";
              notes = [ ("PUSER02", "2026-11-18T09:04:30Z", "Side effect of the failing /api/posts queries retrying; watching it.") ];
            };
            {
              id = "Q3TAX8P1";
              number = 416;
              title = "[Datadog] api: 5xx on /api/posts > 5%";
              service = "PSVCAPI";
              urgency = High;
              status = Triggered;
              created = "2026-11-18T08:52:00Z";
              assignee = "PUSER02";
              priority = Some "P1";
              notes =
                [
                  ("PUSER02", "2026-11-18T09:03:00Z", "Migration 20261118083500 renamed posts.authorId to author_id; the production build dpl_9Kx2mT failed on STRIPE_PRO_PRICE_ID, so the 1.3.2 Prisma client is still live.");
                  ("PUSER02", "2026-11-18T09:20:00Z", "Fix: add STRIPE_PRO_PRICE_ID in Vercel and redeploy. PR #92 keeps posts working whichever client runs. Jira TAX-131, Sentry TAXONOMY-4F.");
                ];
            };
            {
              id = "Q3TAX6S2";
              number = 415;
              title = "[Sentry] TAXONOMY-4F PrismaClientKnownRequestError in GET /api/posts";
              service = "PSVCAPI";
              urgency = High;
              status = Triggered;
              created = "2026-11-18T08:50:00Z";
              assignee = "PUSER02";
              priority = Some "P1";
              notes = [];
            };
            {
              id = "Q3TAX4V9";
              number = 414;
              title = "[Vercel] Production deployment failed on taxonomy";
              service = "PSVCWEB";
              urgency = High;
              status = Acknowledged "2026-11-18T08:47:00Z";
              created = "2026-11-18T08:44:00Z";
              assignee = "PUSER02";
              priority = Some "P2";
              notes = [ ("PUSER02", "2026-11-18T08:48:00Z", "dpl_9Kx2mT: Invalid environment variables, STRIPE_PRO_PRICE_ID is required.") ];
            };
            {
              id = "Q3TAX3W1";
              number = 409;
              title = "webhooks: Stripe signature failures";
              service = "PSVCWHK";
              urgency = High;
              status = Resolved "2026-11-17T20:52:00Z";
              created = "2026-11-17T20:15:00Z";
              assignee = "PUSER02";
              priority = Some "P2";
              notes = [ ("PUSER02", "2026-11-17T20:50:00Z", "Rotated STRIPE_WEBHOOK_SECRET after the Stripe API upgrade.") ];
            };
            {
              id = "Q3TAX2K8";
              number = 402;
              title = "web: LCP p75 > 2.5s on /dashboard";
              service = "PSVCWEB";
              urgency = Low;
              status = Resolved "2026-11-17T04:30:00Z";
              created = "2026-11-17T02:10:00Z";
              assignee = "PUSER04";
              priority = None;
              notes = [];
            };
          ];
      };
    grafana =
      (let posts = "sum(rate(taxonomy_posts_created_total[5m])) * 60" in
       let errors = "sum(rate(http_requests_total{service=\"api\",code=~\"5..\"}[5m]))" in
       let requests = "sum(rate(http_requests_total{service=\"api\"}[5m]))" in
       let latency = "histogram_quantile(0.95, sum(rate(http_request_duration_seconds_bucket{route=\"/api/posts\"}[5m])) by (le))" in
       let waiting = "max(pgbouncer_pools_client_waiting_connections{database=\"taxonomy\"})" in
       let subscriptions = "sum(taxonomy_pro_subscriptions)" in
       let lag = "max(stripe_webhook_lag_seconds)" in
       let lcp = "histogram_quantile(0.75, sum(rate(web_vitals_lcp_seconds_bucket{view=\"/dashboard\"}[30m])) by (le))" in
       {
         World.Grafana.site = "https://taxonomy.grafana.net";
         start = "2026-11-18T08:00:00Z";
         datasources = [ { uid = "prom-prod"; name = "Prometheus (prod)"; kind = "prometheus" }; { uid = "loki-prod"; name = "Loki (prod)"; kind = "loki" } ];
         folders = [ ("f-taxonomy", "Taxonomy"); ("f-infra", "Infrastructure"); ("f-releases", "Releases"); ("f-business", "Business") ];
         dashboards =
           [
             {
               uid = "tax-api";
               title = "API: RED metrics for /api/*";
               about = "Rate, errors and duration of the Next.js API routes";
               folder = "f-taxonomy";
               tags = [ "api"; "sre" ];
               pin = Plain;
               panels =
                 [
                   { title = "Requests per second"; drawing = Timeseries; expr = requests; unit = "reqps" };
                   { title = "5xx per second"; drawing = Timeseries; expr = errors; unit = "reqps" };
                   { title = "GET /api/posts p95"; drawing = Timeseries; expr = latency; unit = "s" };
                   { title = "pgbouncer clients waiting"; drawing = Stat; expr = waiting; unit = "short" };
                 ];
             };
             {
               uid = "tax-posts";
               title = "Posts: created, updated, published";
               about = "What writers do in the editor";
               folder = "f-taxonomy";
               tags = [ "posts" ];
               pin = Plain;
               panels = [ { title = "Posts created per minute"; drawing = Timeseries; expr = posts; unit = "short" }; { title = "GET /api/posts p95"; drawing = Timeseries; expr = latency; unit = "s" } ];
             };
             {
               uid = "tax-billing";
               title = "Billing: Stripe checkout and webhooks";
               about = "PRO subscriptions and the webhook queue";
               folder = "f-taxonomy";
               tags = [ "billing"; "stripe" ];
               pin = Plain;
               panels = [ { title = "PRO subscriptions"; drawing = Stat; expr = subscriptions; unit = "short" }; { title = "Stripe webhook lag"; drawing = Timeseries; expr = lag; unit = "s" } ];
             };
             {
               uid = "tax-db";
               title = "Postgres and pgbouncer";
               about = "Connections and waiting clients";
               folder = "f-infra";
               tags = [ "db" ];
               pin = Plain;
               panels = [ { title = "pgbouncer clients waiting"; drawing = Timeseries; expr = waiting; unit = "short" } ];
             };
             {
               uid = "tax-release";
               title = "Release 1.4: rollout";
               about = "Errors and posts while 1.4 rolls out";
               folder = "f-releases";
               tags = [ "release"; "1.4" ];
               pin = Plain;
               panels = [ { title = "5xx per second"; drawing = Timeseries; expr = errors; unit = "reqps" }; { title = "Posts created per minute"; drawing = Timeseries; expr = posts; unit = "short" } ];
             };
             {
               uid = "tax-web";
               title = "Web vitals: dashboard and editor";
               about = "LCP of the dashboard";
               folder = "f-taxonomy";
               tags = [ "web" ];
               pin = Plain;
               panels = [ { title = "Dashboard LCP p75"; drawing = Timeseries; expr = lcp; unit = "s" } ];
             };
             {
               uid = "tax-business";
               title = "Signups and PRO subscriptions";
               about = "The numbers the go/no-go looks at";
               folder = "f-business";
               tags = [ "pro" ];
               pin = Starred;
               panels = [ { title = "Posts created per minute"; drawing = Timeseries; expr = posts; unit = "short" }; { title = "PRO subscriptions"; drawing = Stat; expr = subscriptions; unit = "short" } ];
             };
           ];
         series =
           ( { words = [ "post" ]; expr = posts; metric = "taxonomy_posts_created_total"; labels = [ ("service", "api") ]; values = [ 18.; 21.; 24.; 26.; 29.; 9.; 2.; 1.; 1.; 2.; 1.; 1. ] },
             [
               {
                 words = [ "5.."; "5xx"; "error" ];
                 expr = errors;
                 metric = "http_requests_total";
                 labels = [ ("service", "api"); ("code", "500") ];
                 values = [ 0.1; 0.1; 0.2; 0.1; 0.2; 18.4; 31.2; 33.9; 32.6; 30.8; 29.4; 27.7 ];
               };
               { words = [ "duration"; "latency" ]; expr = latency; metric = "http_request_duration_seconds_bucket"; labels = [ ("route", "/api/posts") ]; values = [ 0.04; 0.04; 0.05; 0.04; 0.05; 0.64; 1.22; 1.31; 1.19; 0.98; 0.87; 0.76 ] };
               { words = [ "pgbouncer"; "waiting" ]; expr = waiting; metric = "pgbouncer_pools_client_waiting_connections"; labels = [ ("database", "taxonomy") ]; values = [ 0.; 0.; 1.; 0.; 2.; 21.; 34.; 38.; 36.; 35.; 33.; 31. ] };
               { words = [ "pro"; "subscription" ]; expr = subscriptions; metric = "taxonomy_pro_subscriptions"; labels = []; values = [ 412.; 412.; 413.; 413.; 414.; 414.; 415.; 416.; 416.; 417.; 418.; 418. ] };
               { words = [ "webhook"; "lag" ]; expr = lag; metric = "stripe_webhook_lag_seconds"; labels = [ ("service", "webhooks") ]; values = [ 2.; 3.; 2.; 4.; 3.; 12.; 38.; 52.; 47.; 41.; 36.; 30. ] };
               { words = [ "lcp"; "vitals" ]; expr = lcp; metric = "web_vitals_lcp_seconds_bucket"; labels = [ ("view", "/dashboard") ]; values = [ 1.8; 1.9; 1.8; 2.0; 1.9; 2.1; 2.2; 2.1; 2.0; 2.1; 2.0; 1.9 ] };
               { words = [ "http_requests_total"; "rps" ]; expr = requests; metric = "http_requests_total"; labels = [ ("service", "api") ]; values = [ 42.; 49.; 58.; 66.; 74.; 88.; 101.; 104.; 112.; 115.; 121.; 127. ] };
             ] );
         rules =
           [
             {
               uid = "ar-api-5xx";
               title = "api 5xx > 1 req/s";
               state = Firing;
               folder = "f-taxonomy";
               group = "api";
               wait = "5m0s";
               expr = errors ^ " > 1";
               labels = [ ("service", "api"); ("severity", "critical") ];
               summary = "GET /api/posts answers 500 since the 08:40 migration";
             };
             {
               uid = "ar-posts-drop";
               title = "Fewer than 5 posts per minute";
               state = Firing;
               folder = "f-taxonomy";
               group = "api";
               wait = "10m0s";
               expr = posts ^ " < 5";
               labels = [ ("service", "api"); ("severity", "warning") ];
               summary = "Writers cannot load or save posts";
             };
             {
               uid = "ar-pgbouncer-waiting";
               title = "pgbouncer clients waiting > 30";
               state = Firing;
               folder = "f-infra";
               group = "db";
               wait = "5m0s";
               expr = waiting ^ " > 30";
               labels = [ ("service", "db"); ("severity", "warning") ];
               summary = "Failing queries are retried and hold connections";
             };
             {
               uid = "ar-webhook-lag";
               title = "Stripe webhook lag > 60 s";
               state = Pending;
               folder = "f-taxonomy";
               group = "billing";
               wait = "10m0s";
               expr = lag ^ " > 60";
               labels = [ ("service", "webhooks"); ("severity", "warning") ];
               summary = "Webhooks queue behind the slow database";
             };
             {
               uid = "ar-dashboard-lcp";
               title = "Dashboard LCP > 2.5 s";
               state = Normal;
               folder = "f-taxonomy";
               group = "web";
               wait = "30m0s";
               expr = lcp ^ " > 2.5";
               labels = [ ("service", "web"); ("severity", "info") ];
               summary = "The dashboard paints slowly";
             };
           ];
       });
    kubernetes =
      {
        World.Kubernetes.namespace = "taxonomy-prod";
        deployments =
          [
            ("pgbouncer", "5d7c8b9f6", "bitnami/pgbouncer:1.21.0", "12d", 2);
            ("stripe-sync", "7f6e5d4c3", "ghcr.io/taxonomy-team/stripe-sync:1.4.0-rc2", "52m", 1);
            ("email-worker", "6b5a4c3d2", "ghcr.io/taxonomy-team/email-worker:1.3.2", "6d", 2);
            ("og-cache", "4a3b2c1d0", "ghcr.io/taxonomy-team/og-cache:1.3.2", "6d", 2);
            ("meilisearch", "8c7b6a5d4", "getmeili/meilisearch:v1.5", "21d", 1);
            ("umami", "9d8c7b6a5", "ghcr.io/umami-software/umami:postgresql-v2.9.0", "30d", 1);
          ];
        troubles = [ ("stripe-sync", 0, "CrashLoopBackOff", "0/1", 11); ("pgbouncer", 1, "Running", "1/1", 2) ];
        logs =
          [
            ( "stripe-sync",
              [
                "09:41:02 INFO  stripe-sync 1.4.0-rc2 starting";
                "09:41:02 ERROR ❌ Invalid environment variables: { STRIPE_PRO_PRICE_ID: [ 'Required' ] }";
                "09:41:02 ERROR     at createEnv (env.mjs:4:20)";
                "09:41:03 FATAL exiting with code 1";
              ] );
            ("pgbouncer", [ "09:31:10 LOG C-0x5612: taxonomy/app@10.0.4.12 closing because: client_idle_timeout"; "09:31:12 WARNING pool taxonomy: 38 clients waiting" ]);
            ("email-worker", [ "09:20:01 INFO  postmark: sent the sign-in email to kenji@quill.studio"; "09:20:05 ERROR postmark: Missing template id (preview, TAX-133)" ]);
          ];
        quiet = [ "09:41:00 INFO  GET /healthz 200 2ms"; "09:41:05 INFO  GET /metrics 200 4ms" ];
      };
    postgres =
      {
        World.Postgres.database = "taxonomy";
        tables =
          [
            ( "users",
              [
                ("id", "text");
                ("name", "text");
                ("email", "text");
                ("email_verified", "timestamp");
                ("image", "text");
                ("created_at", "timestamp");
                ("updated_at", "timestamp");
                ("stripe_customer_id", "text");
                ("stripe_subscription_id", "text");
                ("stripe_price_id", "text");
                ("stripe_current_period_end", "timestamp");
              ],
              [
                [ `String "clp1maya00001"; `String "Maya Chen"; `String "maya@northwindnotes.io"; `String "2026-03-02 10:14"; `String "https://avatars.githubusercontent.com/u/1101"; `String "2026-03-02 10:14"; `String "2026-11-03 09:00"; `String "cus_PaNorthwindMaya"; `String "sub_1OdLiveMaya"; `String "price_1OPro14Monthly"; `String "2026-12-03 09:00" ];
                [ `String "clp1devo00002"; `String "Devon King"; `String "devon@lumendocs.dev"; `String "2026-05-19 16:40"; `Null; `String "2026-05-19 16:40"; `String "2026-11-11 12:30"; `String "cus_PaLumenDevon"; `String "sub_1OdLiveDevon"; `String "price_1OPro14Monthly"; `String "2026-12-11 12:30" ];
                [ `String "clp1rita00003"; `String "Rita Patel"; `String "rita@paperplane.blog"; `String "2026-11-17 19:31"; `Null; `String "2026-11-17 19:31"; `String "2026-11-18 10:30"; `String "cus_PaperplaneRita"; `String "sub_1OdLiveRita2"; `String "price_1OPro14Monthly"; `String "2026-12-18 10:30" ];
                [ `String "clp1samm00004"; `String "Sam Lee"; `String "sam.lee@inbox.example"; `String "2026-08-07 08:02"; `String "https://avatars.githubusercontent.com/u/1104"; `String "2026-08-07 08:02"; `String "2026-11-16 14:20"; `Null; `Null; `Null; `Null ];
                [ `String "clp1kenj00005"; `String "Kenji Sato"; `String "kenji@quill.studio"; `Null; `Null; `String "2026-11-17 19:02"; `String "2026-11-17 19:02"; `Null; `Null; `Null; `Null ];
                [ `String "clp1tomb00006"; `String "Tom Becker"; `String "tom@brightline.wiki"; `String "2026-09-21 11:45"; `String "https://avatars.githubusercontent.com/u/1106"; `String "2026-09-21 11:45"; `String "2026-11-15 18:00"; `String "cus_PaBrightlineTom"; `Null; `Null; `String "2026-11-15 18:00" ];
              ] );
            ( "posts",
              [ ("id", "text"); ("title", "text"); ("content", "jsonb"); ("published", "boolean"); ("created_at", "timestamp"); ("updated_at", "timestamp"); ("author_id", "text") ],
              [
                [ `String "clp8x2k0a0001"; `String "Our 2027 writing roadmap"; editor "Our 2027 writing roadmap"; `Bool true; `String "2026-11-02 09:10"; `String "2026-11-17 16:22"; `String "clp1maya00001" ];
                [ `String "clp8x2k0a0002"; `String "Style guide for new writers"; editor "Style guide for new writers"; `Bool true; `String "2026-10-21 13:40"; `String "2026-11-12 10:05"; `String "clp1maya00001" ];
                [ `String "clp8x2k0a0003"; `String "Draft: onboarding checklist"; `Null; `Bool false; `String "2026-11-18 08:31"; `String "2026-11-18 08:31"; `String "clp1maya00001" ];
                [ `String "clp8x2k0a0004"; `String "Release notes for Lumen 3.2"; editor "Release notes for Lumen 3.2"; `Bool true; `String "2026-11-10 17:02"; `String "2026-11-10 17:30"; `String "clp1devo00002" ];
                [ `String "clp8x2k0a0005"; `String "Why we moved docs to MDX"; editor "Why we moved docs to MDX"; `Bool false; `String "2026-11-17 22:15"; `String "2026-11-18 09:20"; `String "clp1devo00002" ];
                [ `String "clp8x2k0a0006"; `String "Paperplane: issue 41"; editor "Paperplane: issue 41"; `Bool true; `String "2026-11-17 19:40"; `String "2026-11-17 20:02"; `String "clp1rita00003" ];
                [ `String "clp8x2k0a0007"; `String "Untitled Post"; `Null; `Bool false; `String "2026-11-16 14:10"; `String "2026-11-16 14:10"; `String "clp1samm00004" ];
                [ `String "clp8x2k0a0008"; `String "Notes on server components"; editor "Notes on server components"; `Bool false; `String "2026-11-15 18:05"; `String "2026-11-15 18:40"; `String "clp1tomb00006" ];
              ] );
            ( "accounts",
              [
                ("id", "text");
                ("user_id", "text");
                ("type", "text");
                ("provider", "text");
                ("provider_account_id", "text");
                ("refresh_token", "text");
                ("access_token", "text");
                ("expires_at", "integer");
                ("token_type", "text");
                ("scope", "text");
                ("id_token", "text");
                ("session_state", "text");
                ("created_at", "timestamp");
                ("updated_at", "timestamp");
              ],
              [
                account "clp2acc000001" "clp1maya00001" "github" "1101" "2026-03-02 10:14";
                account "clp2acc000002" "clp1devo00002" "email" "devon@lumendocs.dev" "2026-05-19 16:40";
                account "clp2acc000003" "clp1rita00003" "email" "rita@paperplane.blog" "2026-11-17 19:31";
                account "clp2acc000004" "clp1samm00004" "github" "1104" "2026-08-07 08:02";
                account "clp2acc000006" "clp1tomb00006" "github" "1106" "2026-09-21 11:45";
              ] );
            ("sessions", [ ("id", "text"); ("session_token", "text"); ("user_id", "text"); ("expires", "timestamp") ], []);
            ( "verification_tokens",
              [ ("identifier", "text"); ("token", "text"); ("expires", "timestamp") ],
              [ [ `String "kenji@quill.studio"; `String "4f1c9e0b7a"; `String "2026-11-18 19:02" ]; [ `String "kenji@quill.studio"; `String "b82d6a113c"; `String "2026-11-18 19:20" ] ] );
          ];
      };
    stripe =
      {
        World.Stripe.currency = "usd";
        available = 1_284_000;
        pending = 312_000;
        intents =
          [
            ("pi_3OdT1001", 1000, "Maya Chen", "Taxonomy PRO monthly · Northwind Notes", "succeeded", "");
            ("pi_3OdT1002", 1000, "Devon King", "Taxonomy PRO monthly · Lumen Docs", "succeeded", "");
            ("pi_3OdT1003", 1000, "Rita Patel", "Taxonomy PRO monthly · Paperplane Blog", "succeeded", "");
            ("pi_3OdT1004", 1000, "Rita Patel", "Taxonomy PRO monthly (second subscription, TAX-138)", "succeeded", "");
            ("pi_3OdT1005", 9600, "Leo Hart", "Taxonomy PRO yearly · Lumen Docs", "processing", "");
            ("pi_3OdT1006", 1000, "Sam Lee", "Taxonomy PRO monthly", "requires_payment_method", "card_declined: Your card was declined (test card 4000 0000 0000 0002)");
            ("pi_3OdT1007", 1000, "Kenji Sato", "Taxonomy PRO monthly", "requires_payment_method", "resource_missing: No such price: 'price_1OPro14Monthly'; it exists in live mode, but a test mode key was used");
            ("pi_3OdT1008", 700, "Ana Ruiz", "Taxonomy PRO monthly, coupon PRO1-4", "succeeded", "");
            ("pi_3OdT1009", 1000, "Tom Becker", "Taxonomy PRO monthly", "canceled", "");
          ];
      };
    aws =
      {
        World.Aws.account = "taxonomy-prod";
        instances =
          [
            ("i-0c71a3e9d2b440001", "taxonomy-eks-node-1", "t3.large", "us-east-1a", 62);
            ("i-0d82b4f0e3c550002", "taxonomy-eks-node-2", "t3.large", "us-east-1b", 55);
            ("i-0e93c5a1f4d660003", "taxonomy-eks-node-3", "t3.large", "us-east-1c", 48);
            ("i-0fa4d6b2a5e770004", "taxonomy-ci-runner", "c6i.xlarge", "us-east-1a", 41);
            ("i-0ab5e7c3b6f880005", "taxonomy-rds-bastion", "t3.micro", "us-east-1a", 2);
            ("i-0bc6f8d4c7a990006", "taxonomy-meilisearch-standby", "t3.small", "us-east-1b", 0);
          ];
        stopped = [ "i-0bc6f8d4c7a990006" ];
        alarms =
          [
            ("taxonomy-prod-rds-connections", "ALARM", "AWS/RDS", "DatabaseConnections", "> 90", "09:02");
            ("taxonomy-prod-rds-cpu", "ALARM", "AWS/RDS", "CPUUtilization", "> 80%", "09:15");
            ("taxonomy-prod-eks-stripe-sync-restarts", "ALARM", "ContainerInsights", "pod_number_of_container_restarts", "> 5", "09:30");
            ("taxonomy-prod-rds-freeable-memory", "INSUFFICIENT_DATA", "AWS/RDS", "FreeableMemory", "< 256 MB", "09:40");
          ];
        metrics =
          ( ([ "connections"; "rds"; "db" ], "AWS/RDS", "DatabaseConnections", "Count", [ 42.; 45.; 48.; 51.; 55.; 88.; 96.; 97.; 95.; 94.; 92.; 90. ]),
            [
              ([ "cpu" ], "AWS/RDS", "CPUUtilization", "Percent", [ 31.; 33.; 35.; 38.; 41.; 72.; 84.; 86.; 83.; 81.; 79.; 76. ]);
              ([ "restarts"; "pod"; "eks" ], "ContainerInsights", "pod_number_of_container_restarts", "Count", [ 0.; 0.; 0.; 0.; 0.; 1.; 3.; 5.; 7.; 8.; 10.; 11. ]);
            ] );
      };
    cloudflare =
      {
        World.Cloudflare.zones =
          ( ("7c1e2a9b4d6f408192a3b4c5d6e7f801", "taxonomy.dev", "Pro", 420_000, 380),
            [ ("8d2f3b0c5e7a508192a3b4c5d6e7f802", "taxonomy.app", "Free", 12_000, 9); ("9e3a4c1d6f8b608192a3b4c5d6e7f803", "taxonomy-status.dev", "Free", 2_400, 0) ] );
        requests = [ 2900.; 3100.; 3300.; 3600.; 3800.; 3700.; 3900.; 4100.; 4000.; 4200.; 4300.; 4500. ];
        errors = [ 3.; 2.; 4.; 3.; 5.; 410.; 520.; 560.; 540.; 510.; 470.; 450. ];
        workers =
          [
            ("og-cache", "taxonomy.dev/api/og*", 84_000, 12, "yesterday 16:20");
            ("geo-headers", "taxonomy.dev/*", 410_000, 3, "4 days ago");
            ("docs-redirects", "taxonomy.dev/docs/*", 22_000, 0, "a week ago");
            ("stripe-webhook-relay", "taxonomy.dev/api/webhooks/stripe", 1_900, 41, "09:10");
          ];
      };
    actions =
      {
        World.Actions.repository = "taxonomy-team/taxonomy";
        runs =
          [
            (4105, "CI", "fix/posts-author-id", Some 92, "pull_request", "Igor", 0, "09:52");
            (4106, "CI", "fix/billing-double-upgrade", Some 93, "pull_request", "Misha", 0, "09:49");
            (4104, "CI", "feat/editor-autosave", Some 91, "pull_request", "Misha", 388, "09:32");
            (4102, "CI", "feat/dark-mode-toggle", Some 90, "pull_request", "Lena", 214, "09:13");
            (4101, "Deploy prod", "main", None, "push", "Igor", 96, "08:40");
            (4100, "CI", "main", None, "push", "Igor", 402, "08:36");
            (4099, "E2E nightly", "main", None, "schedule", "github-actions", 1210, "03:00");
            (4097, "CI", "docs/contentlayer-guide", Some 89, "pull_request", "Anya", 61, "yesterday 11:31");
          ];
        run_states = [ (4105, `Queued); (4106, `In_progress); (4104, `Success); (4102, `Failure); (4101, `Failure); (4100, `Success); (4099, `Failure); (4097, `Cancelled) ];
        jobs =
          [
            (41051, 4105, "lint", 0);
            (41061, 4106, "lint", 38); (41062, 4106, "typecheck", 0); (41063, 4106, "e2e", 0);
            (41041, 4104, "lint", 40); (41042, 4104, "typecheck", 66); (41043, 4104, "e2e", 282);
            (41021, 4102, "lint", 41); (41022, 4102, "typecheck", 63); (41023, 4102, "e2e", 110);
            (41011, 4101, "migrate", 22); (41012, 4101, "vercel-deploy", 74);
            (41001, 4100, "lint", 44); (41002, 4100, "typecheck", 70); (41003, 4100, "build", 288);
            (40991, 4099, "e2e-full", 1210);
            (40971, 4097, "lint", 61);
          ];
        job_states =
          [
            (41051, `Queued);
            (41061, `Success); (41062, `In_progress); (41063, `Queued);
            (41041, `Success); (41042, `Success); (41043, `Success);
            (41021, `Success); (41022, `Failed_at "tsc --noEmit"); (41023, `Success);
            (41011, `Success); (41012, `Failed_at "vercel build");
            (41001, `Success); (41002, `Success); (41003, `Success);
            (40991, `Failed_at "Playwright: editor");
            (40971, `Success);
          ];
        failures =
          [
            ( "tsc --noEmit",
              [ "Running tsc --noEmit"; "components/mode-toggle.tsx(21,43): error TS2322: Type '\"icon\"' is not assignable to type '\"default\" | \"sm\" | \"lg\" | null | undefined'."; "Found 1 error in components/mode-toggle.tsx:21" ] );
            ( "vercel build",
              [
                "prisma migrate deploy: applied 20261118083500_posts_author_id_snake_case";
                "Vercel CLI 33.0.1: building for production";
                "> contentlayer build && next build";
                "❌ Invalid environment variables: { STRIPE_PRO_PRICE_ID: [ 'Required' ] }";
                "Error: Command \"vercel build --prod\" exited with 1";
                "The migration is applied but production still serves dpl_5Ft8iP (1.3.2)";
              ] );
            ( "Playwright: editor",
              [
                "Running 18 tests using 4 workers";
                "✓ auth › /dashboard redirects to /login?from=%2Fdashboard (1.2s)";
                "✘ editor › saves a post (30.0s)";
                "Error: element with ID «editor» is missing. Pass correct holder's ID.";
                "    at initializeEditor (components/editor.tsx:48:22)";
                "1 failed, 17 passed (6m 10s)";
              ] );
          ];
      };
    launchdarkly =
      {
        World.Launchdarkly.project = "taxonomy";
        flags =
          [
            ("editor-autosave", "Editor: autosave drafts", "Misha", "TAX-128", "Save Editor.js blocks to PATCH /api/posts/[postId] every 10 seconds.");
            ("billing-renewal-date", "Billing: renewal date and cancel state", "Misha", "TAX-121", "Show stripeCurrentPeriodEnd and cancel_at_period_end on the billing page.");
            ("stripe-api-2023-10-16", "Stripe API 2023-10-16", "Igor", "TAX-124", "Use the new Stripe API version in lib/stripe.ts.");
            ("dark-mode-toggle", "Dark mode toggle in the header", "Lena", "TAX-136", "Show ModeToggle in the dashboard header instead of the site footer.");
            ("og-dark-mode", "Dark OG images for blog posts", "Lena", "TAX-137", "Pass mode=dark to /api/og for blog posts.");
            ("posts-author-id-fallback", "Posts: author_id fallback", "Igor", "TAX-131", "Kill switch: query posts by author_id and fall back to authorId.");
          ];
        states =
          [
            ("editor-autosave", (`On, 20, "yesterday 16:10"));
            ("billing-renewal-date", (`On, 100, "yesterday 17:20"));
            ("stripe-api-2023-10-16", (`On, 50, "08:40"));
            ("dark-mode-toggle", (`On, 10, "yesterday 15:05"));
            ("og-dark-mode", (`Off, 0, "3 days ago"));
            ("posts-author-id-fallback", (`Off, 0, "09:20"));
          ];
      };
    posthog =
      {
        World.Posthog.project = "Taxonomy";
        insights =
          [
            ( 401,
              "Signup to first post",
              "All visitors over 7 days: most writers who sign in never create a post, so the empty dashboard gets a call to action (TAX-140).",
              "yesterday",
              World.Posthog.Funnel
                [
                  ("Visited /", 18400);
                  ("Opened /register", 4200);
                  ("Signed in", 3100);
                  ("Opened /dashboard", 2900);
                  ("Created a post", 1240);
                  ("Published a post", 610);
                  ("Upgraded to PRO", 96);
                ] );
            ( 402,
              "editor-autosave: drafts kept",
              "Only writers with the editor-autosave flag (20% rollout).",
              "today 09:00",
              World.Posthog.Funnel [ ("Opened the editor", 1480); ("Typed a block", 1310); ("Autosaved", 1260); ("Came back to the draft", 720) ] );
            ( 403,
              "Posts created by hour (yesterday)",
              "Peaks in the morning and after lunch.",
              "today 00:05",
              World.Posthog.Trend
                {
                  start = (0, 0);
                  step = 60;
                  values = [ 4.; 2.; 1.; 1.; 2.; 6.; 14.; 31.; 52.; 64.; 70.; 61.; 48.; 58.; 66.; 62.; 50.; 41.; 33.; 29.; 24.; 18.; 11.; 7. ];
                } );
            ( 404,
              "Dashboard errors",
              "The posts_load_failed event; rising since 08:45, after the author_id migration.",
              "09:45",
              World.Posthog.Trend { start = (8, 0); step = 10; values = [ 1.; 0.; 2.; 1.; 1.; 88.; 132.; 140.; 128.; 121.; 117.; 109. ] } );
            ( 405,
              "Active writers now",
              "Unique users over 10 minutes.",
              "09:50",
              World.Posthog.Trend { start = (8, 0); step = 10; values = [ 410.; 460.; 520.; 580.; 640.; 610.; 590.; 600.; 630.; 650.; 680.; 700. ] } );
          ];
      };
    docker =
      {
        World.Docker.containers =
          [
            ("a1c4e7f2b9d0", "taxonomy-web", "taxonomy/web:dev", "0.0.0.0:3000->3000/tcp");
            ("b2d5f8a3c0e1", "postgres", "postgres:16", "0.0.0.0:5432->5432/tcp");
            ("c3e6a9b4d1f2", "pgbouncer", "bitnami/pgbouncer:1.21.0", "0.0.0.0:6432->6432/tcp");
            ("d4f7b0c5e2a3", "stripe-cli", "stripe/stripe-cli:v1.19.0", "");
            ("e5a8c1d6f3b4", "mailpit", "axllent/mailpit:v1.13", "0.0.0.0:8025->8025/tcp");
            ("f6b9d2e7a4c5", "meilisearch", "getmeili/meilisearch:v1.5", "0.0.0.0:7700->7700/tcp");
          ];
        states = [ ("a1c4e7f2b9d0", `Exited (1, "3 minutes ago")); ("d4f7b0c5e2a3", `Up "40 minutes") ];
        images =
          [
            ("sha256:5c2e9a", "taxonomy/web", "dev", "486MB", "40 minutes ago");
            ("sha256:8f1b3d", "postgres", "16", "432MB", "a month ago");
            ("sha256:2a7c4e", "bitnami/pgbouncer", "1.21.0", "118MB", "2 weeks ago");
            ("sha256:9d0e6f", "stripe/stripe-cli", "v1.19.0", "64MB", "3 weeks ago");
            ("sha256:3b8f1a", "axllent/mailpit", "v1.13", "31MB", "a month ago");
            ("sha256:6e4a2c", "getmeili/meilisearch", "v1.5", "152MB", "a month ago");
          ];
        logs =
          [
            ( "taxonomy-web",
              [
                "> concurrently \"contentlayer dev\" \"next dev\"";
                "[1] - ready started server on 0.0.0.0:3000";
                "[1] ❌ Invalid environment variables: { STRIPE_PRO_PRICE_ID: [ 'Required' ] }";
                "[1] Error: Invalid environment variables";
                "process exited with code 1";
              ] );
            ("stripe-cli", [ "Ready! Your webhook signing secret is whsec_…"; "--> checkout.session.completed [evt_1OdT9x]"; "<-- [500] POST http://taxonomy-web:3000/api/webhooks/stripe" ]);
            ("mailpit", [ "[smtpd] message received from noreply@taxonomy.dev: Sign in to Taxonomy" ]);
            ("postgres", [ "database system is ready to accept connections" ]);
          ];
        quiet = [ "listening"; "GET /health 200" ];
      };
  }
