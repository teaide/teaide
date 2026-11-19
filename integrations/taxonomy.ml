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
    atlassian = { World.Atlassian.cloud = "6f1c2a9e-4b7d-4c3a-9e15-7a0d2b8c4f11"; url = "https://taxonomy-team.atlassian.net"; name = "taxonomy-team" };
    jira =
      {
        World.Jira.project = ("TAX", "Taxonomy");
        me = "Anya";
        people = [ "Anya"; "Igor"; "Lena"; "Misha"; "Oleg" ];
        statuses =
          [
            { World.Jira.id = "11"; name = "To Do"; category = World.Jira.To_do };
            { id = "21"; name = "In Progress"; category = World.Jira.In_progress };
            { id = "31"; name = "In Review"; category = World.Jira.In_progress };
            { id = "41"; name = "Testing"; category = World.Jira.In_progress };
            { id = "51"; name = "Done"; category = World.Jira.Done };
          ];
        sprints =
          [
            { World.Jira.id = 20; name = "TAX Sprint 21"; state = World.Jira.Closed; goal = "Stripe API upgrade and the billing page"; starts = "2026-10-26T09:00"; ends = "2026-11-06T18:00" };
            { World.Jira.id = 21; name = "TAX Sprint 22"; state = World.Jira.Active; goal = "Ship release 1.4: editor autosave, dark mode toggle, billing fixes"; starts = "2026-11-09T09:00"; ends = "2026-11-20T18:00" };
            { World.Jira.id = 22; name = "TAX Sprint 23"; state = World.Jira.Future; goal = "1.5: dark OG images, post rate limits, Stripe clean-up"; starts = "2026-11-23T09:00"; ends = "2026-12-04T18:00" };
          ];
        issues =
          [
            {
              World.Jira.key = "TAX-121";
              kind = "Story";
              summary = "Billing page: renewal date and cancel state";
              status = "Done";
              assignee = Some "Misha";
              reporter = "Anya";
              priority = "Medium";
              points = Some 3;
              sprint = Some 21;
              labels = [ "billing" ];
              created = "2026-11-03T10:12";
              updated = "2026-11-12T16:40";
              description = "app/(dashboard)/dashboard/billing/page.tsx reads cancel_at_period_end from stripe.subscriptions.retrieve and shows when the PRO plan renews or ends.";
              comments = [  ];
            };
            {
              World.Jira.key = "TAX-124";
              kind = "Story";
              summary = "Stripe API 2023-10-16 and STRIPE_PRO_PRICE_ID";
              status = "Done";
              assignee = Some "Igor";
              reporter = "Anya";
              priority = "High";
              points = Some 5;
              sprint = Some 21;
              labels = [ "billing"; "stripe" ];
              created = "2026-11-02T11:00";
              updated = "2026-11-17T15:05";
              description = "Bump apiVersion in lib/stripe.ts and rename STRIPE_PRO_MONTHLY_PLAN_ID to STRIPE_PRO_PRICE_ID in env.mjs and config/subscriptions.ts. Merged in PR #87.";
              comments = [ { World.Jira.author = "Igor"; created = "2026-11-17T15:05"; body = "Merged. Vercel production still needs STRIPE_PRO_PRICE_ID before the next deploy." } ];
            };
            {
              World.Jira.key = "TAX-125";
              kind = "Task";
              summary = "Prisma: snake_case column for Post.authorId";
              status = "Done";
              assignee = Some "Igor";
              reporter = "Igor";
              priority = "Medium";
              points = Some 2;
              sprint = Some 21;
              labels = [ "prisma" ];
              created = "2026-11-10T09:30";
              updated = "2026-11-18T08:35";
              description = "@map(\"author_id\") on Post.authorId in prisma/schema.prisma, migration 20261118083500_posts_author_id_snake_case. PR #85.";
              comments = [ { World.Jira.author = "Igor"; created = "2026-11-18T08:35"; body = "Migration 20261118083500 ran on production at 08:35." } ];
            };
            {
              World.Jira.key = "TAX-128";
              kind = "Story";
              summary = "Editor: autosave drafts every 10 seconds";
              status = "In Review";
              assignee = Some "Misha";
              reporter = "Anya";
              priority = "High";
              points = Some 5;
              sprint = Some 21;
              labels = [ "editor" ];
              created = "2026-11-09T10:00";
              updated = "2026-11-19T09:41";
              description = "components/editor.tsx sends ref.current.save() to PATCH /api/posts/[postId] on a timer instead of waiting for Save. PR #91, flag editor-autosave.";
              comments = [ { World.Jira.author = "Misha"; created = "2026-11-19T09:41"; body = "Preview is up, PR #91 needs a second review." }; { World.Jira.author = "Lena"; created = "2026-11-19T10:02"; body = "I'll take it after the dark mode fix. Does autosave pause while the title is empty?" } ];
            };
            {
              World.Jira.key = "TAX-129";
              kind = "Bug";
              summary = "Editor.js mounts twice and loses the first block";
              status = "Testing";
              assignee = Some "Misha";
              reporter = "Lena";
              priority = "High";
              points = Some 3;
              sprint = Some 21;
              labels = [ "editor" ];
              created = "2026-11-11T14:20";
              updated = "2026-11-18T17:30";
              description = "initializeEditor in components/editor.tsx runs twice under React strict mode; the second new EditorJS finds no #editor holder. Sentry TAXONOMY-3K.";
              comments = [  ];
            };
            {
              World.Jira.key = "TAX-131";
              kind = "Bug";
              summary = "GET /api/posts returns 500 after the author_id migration";
              status = "In Progress";
              assignee = Some "Igor";
              reporter = "Anya";
              priority = "Critical";
              points = Some 3;
              sprint = Some 21;
              labels = [ "incident"; "prisma" ];
              created = "2026-11-19T08:58";
              updated = "2026-11-19T09:35";
              description = "Prod still runs the 1.3.2 Prisma client, which queries posts.authorId in app/api/posts/route.ts:23 and verifyCurrentUserHasAccessToPost. Sentry TAXONOMY-4F, PagerDuty Q3TAX8P1.";
              comments = [ { World.Jira.author = "Anya"; created = "2026-11-19T09:00"; body = "Blocks the release. Igor, please take it, PagerDuty Q3TAX8P1 is yours." }; { World.Jira.author = "Igor"; created = "2026-11-19T09:35"; body = "The Vercel build dpl_9Kx2mT failed on STRIPE_PRO_PRICE_ID, so prod kept the old client. Adding the variable and redeploying; PR #92 makes the route safe either way." } ];
            };
            {
              World.Jira.key = "TAX-133";
              kind = "Bug";
              summary = "Magic link sign-in fails: Missing template id";
              status = "To Do";
              assignee = Some "Igor";
              reporter = "Oleg";
              priority = "Medium";
              points = Some 2;
              sprint = Some 21;
              labels = [ "auth" ];
              created = "2026-11-13T12:00";
              updated = "2026-11-13T12:00";
              description = "sendVerificationRequest in lib/auth.ts:45 throws when POSTMARK_SIGN_IN_TEMPLATE is not set, which is the case in preview deployments. Sentry TAXONOMY-3P.";
              comments = [  ];
            };
            {
              World.Jira.key = "TAX-134";
              kind = "Story";
              summary = "Keep ?from= on the login redirect";
              status = "Done";
              assignee = Some "Misha";
              reporter = "Anya";
              priority = "Low";
              points = Some 2;
              sprint = Some 21;
              labels = [ "auth" ];
              created = "2026-11-09T11:00";
              updated = "2026-11-12T10:00";
              description = "middleware.ts sends signed-out visits to /dashboard and /editor to /login?from=… and back after sign-in. PR #84.";
              comments = [  ];
            };
            {
              World.Jira.key = "TAX-135";
              kind = "Task";
              summary = "Docs: Contentlayer guide for the editor";
              status = "In Progress";
              assignee = Some "Anya";
              reporter = "Anya";
              priority = "Low";
              points = Some 2;
              sprint = Some 21;
              labels = [ "docs" ];
              created = "2026-11-10T15:00";
              updated = "2026-11-18T11:20";
              description = "A new page in content/docs on writing posts with Editor.js blocks, built by contentlayer.config.js.";
              comments = [  ];
            };
            {
              World.Jira.key = "TAX-136";
              kind = "Story";
              summary = "Dark mode toggle in the dashboard header";
              status = "In Progress";
              assignee = Some "Lena";
              reporter = "Anya";
              priority = "Medium";
              points = Some 3;
              sprint = Some 21;
              labels = [ "ui" ];
              created = "2026-11-09T10:30";
              updated = "2026-11-19T10:31";
              description = "Move ModeToggle from components/site-footer.tsx to the dashboard header next to UserAccountNav. Screens in Figma \"Taxonomy — Dashboard 1.4\". PR #90.";
              comments = [ { World.Jira.author = "Lena"; created = "2026-11-19T10:31"; body = "PR #90 fails tsc: button.tsx has no size=\"icon\". Fixing after the editor review." } ];
            };
            {
              World.Jira.key = "TAX-137";
              kind = "Task";
              summary = "OG images: dark variant for blog posts";
              status = "To Do";
              assignee = Some "Lena";
              reporter = "Anya";
              priority = "Low";
              points = Some 2;
              sprint = Some 22;
              labels = [ "ui" ];
              created = "2026-11-12T09:00";
              updated = "2026-11-19T11:15";
              description = "app/api/og/route.tsx already accepts mode=dark; blog posts need to pass it. Candidate to move to 1.5.";
              comments = [ { World.Jira.author = "Anya"; created = "2026-11-19T11:15"; body = "Moved to Sprint 23 after standup: not needed for 1.4." } ];
            };
            {
              World.Jira.key = "TAX-138";
              kind = "Bug";
              summary = "Two PRO subscriptions when Upgrade is clicked twice";
              status = "Testing";
              assignee = Some "Oleg";
              reporter = "Oleg";
              priority = "Critical";
              points = Some 3;
              sprint = Some 21;
              labels = [ "billing"; "stripe" ];
              created = "2026-11-19T10:05";
              updated = "2026-11-19T10:40";
              description = "setIsLoading(!isLoading) in components/billing-form.tsx:34 re-enables the button on the second click, so /api/users/stripe opens two checkout sessions. PR #93.";
              comments = [ { World.Jira.author = "Oleg"; created = "2026-11-19T10:05"; body = "Reproduced on preview: two clicks, two subscriptions in Stripe test mode." }; { World.Jira.author = "Igor"; created = "2026-11-19T10:40"; body = "PR #93 sets the flag once and disables the button until the redirect." } ];
            };
            {
              World.Jira.key = "TAX-139";
              kind = "Task";
              summary = "Refund duplicate PRO subscriptions";
              status = "To Do";
              assignee = Some "Oleg";
              reporter = "Oleg";
              priority = "High";
              points = Some 2;
              sprint = Some 22;
              labels = [ "billing"; "stripe" ];
              created = "2026-11-19T10:45";
              updated = "2026-11-19T10:45";
              description = "Find customers with two active PRO subscriptions created by TAX-138, cancel the newer one and refund it from Stripe.";
              comments = [  ];
            };
            {
              World.Jira.key = "TAX-140";
              kind = "Task";
              summary = "Empty dashboard: a Create post call to action";
              status = "To Do";
              assignee = Some "Lena";
              reporter = "Anya";
              priority = "Medium";
              points = Some 2;
              sprint = Some 21;
              labels = [ "ui"; "onboarding" ];
              created = "2026-11-14T13:00";
              updated = "2026-11-14T13:00";
              description = "components/empty-placeholder.tsx on /dashboard with a PostCreateButton, from the Miro board \"Onboarding and editor UX\".";
              comments = [  ];
            };
            {
              World.Jira.key = "TAX-141";
              kind = "Story";
              summary = "Rate-limit POST /api/posts";
              status = "To Do";
              assignee = None;
              reporter = "Igor";
              priority = "Medium";
              points = Some 3;
              sprint = Some 22;
              labels = [ "api" ];
              created = "2026-11-16T16:00";
              updated = "2026-11-16T16:00";
              description = "app/api/posts/route.ts lets a free user create posts as fast as they can click; limit it to 10 a minute next to the free plan's 3-post cap.";
              comments = [  ];
            };
            {
              World.Jira.key = "TAX-142";
              kind = "Bug";
              summary = "Stripe webhook ignores customer.subscription.deleted";
              status = "To Do";
              assignee = Some "Igor";
              reporter = "Oleg";
              priority = "High";
              points = Some 2;
              sprint = None;
              labels = [ "billing"; "stripe" ];
              created = "2026-11-17T09:10";
              updated = "2026-11-17T09:10";
              description = "app/api/webhooks/stripe/route.ts only handles checkout.session.completed and invoice.payment_succeeded, so a cancelled PRO plan keeps stripePriceId.";
              comments = [  ];
            };
            {
              World.Jira.key = "TAX-143";
              kind = "Story";
              summary = "Editor: image block with uploads";
              status = "To Do";
              assignee = None;
              reporter = "Misha";
              priority = "Low";
              points = Some 5;
              sprint = None;
              labels = [ "editor" ];
              created = "2026-11-15T12:30";
              updated = "2026-11-15T12:30";
              description = "Add @editorjs/image to components/editor.tsx with an upload route; today posts can only embed images by URL.";
              comments = [  ];
            };
            {
              World.Jira.key = "TAX-144";
              kind = "Task";
              summary = "Remove the unused pages/ directory";
              status = "To Do";
              assignee = None;
              reporter = "Lena";
              priority = "Low";
              points = None;
              sprint = None;
              labels = [ "chore" ];
              created = "2026-11-18T14:00";
              updated = "2026-11-18T14:00";
              description = "Everything moved to app/; pages/ only holds a stale _app.tsx that confuses the TypeScript server.";
              comments = [  ];
            };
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
      {
        World.Sentry.project = "taxonomy";
        issues =
          [
            ("TAXONOMY-4F", "PrismaClientKnownRequestError: The column `posts.authorId` does not exist in the current database.", "app/api/posts/route.ts:23", 1240, 386, "error", "2 min ago");
            ("TAXONOMY-4G", "PrismaClientKnownRequestError: The column `posts.authorId` does not exist in the current database.", "app/api/posts/[postId]/route.ts:85", 212, 94, "error", "6 min ago");
            ( "TAXONOMY-3Z",
              "StripeInvalidRequestError: No such subscription: 'sub_1OdTest42'; a similar object exists in test mode, but a live mode key was used",
              "app/(dashboard)/dashboard/billing/page.tsx:37",
              58,
              21,
              "error",
              "1 h ago" );
            ("TAXONOMY-3K", "Error: element with ID «editor» is missing. Pass correct holder's ID.", "components/editor.tsx:48", 214, 97, "error", "12 min ago");
            ("TAXONOMY-3P", "Error: Missing template id", "lib/auth.ts:45", 31, 29, "error", "3 h ago");
            ("TAXONOMY-2X", "Warning: Prop `className` did not match. Server: \"light\" Client: \"dark\"", "components/mode-toggle.tsx:16", 3120, 1402, "warning", "1 min ago");
            ("TAXONOMY-2M", "ZodError: heading: Required", "app/api/og/route.tsx:21", 12, 9, "warning", "yesterday");
          ];
        frames =
          [
            ( "TAXONOMY-4F",
              [
                ("node_modules/@prisma/client/runtime/library.js", "In.handleRequestError", 123, 6877, "throw new PrismaClientKnownRequestError(message, { code, clientVersion, meta })");
                ("app/api/posts/route.ts", "GET", 23, 33, "const posts = await db.post.findMany({");
                ("node_modules/next/dist/server/future/route-modules/app-route/module.js", "AppRouteRouteModule.execute", 247, 28, "const res = await handler(request, context)");
              ] );
            ( "TAXONOMY-4G",
              [
                ("node_modules/@prisma/client/runtime/library.js", "In.handleRequestError", 123, 6877, "throw new PrismaClientKnownRequestError(message, { code, clientVersion, meta })");
                ("app/api/posts/[postId]/route.ts", "verifyCurrentUserHasAccessToPost", 85, 31, "const count = await db.post.count({");
                ("app/api/posts/[postId]/route.ts", "PATCH", 53, 17, "if (!(await verifyCurrentUserHasAccessToPost(params.postId))) {");
              ] );
            ( "TAXONOMY-3Z",
              [
                ("node_modules/stripe/cjs/RequestSender.js", "IncomingMessage.<anonymous>", 112, 23, "throw StripeError.generate(jsonResponse.error)");
                ("app/(dashboard)/dashboard/billing/page.tsx", "BillingPage", 37, 51, "const stripePlan = await stripe.subscriptions.retrieve(");
              ] );
            ( "TAXONOMY-3K",
              [
                ("node_modules/@editorjs/editorjs/dist/editorjs.mjs", "Ui.make", 2412, 13, "throw Error(`element with ID «${holder}» is missing. Pass correct holder's ID.`)");
                ("components/editor.tsx", "initializeEditor", 48, 22, "const editor = new EditorJS({");
                ("components/editor.tsx", "Editor.useEffect", 77, 7, "initializeEditor()");
              ] );
            ( "TAXONOMY-3P",
              [
                ("lib/auth.ts", "Object.sendVerificationRequest", 45, 11, "throw new Error(\"Missing template id\")");
                ("node_modules/next-auth/core/lib/email/signin.js", "email", 41, 19, "await provider.sendVerificationRequest({ identifier, token, expires, url, provider, theme })");
              ] );
            ("TAXONOMY-2X", [ ("components/mode-toggle.tsx", "ModeToggle", 16, 24, "const { setTheme } = useTheme()"); ("components/theme-provider.tsx", "ThemeProvider", 9, 10, "return <NextThemesProvider {...props}>{children}</NextThemesProvider>") ]);
            ("TAXONOMY-2M", [ ("app/api/og/route.tsx", "GET", 21, 34, "const values = ogImageSchema.parse(Object.fromEntries(url.searchParams))") ]);
          ];
      };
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
        World.Linear.team = ("UI", "Taxonomy UI");
        me = "Lena";
        people = [ "Anya"; "Igor"; "Lena"; "Misha"; "Oleg" ];
        statuses =
          [
            { World.Linear.name = "Backlog"; kind = World.Linear.Backlog };
            { name = "To Do"; kind = World.Linear.Unstarted };
            { name = "In Progress"; kind = World.Linear.Started };
            { name = "In Review"; kind = World.Linear.Started };
            { name = "Done"; kind = World.Linear.Completed };
            { name = "Canceled"; kind = World.Linear.Canceled };
          ];
        cycles =
          [
            { World.Linear.number = 6; name = "Cycle 6"; phase = World.Linear.Previous; starts = "2026-10-26"; ends = "2026-11-08" };
            { World.Linear.number = 7; name = "Cycle 7"; phase = World.Linear.Current; starts = "2026-11-09"; ends = "2026-11-22" };
            { World.Linear.number = 8; name = "Cycle 8"; phase = World.Linear.Next; starts = "2026-11-23"; ends = "2026-12-06" };
          ];
        projects =
          [
            { World.Linear.name = "Release 1.4"; lead = "Anya"; state = "started"; target = "2026-11-20"; summary = "Editor autosave, the dark mode toggle in the dashboard header and the billing fixes." };
            { World.Linear.name = "Release 1.5"; lead = "Lena"; state = "planned"; target = "2026-12-04"; summary = "Dark OG images, the empty dashboard and Stripe clean-up." };
          ];
        issues =
          [
            {
              World.Linear.id = "UI-11";
              title = "Billing page: renewal date copy";
              status = "Done";
              assignee = Some "Misha";
              priority = 3;
              project = Some "Release 1.4";
              cycle = Some 6;
              labels = [ "billing" ];
              created = "2026-10-28T10:00:00.000Z";
              updated = "2026-11-05T15:00:00.000Z";
              description = "app/(dashboard)/dashboard/billing/page.tsx says when the PRO plan renews or ends. Jira TAX-121.";
              comments = [  ];
            };
            {
              World.Linear.id = "UI-12";
              title = "Dialog: focus ring invisible in dark mode";
              status = "In Progress";
              assignee = Some "Lena";
              priority = 3;
              project = Some "Release 1.4";
              cycle = Some 7;
              labels = [ "dark-mode" ];
              created = "2026-11-10T09:30:00.000Z";
              updated = "2026-11-18T16:10:00.000Z";
              description = "components/ui/dialog.tsx uses ring-offset-background, which blends into the dark background. Jira TAX-136.";
              comments = [ { World.Linear.author = "Misha"; created = "2026-11-18T16:10:00.000Z"; body = "Same in components/ui/sheet.tsx, worth fixing both at once." } ];
            };
            {
              World.Linear.id = "UI-13";
              title = "ModeToggle: Light, Dark and System items";
              status = "Done";
              assignee = Some "Misha";
              priority = 2;
              project = Some "Release 1.4";
              cycle = Some 7;
              labels = [ "dark-mode" ];
              created = "2026-11-09T11:00:00.000Z";
              updated = "2026-11-13T12:00:00.000Z";
              description = "components/mode-toggle.tsx renders DropdownMenu from components/ui/dropdown-menu.tsx. Jira TAX-136.";
              comments = [  ];
            };
            {
              World.Linear.id = "UI-14";
              title = "Quiet Saved toast after autosave";
              status = "In Review";
              assignee = Some "Misha";
              priority = 3;
              project = Some "Release 1.4";
              cycle = Some 7;
              labels = [ "editor" ];
              created = "2026-11-12T10:00:00.000Z";
              updated = "2026-11-19T09:45:00.000Z";
              description = "components/ui/use-toast.ts instead of the \"Your post has been saved.\" toast on every save. Jira TAX-128, PR #91.";
              comments = [ { World.Linear.author = "Lena"; created = "2026-11-19T09:45:00.000Z"; body = "A small Saved label next to Draft reads better than a toast every 10 seconds." } ];
            };
            {
              World.Linear.id = "UI-15";
              title = "Posts list skeleton while /api/posts recovers";
              status = "To Do";
              assignee = Some "Misha";
              priority = 1;
              project = Some "Release 1.4";
              cycle = Some 7;
              labels = [ "incident" ];
              created = "2026-11-19T09:10:00.000Z";
              updated = "2026-11-19T09:40:00.000Z";
              description = "components/card-skeleton.tsx in app/(dashboard)/dashboard/loading.tsx instead of an empty list while GET /api/posts answers 500. Jira TAX-131.";
              comments = [ { World.Linear.author = "Igor"; created = "2026-11-19T09:40:00.000Z"; body = "The route is back once dpl_9Kx2mT is redeployed with STRIPE_PRO_PRICE_ID; the skeleton is still worth having." } ];
            };
            {
              World.Linear.id = "UI-16";
              title = "Billing: Upgrade stays disabled while redirecting";
              status = "In Review";
              assignee = Some "Misha";
              priority = 1;
              project = Some "Release 1.4";
              cycle = Some 7;
              labels = [ "billing" ];
              created = "2026-11-19T10:10:00.000Z";
              updated = "2026-11-19T10:42:00.000Z";
              description = "Set isLoading to true, not !isLoading, in components/billing-form.tsx. Jira TAX-138, PR #93.";
              comments = [ { World.Linear.author = "Oleg"; created = "2026-11-19T10:42:00.000Z"; body = "Checked on the preview: the second click does nothing now." } ];
            };
            {
              World.Linear.id = "UI-17";
              title = "EmptyPlaceholder illustration in dark mode";
              status = "Backlog";
              assignee = Some "Lena";
              priority = 3;
              project = Some "Release 1.5";
              cycle = Some 8;
              labels = [ "dark-mode" ];
              created = "2026-11-14T13:20:00.000Z";
              updated = "2026-11-14T13:20:00.000Z";
              description = "components/empty-placeholder.tsx icon circle is too bright on the dark dashboard. Jira TAX-140.";
              comments = [  ];
            };
            {
              World.Linear.id = "UI-18";
              title = "OG template: dark gradient for blog posts";
              status = "Backlog";
              assignee = Some "Lena";
              priority = 4;
              project = Some "Release 1.5";
              cycle = Some 8;
              labels = [ "og" ];
              created = "2026-11-12T09:10:00.000Z";
              updated = "2026-11-19T11:15:00.000Z";
              description = "app/api/og/route.tsx paints #fff on the dark gradient when mode=dark. Jira TAX-137.";
              comments = [  ];
            };
            {
              World.Linear.id = "UI-19";
              title = "Smoke test of the 1.4 preview";
              status = "To Do";
              assignee = Some "Oleg";
              priority = 2;
              project = Some "Release 1.4";
              cycle = Some 7;
              labels = [ "qa" ];
              created = "2026-11-17T10:00:00.000Z";
              updated = "2026-11-17T10:00:00.000Z";
              description = "Run the Airtable checklist on the preview, especially Upgrade clicked twice. Jira TAX-138.";
              comments = [  ];
            };
            {
              World.Linear.id = "UI-20";
              title = "Toast position on mobile";
              status = "Backlog";
              assignee = None;
              priority = 0;
              project = None;
              cycle = None;
              labels = [ "mobile" ];
              created = "2026-11-18T14:30:00.000Z";
              updated = "2026-11-18T14:30:00.000Z";
              description = "components/ui/toast.tsx covers the mobile nav from components/mobile-nav.tsx on narrow screens.";
              comments = [  ];
            };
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
        World.Confluence.me = "Anya";
        spaces =
          [ { World.Confluence.key = "TAX"; name = "Taxonomy"; about = "Product and engineering docs for Taxonomy" }; { World.Confluence.key = "SUP"; name = "Support"; about = "Macros and scripts for the support team" } ];
        pages =
          [
            {
              World.Confluence.id = "100";
              space = "TAX";
              parent = None;
              title = "Taxonomy home";
              author = "Anya";
              updated = "2026-11-17";
              body = "Release 1.4 ships Friday, November 20. Start with the release notes and the test plan; engineering notes live under Engineering.";
              comments = [  ];
            };
            {
              World.Confluence.id = "101";
              space = "TAX";
              parent = Some "100";
              title = "Release notes 1.4";
              author = "Anya";
              updated = "2026-11-17";
              body = "Editor autosave (TAX-128). Billing page with the renewal date (TAX-121). Dark mode toggle in the header (TAX-136). Stripe API 2023-10-16 (TAX-124). Fixed the Editor.js double mount (TAX-129).";
              comments = [  ];
            };
            {
              World.Confluence.id = "102";
              space = "TAX";
              parent = Some "108";
              title = "Stripe billing: checkout, portal and webhooks";
              author = "Igor";
              updated = "2026-11-12";
              body = "BillingForm → GET /api/users/stripe → Stripe Checkout or the billing portal → POST /api/webhooks/stripe. checkout.session.completed stores the subscription on users; invoice.payment_succeeded moves stripe_current_period_end. lib/subscription.ts treats the plan as PRO for a day after the period ends.";
              comments = [  ];
            };
            {
              World.Confluence.id = "103";
              space = "TAX";
              parent = Some "100";
              title = "Editor 1.4: requirements";
              author = "Lena";
              updated = "2026-11-15";
              body = "Autosave every 10 seconds, a quiet Saved toast, no lost first block (TAX-129). 7 of 10 writers lost a draft at least once.";
              comments = [ { World.Confluence.author = "Misha"; created = "2026-11-16T12:00"; body = "Autosave is behind the editor-autosave flag until PR #91 is merged, TAX-128." } ];
            };
            {
              World.Confluence.id = "104";
              space = "TAX";
              parent = Some "101";
              title = "Release 1.4 test plan";
              author = "Oleg";
              updated = "2026-11-17";
              body = "Regression on the preview Thursday before the freeze. Blockers: TAX-131 (posts API) and TAX-138 (double PRO). Cases are in Airtable \"1.4 test cases\".";
              comments = [  ];
            };
            {
              World.Confluence.id = "105";
              space = "TAX";
              parent = Some "108";
              title = "Postmortem: posts API 500s after the author_id migration";
              author = "Igor";
              updated = "2026-11-18";
              body = "08:40 Deploy prod ran prisma migrate deploy, then vercel build failed on STRIPE_PRO_PRICE_ID. Production kept the 1.3.2 Prisma client, which queries posts.authorId in app/api/posts/route.ts:23. 1240 events in Sentry (TAXONOMY-4F).";
              comments = [ { World.Confluence.author = "Anya"; created = "2026-11-19T09:10"; body = "Please add the timeline of the Vercel build dpl_9Kx2mT and who was paged (PagerDuty Q3TAX8P1)." }; { World.Confluence.author = "Igor"; created = "2026-11-19T09:40"; body = "Added. Action item: fail the deploy before prisma migrate deploy when the build cannot pass, TAX-131." } ];
            };
            {
              World.Confluence.id = "106";
              space = "SUP";
              parent = Some "109";
              title = "Support macro: double PRO subscription";
              author = "Oleg";
              updated = "2026-11-16";
              body = "Apologize, cancel the second subscription in Stripe and refund it. Bug TAX-138 is fixed in 1.4.";
              comments = [  ];
            };
            {
              World.Confluence.id = "107";
              space = "TAX";
              parent = Some "108";
              title = "Auth: magic links and GitHub";
              author = "Igor";
              updated = "2026-11-10";
              body = "lib/auth.ts: GitHubProvider and EmailProvider through Postmark, JWT sessions; middleware.ts guards /dashboard and /editor. Previews need POSTMARK_SIGN_IN_TEMPLATE (TAX-133).";
              comments = [  ];
            };
            {
              World.Confluence.id = "108";
              space = "TAX";
              parent = Some "100";
              title = "Engineering";
              author = "Igor";
              updated = "2026-11-18";
              body = "How the app is built: billing, auth and the postmortems. Code lives in app/, components/ and lib/.";
              comments = [  ];
            };
            {
              World.Confluence.id = "109";
              space = "SUP";
              parent = None;
              title = "Support home";
              author = "Oleg";
              updated = "2026-11-16";
              body = "Macros for the most common tickets. Billing questions first.";
              comments = [  ];
            };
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
        me = "Anya";
        merge_requests =
          [
            ({
              iid = 31;
              title = "Terraform: STRIPE_PRO_PRICE_ID in the Vercel production env";
              author = "Igor";
              state = World.Gitlab.Opened;
              source = "infra/stripe-price-env";
              target = "main";
              issue = "TAX-124";
              description = "The production build dpl_9Kx2mT failed because STRIPE_PRO_PRICE_ID only exists in preview. Adds it to the production target. Needed to unblock TAX-131.";
              labels = [ "terraform"; "incident" ];
              reviewers = [ "Anya"; "Oleg" ];
              approved_by = [ "Oleg" ];
              changes = [ ({ path = "terraform/vercel/env.tf"; additions = 9; deletions = 1; patch = "@@ -14,7 +14,15 @@ resource \"vercel_project_environment_variable\" \"stripe_api_key\" {\n   target     = [\"production\", \"preview\"]\n }\n \n-# STRIPE_PRO_MONTHLY_PLAN_ID was renamed in TAX-124\n+resource \"vercel_project_environment_variable\" \"stripe_pro_price_id\" {\n+  project_id = vercel_project.taxonomy.id\n+  key        = \"STRIPE_PRO_PRICE_ID\"\n+  value      = var.stripe_pro_price_id\n+  target     = [\"production\", \"preview\"]\n+  sensitive  = true\n+}\n" } : World.Gitlab.change); ({ path = "terraform/vercel/variables.tf"; additions = 5; deletions = 0; patch = "@@ -21,3 +21,8 @@ variable \"stripe_api_key\" {\n   sensitive = true\n }\n+\n+variable \"stripe_pro_price_id\" {\n+  type      = string\n+  sensitive = true\n+}\n" } : World.Gitlab.change) ];
              notes = [ ({ author = "Igor"; created = "2026-11-19T09:28"; body = "Prod is still on the 1.3.2 Prisma client until this lands and Vercel redeploys." } : World.Gitlab.note); ({ author = "Oleg"; created = "2026-11-19T09:33"; body = "Approved. The apply job failed though: the CI token cannot write production variables." } : World.Gitlab.note); ({ author = "Igor"; created = "2026-11-19T09:36"; body = "Rotating VERCEL_API_TOKEN with the env:write scope, then retrying pipeline #5213." } : World.Gitlab.note) ];
              created = "2026-11-19T09:25";
              updated = "2026-11-19T09:36";
            }
              : World.Gitlab.merge_request);
            ({
              iid = 30;
              title = "Helm: pgbouncer pool size 40 for Prisma";
              author = "Igor";
              state = World.Gitlab.Merged;
              source = "infra/pgbouncer-pool";
              target = "main";
              issue = "TAX-131";
              description = "Prisma opens a pool per serverless function; 20 connections ran out during the 500s.";
              labels = [ "helm" ];
              reviewers = [ "Oleg" ];
              approved_by = [ "Oleg" ];
              changes = [ ({ path = "helm/pgbouncer/values.yaml"; additions = 1; deletions = 1; patch = "@@ -8,7 +8,7 @@ pgbouncer:\n   poolMode: transaction\n-  defaultPoolSize: 20\n+  defaultPoolSize: 40\n   maxClientConn: 400\n" } : World.Gitlab.change) ];
              notes = [ ({ author = "Oleg"; created = "2026-11-18T18:50"; body = "Fine for now, let's watch the Datadog connections graph." } : World.Gitlab.note) ];
              created = "2026-11-18T18:30";
              updated = "2026-11-18T19:02";
            }
              : World.Gitlab.merge_request);
            ({
              iid = 29;
              title = "Datadog monitor: 5xx on /api/posts";
              author = "Oleg";
              state = World.Gitlab.Merged;
              source = "infra/posts-5xx-monitor";
              target = "main";
              issue = "TAX-131";
              description = "Pages the on-call when more than 5% of /api/posts requests answer 5xx for 5 minutes.";
              labels = [ "monitoring" ];
              reviewers = [ "Igor" ];
              approved_by = [ "Igor" ];
              changes = [ ({ path = "terraform/datadog/monitors.tf"; additions = 14; deletions = 0; patch = "@@ -40,3 +40,17 @@\n+resource \"datadog_monitor\" \"posts_5xx\" {\n+  name    = \"api: 5xx on /api/posts > 5%\"\n+  type    = \"query alert\"\n+  query   = \"sum(last_5m):sum:trace.next.request.errors{resource_name:/api/posts}.as_count() / sum:trace.next.request.hits{resource_name:/api/posts}.as_count() > 0.05\"\n+  message = \"@pagerduty-taxonomy-api\"\n+}\n" } : World.Gitlab.change) ];
              notes = [  ];
              created = "2026-11-19T08:05";
              updated = "2026-11-19T08:20";
            }
              : World.Gitlab.merge_request);
            ({
              iid = 28;
              title = "Postmark templates in preview environments";
              author = "Misha";
              state = World.Gitlab.Opened;
              source = "infra/postmark-preview";
              target = "main";
              issue = "TAX-133";
              description = "Sets POSTMARK_SIGN_IN_TEMPLATE and POSTMARK_ACTIVATION_TEMPLATE for the preview target so magic links work there.";
              labels = [ "terraform" ];
              reviewers = [ "Igor" ];
              approved_by = [  ];
              changes = [ ({ path = "terraform/vercel/env.tf"; additions = 6; deletions = 0; patch = "@@ -40,3 +40,9 @@\n+resource \"vercel_project_environment_variable\" \"postmark_sign_in_template\" {\n+  project_id = vercel_project.taxonomy.id\n+  key        = \"POSTMARK_SIGN_IN_TEMPLATE\"\n+  value      = var.postmark_sign_in_template\n+  target     = [\"preview\"]\n+}\n" } : World.Gitlab.change) ];
              notes = [ ({ author = "Igor"; created = "2026-11-19T09:20"; body = "Can production and preview share the template ids?" } : World.Gitlab.note) ];
              created = "2026-11-19T09:10";
              updated = "2026-11-19T09:20";
            }
              : World.Gitlab.merge_request);
            ({
              iid = 27;
              title = "Cloudflare cache rule for /api/og";
              author = "Lena";
              state = World.Gitlab.Opened;
              source = "infra/og-cache";
              target = "main";
              issue = "TAX-137";
              description = "Caches OG images at the edge for a day, keyed by heading, type and mode.";
              labels = [ "cloudflare" ];
              reviewers = [ "Igor" ];
              approved_by = [  ];
              changes = [ ({ path = "terraform/cloudflare/rules.tf"; additions = 11; deletions = 0; patch = "@@ -12,3 +12,14 @@\n+resource \"cloudflare_ruleset\" \"og_cache\" {\n+  zone_id = var.zone_id\n+  name    = \"Cache /api/og\"\n+  kind    = \"zone\"\n+  phase   = \"http_request_cache_settings\"\n+}\n" } : World.Gitlab.change) ];
              notes = [  ];
              created = "2026-11-19T08:58";
              updated = "2026-11-19T09:05";
            }
              : World.Gitlab.merge_request);
            ({
              iid = 26;
              title = "Run prisma migrate deploy after vercel build";
              author = "Igor";
              state = World.Gitlab.Opened;
              source = "infra/migrate-after-build";
              target = "main";
              issue = "TAX-131";
              description = "The deploy job migrated the database before the build, so a failed build left production on the old Prisma client with the new schema (migration 20261118083500). Build first, migrate second.";
              labels = [ "ci"; "incident" ];
              reviewers = [ "Anya"; "Misha" ];
              approved_by = [  ];
              changes = [ ({ path = "ci/deploy.yml"; additions = 4; deletions = 4; patch = "@@ -18,10 +18,10 @@ deploy-production:\n   stage: apply-production\n   script:\n-    - npx prisma migrate deploy\n-    - vercel build --prod\n+    - vercel build --prod\n+    - npx prisma migrate deploy\n     - vercel deploy --prebuilt --prod\n" } : World.Gitlab.change) ];
              notes = [ ({ author = "Anya"; created = "2026-11-19T09:44"; body = "This is the action item from the postmortem. Misha, please review today." } : World.Gitlab.note) ];
              created = "2026-11-19T09:38";
              updated = "2026-11-19T09:44";
            }
              : World.Gitlab.merge_request);
          ];
        pipelines =
          [
            ({
              id = 5214;
              branch = "infra/migrate-after-build";
              status = World.Gitlab.Running;
              seconds = 80;
              author = "Igor";
              created = "2026-11-19T09:40";
              jobs = [ ({ id = 52140; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 26; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52141; name = "plan"; stage = "plan"; status = World.Gitlab.Running; seconds = 54; log = [ "$ make plan" ] } : World.Gitlab.job); ({ id = 52142; name = "apply-production"; stage = "apply-production"; status = World.Gitlab.Created; seconds = 0; log = [  ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
            ({
              id = 5213;
              branch = "infra/stripe-price-env";
              status = World.Gitlab.Failed;
              seconds = 130;
              author = "Igor";
              created = "2026-11-19T09:31";
              jobs = [ ({ id = 52130; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 32; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52131; name = "plan"; stage = "plan"; status = World.Gitlab.Success; seconds = 32; log = [ "$ make plan"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52132; name = "apply-production"; stage = "apply-production"; status = World.Gitlab.Failed; seconds = 66; log = [ "$ terraform apply -auto-approve tfplan"; "vercel_project_environment_variable.stripe_pro_price_id: Creating..."; "Error: Error creating project environment variable: 403 forbidden - token lacks the env:write scope"; "  with vercel_project_environment_variable.stripe_pro_price_id,"; "  on terraform/vercel/env.tf line 17"; "ERROR: Job failed: exit code 1" ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
            ({
              id = 5212;
              branch = "infra/postmark-preview";
              status = World.Gitlab.Success;
              seconds = 95;
              author = "Misha";
              created = "2026-11-19T09:18";
              jobs = [ ({ id = 52120; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 31; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52121; name = "plan"; stage = "plan"; status = World.Gitlab.Success; seconds = 64; log = [ "$ make plan"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52122; name = "apply-production"; stage = "apply-production"; status = World.Gitlab.Skipped; seconds = 0; log = [  ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
            ({
              id = 5211;
              branch = "infra/og-cache";
              status = World.Gitlab.Success;
              seconds = 70;
              author = "Lena";
              created = "2026-11-19T09:05";
              jobs = [ ({ id = 52110; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 23; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52111; name = "plan"; stage = "plan"; status = World.Gitlab.Success; seconds = 47; log = [ "$ make plan"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52112; name = "apply-production"; stage = "apply-production"; status = World.Gitlab.Skipped; seconds = 0; log = [  ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
            ({
              id = 5210;
              branch = "main";
              status = World.Gitlab.Success;
              seconds = 210;
              author = "Igor";
              created = "2026-11-19T08:30";
              jobs = [ ({ id = 52100; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 52; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52101; name = "plan"; stage = "plan"; status = World.Gitlab.Success; seconds = 52; log = [ "$ make plan"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52102; name = "apply-production"; stage = "apply-production"; status = World.Gitlab.Success; seconds = 106; log = [ "$ make apply-production"; "Job succeeded" ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
            ({
              id = 5209;
              branch = "infra/posts-5xx-monitor";
              status = World.Gitlab.Success;
              seconds = 120;
              author = "Oleg";
              created = "2026-11-19T08:20";
              jobs = [ ({ id = 52090; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 30; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52091; name = "plan"; stage = "plan"; status = World.Gitlab.Success; seconds = 30; log = [ "$ make plan"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52092; name = "apply-production"; stage = "apply-production"; status = World.Gitlab.Success; seconds = 60; log = [ "$ make apply-production"; "Job succeeded" ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
            ({
              id = 5208;
              branch = "infra/pgbouncer-pool";
              status = World.Gitlab.Success;
              seconds = 180;
              author = "Igor";
              created = "2026-11-18T19:02";
              jobs = [ ({ id = 52080; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 45; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52081; name = "plan"; stage = "plan"; status = World.Gitlab.Success; seconds = 45; log = [ "$ make plan"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52082; name = "apply-production"; stage = "apply-production"; status = World.Gitlab.Success; seconds = 90; log = [ "$ make apply-production"; "Job succeeded" ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
            ({
              id = 5207;
              branch = "main";
              status = World.Gitlab.Canceled;
              seconds = 41;
              author = "Igor";
              created = "2026-11-18T18:40";
              jobs = [ ({ id = 52070; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 10; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52071; name = "plan"; stage = "plan"; status = World.Gitlab.Success; seconds = 10; log = [ "$ make plan"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 52072; name = "apply-production"; stage = "apply-production"; status = World.Gitlab.Canceled; seconds = 21; log = [  ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
          ];
        issues =
          [
            ({
              iid = 18;
              title = "CI token cannot write Vercel production variables";
              state = World.Gitlab.Issue_opened;
              author = "Igor";
              assignee = Some "Igor";
              labels = [ "ci"; "incident" ];
              created = "2026-11-19T09:34";
              description = "VERCEL_API_TOKEN in the CI variables has the env:read scope only, so apply-production fails with 403 on vercel_project_environment_variable. Blocks !31 and TAX-131.";
              notes = [ ({ author = "Oleg"; created = "2026-11-19T09:35"; body = "Seen in pipeline #5213." } : World.Gitlab.note) ];
            }
              : World.Gitlab.issue);
            ({
              iid = 17;
              title = "Deploy job migrates before it builds";
              state = World.Gitlab.Issue_opened;
              author = "Anya";
              assignee = Some "Igor";
              labels = [ "ci"; "incident" ];
              created = "2026-11-19T09:30";
              description = "prisma migrate deploy ran at 08:35 (20261118083500), the Vercel build dpl_9Kx2mT then failed. Swap the steps, see !26.";
              notes = [  ];
            }
              : World.Gitlab.issue);
            ({
              iid = 16;
              title = "Preview deployments miss the Postmark templates";
              state = World.Gitlab.Issue_opened;
              author = "Oleg";
              assignee = Some "Misha";
              labels = [ "terraform" ];
              created = "2026-11-13T12:10";
              description = "sendVerificationRequest throws Missing template id on previews, Jira TAX-133. See !28.";
              notes = [  ];
            }
              : World.Gitlab.issue);
            ({
              iid = 15;
              title = "Rotate the Datadog API key";
              state = World.Gitlab.Issue_opened;
              author = "Oleg";
              assignee = None;
              labels = [ "monitoring" ];
              created = "2026-11-10T10:00";
              description = "The key is a year old.";
              notes = [  ];
            }
              : World.Gitlab.issue);
            ({
              iid = 14;
              title = "pgbouncer runs out of connections under load";
              state = World.Gitlab.Issue_closed;
              author = "Igor";
              assignee = Some "Igor";
              labels = [ "helm" ];
              created = "2026-11-18T18:20";
              description = "Pool of 20 was exhausted during the posts API incident. Fixed by !30.";
              notes = [ ({ author = "Igor"; created = "2026-11-18T19:05"; body = "Merged and rolled out." } : World.Gitlab.note) ];
            }
              : World.Gitlab.issue);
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
      {
        World.Datadog.monitors =
          [
            (5101, "api: 5xx on /api/posts > 5%", "api", "sum(last_5m):trace.next.request.errors{service:api,resource_name:get_/api/posts} / hits > 0.05", "P1", "08:52");
            (5102, "api: Prisma P2022 errors", "api", "logs(\"P2022\").index(\"*\").rollup(\"count\").last(\"5m\") > 20", "P2", "08:53");
            (5103, "api: PATCH /api/posts/[postId] p95 > 1s", "api", "p95(last_10m):trace.next.request.duration{resource_name:patch_/api/posts/_postid_} > 1", "P3", "09:10");
            (5104, "webhooks: Stripe signature failures", "webhooks", "sum(last_15m):stripe.webhook.signature_failed{env:prod} > 5", "P2", "yesterday 21:15");
            (5105, "web: LCP p75 > 2.5s on /dashboard", "web", "p75(last_30m):rum.lcp{view:/dashboard} > 2500", "P3", "2 days ago");
            (5106, "db: pgbouncer clients waiting > 30", "db", "max(last_5m):pgbouncer.pools.cl_waiting{env:prod} > 30", "P2", "09:02");
          ];
        statuses = [ (5101, "Alert"); (5102, "Alert"); (5103, "Warn"); (5104, "OK"); (5105, "OK"); (5106, "Alert") ];
        metrics =
          ( ( [ "error"; "5xx"; "posts"; "api" ],
              "sum:trace.next.request.errors{service:api,resource_name:get_/api/posts}.as_rate() / hits * 100",
              "%",
              [ 0.3; 0.2; 0.3; 0.4; 0.3; 0.2; 0.3; 0.4; 0.3; 14.8; 38.2; 41.5; 40.9; 39.7; 42.3; 40.1; 37.8; 36.2; 35.9; 34.4; 33.8; 30.2; 28.7; 27.9 ] ),
            [
              ( [ "latency"; "p95"; "prisma"; "db" ],
                "p95:prisma.query.duration{service:api,env:prod}",
                "ms",
                [ 38.; 41.; 40.; 42.; 39.; 44.; 43.; 40.; 45.; 180.; 640.; 910.; 1220.; 1310.; 1280.; 1190.; 1050.; 980.; 940.; 870.; 820.; 760.; 700.; 690. ] );
              ( [ "rps"; "hits"; "requests" ],
                "sum:trace.next.request.hits{service:api}.as_rate()",
                "req/s",
                [ 42.; 45.; 49.; 53.; 58.; 61.; 66.; 70.; 74.; 79.; 88.; 96.; 101.; 99.; 104.; 108.; 112.; 109.; 115.; 118.; 121.; 119.; 124.; 127. ] );
            ] );
        logs =
          [
            ("09:41", "api", "error", "PrismaClientKnownRequestError P2022: The column `posts.authorId` does not exist in the current database. GET /api/posts");
            ("09:40", "api", "error", "PrismaClientKnownRequestError P2022 in verifyCurrentUserHasAccessToPost, PATCH /api/posts/clp8x2k0a0001");
            ("09:38", "web", "warn", "Hydration mismatch in ThemeProvider: server light, client dark");
            ("09:35", "webhooks", "info", "POST /api/webhooks/stripe 200 invoice.payment_succeeded");
            ("09:31", "db", "warn", "pgbouncer: 38 clients waiting, pool size 40");
            ("09:20", "billing", "warn", "Two active subscriptions for customer cus_PaperplaneRita (TAX-138)");
            ("09:06", "api", "error", "StripeInvalidRequestError: No such subscription: 'sub_1OdTest42' in BillingPage");
            ("08:58", "api", "error", "PrismaClientKnownRequestError P2022: The column `posts.authorId` does not exist in the current database. GET /api/posts");
            ("08:41", "deploy", "info", "prisma migrate deploy: applied 20261118083500_posts_author_id_snake_case");
          ];
      };
    pagerduty =
      {
        World.Pagerduty.incidents =
          [
            ("Q3TAX8P1", "[Datadog] api: 5xx on /api/posts > 5%", "api", "high", "08:52", "Igor");
            ("Q3TAX6S2", "[Sentry] TAXONOMY-4F PrismaClientKnownRequestError in GET /api/posts", "api", "high", "08:55", "Igor");
            ("Q3TAX7D4", "[Datadog] db: pgbouncer clients waiting > 30", "db", "low", "09:02", "Igor");
            ("Q3TAX4V9", "[Vercel] Production deployment failed on taxonomy", "web", "high", "08:44", "Igor");
            ("Q3TAX5B3", "[Sentry] TAXONOMY-3Z StripeInvalidRequestError in BillingPage", "billing", "low", "09:07", "Misha");
            ("Q3TAX3W1", "webhooks: Stripe signature failures", "webhooks", "high", "yesterday 21:15", "Igor");
            ("Q3TAX2K8", "web: LCP p75 > 2.5s on /dashboard", "web", "low", "yesterday 03:10", "Misha");
          ];
        statuses =
          [
            ("Q3TAX8P1", "triggered");
            ("Q3TAX6S2", "triggered");
            ("Q3TAX7D4", "acknowledged");
            ("Q3TAX4V9", "acknowledged");
            ("Q3TAX5B3", "triggered");
            ("Q3TAX3W1", "resolved");
            ("Q3TAX2K8", "resolved");
          ];
        oncalls =
          [
            ("Taxonomy: backend", 1, "Igor", "16.11 10:00", "23.11 10:00");
            ("Taxonomy: backend", 2, "Misha", "16.11 10:00", "23.11 10:00");
            ("Taxonomy: frontend", 1, "Misha", "16.11 10:00", "23.11 10:00");
            ("Taxonomy: frontend", 2, "Igor", "16.11 10:00", "23.11 10:00");
            ("Taxonomy: release QA", 1, "Oleg", "18.11 09:00", "21.11 09:00");
            ("Taxonomy: escalation", 3, "Anya", "01.11 00:00", "01.12 00:00");
          ];
      };
    grafana =
      {
        World.Grafana.dashboards =
          [
            ("tax-api", "API: RED metrics for /api/*", "Taxonomy", [ "api"; "sre" ]);
            ("tax-posts", "Posts: created, updated, published", "Taxonomy", [ "posts" ]);
            ("tax-billing", "Billing: Stripe checkout and webhooks", "Taxonomy", [ "billing"; "stripe" ]);
            ("tax-db", "Postgres and pgbouncer", "Infrastructure", [ "db" ]);
            ("tax-release", "Release 1.4: rollout", "Releases", [ "release"; "1.4" ]);
            ("tax-web", "Web vitals: dashboard and editor", "Taxonomy", [ "web" ]);
            ("tax-business", "Signups and PRO subscriptions", "Business", [ "pro" ]);
          ];
        queries =
          ( ([ "post" ], "sum(rate(taxonomy_posts_created_total[5m])) * 60", "posts/min", [ 18.; 21.; 24.; 26.; 29.; 9.; 2.; 1.; 1.; 2.; 1.; 1. ]),
            [
              ( [ "5xx"; "error"; "api" ],
                "sum(rate(http_requests_total{service=\"api\",code=~\"5..\"}[5m]))",
                "req/s",
                [ 0.1; 0.1; 0.2; 0.1; 0.2; 18.4; 31.2; 33.9; 32.6; 30.8; 29.4; 27.7 ] );
              ([ "pro"; "subscription" ], "sum(taxonomy_pro_subscriptions)", "subscriptions", [ 412.; 412.; 413.; 413.; 414.; 414.; 415.; 416.; 416.; 417.; 418.; 418. ]);
            ] );
        rules =
          [
            ("ar-api-5xx", "api 5xx > 1 req/s", "firing", "api", "5m");
            ("ar-posts-drop", "Fewer than 5 posts per minute", "firing", "api", "10m");
            ("ar-pgbouncer-waiting", "pgbouncer clients waiting > 30", "firing", "db", "5m");
            ("ar-webhook-lag", "Stripe webhook lag > 60 s", "pending", "webhooks", "10m");
            ("ar-og-latency", "OG image p95 > 2 s", "pending", "web", "15m");
            ("ar-dashboard-lcp", "Dashboard LCP > 2.5 s", "normal", "web", "30m");
          ];
      };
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
