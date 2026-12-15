let world =
  {
    World.slack =
      (let anya = "U01" and igor = "U02" and lena = "U03" and misha = "U04" and oleg = "U05" and sentry = "U06" in
       let post clock user text reactions = { World.Slack.ts = World.Slack.at clock; user; text; reactions } in
       let reacted emoji users = { World.Slack.emoji; users } in
       let message ?(replies = []) clock user text reactions = { World.Slack.post = post clock user text reactions; replies } in
       let person id handle real_name title status =
         { World.Slack.id; handle; real_name; title; email = handle ^ "@kaiten.example"; tz = "Europe/Moscow"; status; member = World.Slack.Person }
       in
       {
         World.Slack.me = anya;
         users =
           [
             person anya "anya" "Anya Volkova" "Team lead" "Release 2.4";
             person igor "igor" "Igor Smirnov" "Backend engineer" "Reviewing SBP";
             person lena "lena" "Lena Popova" "Designer" "";
             person misha "misha" "Misha Kuznetsov" "Mobile engineer" "Fixing iOS push";
             person oleg "oleg" "Oleg Fedorov" "QA engineer" "";
             { id = sentry; handle = "sentry"; real_name = "Sentry"; title = "App"; email = ""; tz = "UTC"; status = ""; member = World.Slack.Bot };
           ];
         channels =
           [
             {
               id = "C01";
               name = "kaiten-dev";
               topic = "Kaiten development. Release 2.4 ships Friday";
               purpose = "Engineering chatter";
               visibility = World.Slack.Public;
               unread = 2;
               messages =
                 [
                   message "09:12" anya "Morning! Reminder: release 2.4 ships Friday, code freeze Thursday at 18:00" [ reacted "+1" [ igor; lena; misha; oleg ] ]
                     ~replies:[ post "09:14" igor "Noted" []; post "09:15" misha "Push fix goes in before the freeze" [] ];
                   message "09:40" igor "KAI-104 (SBP payments) is almost done, waiting for a review on PR #212" []
                     ~replies:[ post "09:45" anya "Taking it" [] ];
                   message "10:05" oleg "Cart crashes on staging when the address is empty, filed KAI-111" [ reacted "eyes" [ igor; anya ] ]
                     ~replies:[ post "10:07" igor "Looks like the profile migration" []; post "10:09" oleg "Repro: new user, skip the address step" [] ];
                   message "10:31" misha "Fixing iOS push notifications, will pick up KAI-108 after lunch" [];
                   message "11:02" igor "Sentry keeps throwing TypeError in checkout.ts. Is it the same bug as KAI-111?" []
                     ~replies:[ post "11:04" oleg "Same stack, checkout.ts:88" []; post "11:05" igor "Then one fix" [] ];
                   message "11:15" anya "Let's decide at standup what we cut from 2.4. KAI-109 is in question" [ reacted "pray" [ igor; lena; oleg ] ]
                     ~replies:[ post "11:17" misha "Cut it, it needs a new endpoint" [] ];
                 ];
             };
             {
               id = "C02";
               name = "design";
               topic = "Mockups, reviews, onboarding";
               purpose = "Design reviews";
               visibility = World.Slack.Public;
               unread = 0;
               messages =
                 [
                   message "10:00" lena "New onboarding screens are in Miro, board \"Onboarding: user journey\"" [ reacted "fire" [ anya; misha; oleg ] ]
                     ~replies:[ post "10:02" anya "Great" [] ];
                   message "10:20" anya "Do we really need the address step before the catalog?" []
                     ~replies:[ post "10:22" igor "The catalog depends on it" []; post "10:24" lena "See below" [] ];
                   message "10:44" lena "Yes, we can't show restaurants without an address. But we could auto-detect it" [];
                 ];
             };
             {
               id = "C03";
               name = "incidents";
               topic = "Prod is on fire? Post here";
               purpose = "Alerts";
               visibility = World.Slack.Public;
               unread = 1;
               messages =
                 [
                   message "08:55" sentry "🔴 TypeError: Cannot read properties of undefined (reading 'street') — checkout.ts:88, 312 events" []
                     ~replies:[ post "08:57" igor "Mine" []; post "08:58" anya "Thanks" []; post "09:00" oleg "Staging too" []; post "09:02" igor "Profile migration" [] ];
                   message "09:03" igor "Looking. Seems like an empty address after the profile migration" [ reacted "eyes" [ anya ] ];
                 ];
             };
           ];
       });
    atlassian = { World.Atlassian.cloud = "2b9e7d40-1c5a-4f8e-8d36-5e1f0a9b7c22"; url = "https://kaiten.atlassian.net"; name = "kaiten" };
    jira =
      {
        World.Jira.project = ("KAI", "Kaiten");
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
            { World.Jira.id = 12; name = "KAI Sprint 13"; state = World.Jira.Closed; goal = "Catalog filters"; starts = "2026-10-26T09:00"; ends = "2026-11-06T18:00" };
            { World.Jira.id = 13; name = "KAI Sprint 14"; state = World.Jira.Active; goal = "Release 2.4: SBP payments and the new onboarding"; starts = "2026-11-09T09:00"; ends = "2026-11-20T18:00" };
            { World.Jira.id = 14; name = "KAI Sprint 15"; state = World.Jira.Future; goal = "Release 2.5: reorder and address auto-detection"; starts = "2026-11-23T09:00"; ends = "2026-12-04T18:00" };
          ];
        issues =
          [
            {
              World.Jira.key = "KAI-101";
              kind = "Story";
              summary = "Restaurant catalog: cuisine filter";
              status = "Done";
              assignee = Some "Igor";
              reporter = "Anya";
              priority = "Medium";
              points = Some 5;
              sprint = Some 13;
              labels = [ "catalog" ];
              created = "2026-11-02T10:00";
              updated = "2026-11-12T16:00";
              description = "Filter the catalog by cuisine on the restaurants screen. Merged in PR #209.";
              comments = [  ];
            };
            {
              World.Jira.key = "KAI-104";
              kind = "Story";
              summary = "SBP payments";
              status = "In Review";
              assignee = Some "Igor";
              reporter = "Anya";
              priority = "High";
              points = Some 8;
              sprint = Some 13;
              labels = [ "payments" ];
              created = "2026-11-03T11:00";
              updated = "2026-11-18T15:00";
              description = "Pay with SBP via a deeplink to the bank, refunds through the bank API. PR #212.";
              comments = [ { World.Jira.author = "Igor"; created = "2026-11-18T15:00"; body = "PR #212 is ready, refunds tested against the bank sandbox." } ];
            };
            {
              World.Jira.key = "KAI-105";
              kind = "Story";
              summary = "Onboarding: new screens";
              status = "In Progress";
              assignee = Some "Lena";
              reporter = "Anya";
              priority = "High";
              points = Some 5;
              sprint = Some 13;
              labels = [ "onboarding" ];
              created = "2026-11-04T09:00";
              updated = "2026-11-18T12:00";
              description = "Welcome → Address → Catalog → First order, from the Figma file \"Kaiten — Onboarding 2.4\".";
              comments = [  ];
            };
            {
              World.Jira.key = "KAI-107";
              kind = "Task";
              summary = "Onboarding funnel analytics";
              status = "To Do";
              assignee = Some "Anya";
              reporter = "Anya";
              priority = "Medium";
              points = Some 3;
              sprint = Some 13;
              labels = [ "onboarding" ];
              created = "2026-11-05T10:00";
              updated = "2026-11-05T10:00";
              description = "PostHog events for every onboarding step, to see where people drop off.";
              comments = [  ];
            };
            {
              World.Jira.key = "KAI-108";
              kind = "Bug";
              summary = "Push notifications not arriving on iOS 18";
              status = "In Progress";
              assignee = Some "Misha";
              reporter = "Oleg";
              priority = "High";
              points = Some 3;
              sprint = Some 13;
              labels = [ "ios" ];
              created = "2026-11-10T09:00";
              updated = "2026-11-18T17:00";
              description = "APNs tokens don't register since iOS 18. Sentry S-860.";
              comments = [  ];
            };
            {
              World.Jira.key = "KAI-109";
              kind = "Story";
              summary = "One-tap reorder";
              status = "To Do";
              assignee = Some "Misha";
              reporter = "Anya";
              priority = "Low";
              points = Some 5;
              sprint = Some 14;
              labels = [ "orders" ];
              created = "2026-11-06T10:00";
              updated = "2026-11-17T10:00";
              description = "A Reorder button in the order history. Candidate to move to 2.5.";
              comments = [  ];
            };
            {
              World.Jira.key = "KAI-111";
              kind = "Bug";
              summary = "Cart crashes when the address is empty";
              status = "To Do";
              assignee = Some "Igor";
              reporter = "Oleg";
              priority = "Critical";
              points = Some 2;
              sprint = Some 13;
              labels = [ "checkout" ];
              created = "2026-11-19T08:55";
              updated = "2026-11-19T09:03";
              description = "checkout.ts:88 reads address.street when the address is null after the profile migration. Sentry S-881.";
              comments = [ { World.Jira.author = "Igor"; created = "2026-11-19T09:03"; body = "Looking. Seems like an empty address after the profile migration." } ];
            };
            {
              World.Jira.key = "KAI-112";
              kind = "Task";
              summary = "Address auto-detection";
              status = "To Do";
              assignee = Some "Lena";
              reporter = "Anya";
              priority = "Medium";
              points = Some 3;
              sprint = Some 14;
              labels = [ "onboarding" ];
              created = "2026-11-07T10:00";
              updated = "2026-11-07T10:00";
              description = "Fill in the address from geolocation at the address step; design the location-denied screen.";
              comments = [  ];
            };
            {
              World.Jira.key = "KAI-113";
              kind = "Bug";
              summary = "Double charge on payment retry";
              status = "Testing";
              assignee = Some "Oleg";
              reporter = "Oleg";
              priority = "Critical";
              points = Some 3;
              sprint = Some 13;
              labels = [ "payments" ];
              created = "2026-11-17T14:00";
              updated = "2026-11-18T16:00";
              description = "Retrying a failed payment captures the order twice. Stripe shows the duplicate for order #1049.";
              comments = [  ];
            };
            {
              World.Jira.key = "KAI-114";
              kind = "Task";
              summary = "Courier tracking map: clustering";
              status = "To Do";
              assignee = None;
              reporter = "Misha";
              priority = "Low";
              points = None;
              sprint = None;
              labels = [ "map" ];
              created = "2026-11-15T10:00";
              updated = "2026-11-15T10:00";
              description = "Cluster couriers on the tracking map when more than 20 are visible.";
              comments = [  ];
            };
          ];
      };
    miro =
      {
        World.Miro.boards = [ ("B1", "Sprint 13 retro"); ("B2", "Onboarding: user journey") ];
        items =
          [
            ("B1", "f1", "frame", "What went well", "gray", 0, 0, 300, 420, "");
            ("B1", "f2", "frame", "What slowed us down", "gray", 340, 0, 300, 420, "");
            ("B1", "f3", "frame", "Action items", "gray", 680, 0, 300, 420, "");
            ("B1", "s1", "sticky", "Shipped the catalog fast", "green", 20, 60, 120, 90, "f1");
            ("B1", "s2", "sticky", "Reviews got faster", "green", 160, 60, 120, 90, "f1");
            ("B1", "s3", "sticky", "Staging went down 3 times", "red", 360, 60, 120, 90, "f2");
            ("B1", "s4", "sticky", "SBP requirements kept changing", "red", 500, 60, 120, 90, "f2");
            ("B1", "s5", "sticky", "Staging monitoring: Igor", "yellow", 700, 60, 120, 90, "f3");
            ("B1", "s6", "sticky", "Freeze one day before release", "yellow", 840, 60, 120, 90, "f3");
            ("B2", "o1", "sticky", "Welcome", "blue", 0, 0, 140, 90, "");
            ("B2", "o2", "sticky", "Address", "blue", 180, 0, 140, 90, "");
            ("B2", "o3", "sticky", "Catalog", "blue", 360, 0, 140, 90, "");
            ("B2", "o4", "sticky", "First order", "blue", 540, 0, 140, 90, "");
            ("B2", "o5", "sticky", "Auto-detect address? (KAI-112)", "yellow", 180, 130, 140, 90, "");
          ];
      };
    github =
      (let pull number title author state head labels requested reviews created body =
         {
           World.Github.number;
           title;
           author;
           state;
           head;
           base = "main";
           labels;
           assignees = [ author ];
           requested;
           milestone = Some "2.4";
           created;
           body;
           commits = [ { World.Github.sha = World.Github.sha title; message = title; author; date = created; files = [] } ];
           files = [];
           reviews;
           threads = [];
           comments = [];
         }
       in
       let run id number branch pull progress =
         {
           World.Github.id;
           workflow = 1;
           number;
           title = branch;
           branch;
           sha = World.Github.sha branch;
           event = (match pull with Some _ -> "pull_request" | None -> "push");
           actor = "igor";
           started = "2026-11-18T09:00:00Z";
           progress;
           pull;
         }
       in
       {
         World.Github.repository = "kaiten/app";
         me = "anya";
         description = "Kaiten: order sushi from the restaurants nearby";
         homepage = "https://kaiten.app";
         topics = [ "ocaml"; "mobile"; "payments" ];
         stars = 48;
         forks = 3;
         watchers = 6;
         default_branch = "main";
         branches = [ ("main", World.Github.sha "main", `Protected) ];
         tags = [];
         commits = [];
         labels = [ ("bug", "d73a4a", "Something isn't working"); ("enhancement", "a2eeef", "New feature or request") ];
         collaborators = [ ("anya", "admin"); ("igor", "write"); ("lena", "write"); ("misha", "write"); ("oleg", "write") ];
         issues = [];
         pulls =
           [
             pull 212 "SBP: payments and refunds" "igor" World.Github.Ready "fix/sbp-payments" [ "enhancement" ] [ "misha" ]
               [ { World.Github.reviewer = "lena"; verdict = World.Github.Approved; at = "2026-11-18T09:20:00Z"; body = "" } ]
               "2026-11-17T15:00:00Z" "SBP payments and refunds, KAI-104.";
             pull 215 "Onboarding: screens 1–3" "lena" World.Github.Ready "feat/onboarding-screens" [ "enhancement" ] [] [] "2026-11-18T09:20:00Z"
               "Onboarding screens 1 to 3, KAI-105.";
             pull 216 "Fix push notifications on iOS 18" "misha" World.Github.Draft "fix/ios-push" [ "bug" ] [] [] "2026-11-18T09:40:00Z"
               "Push notifications on iOS 18, KAI-108.";
             pull 209 "Cuisine filter" "igor" (World.Github.Merged { by = "anya"; at = "2026-11-16T12:00:00Z" }) "feat/cuisine-filter" [ "enhancement" ] [] []
               "2026-11-15T10:00:00Z" "Cuisine filter, KAI-101.";
           ];
         workflows = [ { World.Github.id = 1; name = "CI"; path = ".github/workflows/ci.yml" } ];
         runs =
           [
             run 7101 101 "feat/onboarding-screens" (Some 215) (World.Github.Completed World.Github.Failure);
             run 7100 100 "fix/sbp-payments" (Some 212) (World.Github.Completed World.Github.Success);
             run 7099 99 "fix/ios-push" (Some 216) World.Github.In_progress;
           ];
         jobs = [];
         checks = [];
         artifacts = [];
         releases = [];
         notifications = [];
         categories = [];
         discussions = [];
         project = { World.Github.number = 1; title = "Kaiten 2.4"; about = ""; statuses = [ "Todo"; "In progress"; "Done" ]; priorities = []; cards = [] };
       });
    calendar =
      (let guest name = { World.Calendar.email = String.lowercase_ascii name ^ "@kaiten.example"; name; response = World.Calendar.Accepted } in
       let team = List.map guest [ "Anya"; "Igor"; "Lena"; "Misha"; "Oleg" ] in
       let event id day start finish summary location attendees description =
         {
           World.Calendar.id;
           calendar = "anya@kaiten.example";
           summary;
           description;
           location;
           start = Printf.sprintf "2026-11-%sT%s:00" day start;
           finish = Printf.sprintf "2026-11-%sT%s:00" day finish;
           organizer = "anya@kaiten.example";
           attendees;
           conference = (if location = "Zoom" then "https://zoom.us/j/8641" ^ id else "");
         }
       in
       {
         World.Calendar.me = "anya@kaiten.example";
         time_zone = "Europe/Moscow";
         calendars = ({ id = "anya@kaiten.example"; summary = "Anya Volkova"; description = "Primary calendar" }, []);
         events =
           [
             event "0021" "18" "10:00" "10:15" "Kaiten standup" "Zoom" team "Who is doing what, release 2.4 blockers.";
             event "0031" "18" "12:00" "13:00" "Onboarding review" "Wasabi meeting room" [ guest "Lena"; guest "Anya" ] "New onboarding screens.";
             event "0022" "18" "15:00" "15:30" "2.5 grooming" "Zoom" [ guest "Anya"; guest "Igor"; guest "Misha" ] "KAI-112, KAI-109, KAI-107.";
             event "0023" "18" "17:30" "18:00" "Release 2.4 go/no-go" "Zoom" team "KAI-111 and KAI-113.";
             event "0024" "19" "11:00" "11:45" "SBP pilot with Voskhod bank" "Zoom" [ guest "Igor"; guest "Anya" ] "Production merchant ID and fees.";
           ];
       });
    sentry =
      (let frame file call line column code = { World.Sentry.file; call; line; column; code; before = []; after = [] } in
       let address =
         { World.Sentry.sha = "71c0e9a4d2b8f3e65a1c7d09b4e2f8a3c6d51e90"; message = "Checkout: delivery from the saved address (#208)"; author = "Igor"; date = "2026-11-16T14:05:00Z" }
       in
       {
         World.Sentry.organization = "kaiten";
         region = "https://de.sentry.io";
         project = "kaiten";
         tracker = "https://kaiten.atlassian.net";
         you = { id = "1000"; name = "You"; email = "you@kaiten.example" };
         members =
           [
             { id = "1001"; name = "Anya"; email = "anya@kaiten.example" };
             { id = "1002"; name = "Igor"; email = "igor@kaiten.example" };
             { id = "1003"; name = "Lena"; email = "lena@kaiten.example" };
             { id = "1004"; name = "Misha"; email = "misha@kaiten.example" };
             { id = "1005"; name = "Oleg"; email = "oleg@kaiten.example" };
           ];
         teams = [ ("web", "11"); ("mobile", "12") ];
         reporters = [ ("Pavel Orlov", "pavel@example.org", "Moscow"); ("Daria Kim", "daria.kim@example.org", "Kazan"); ("Ilya Sokolov", "ilya@example.org", "Saint Petersburg") ];
         issues =
           [
             {
               id = "S-881";
               title = "TypeError: Cannot read properties of undefined (reading 'street')";
               culprit = "src/checkout.ts in buildDelivery";
               level = Error;
               status = Unresolved;
               priority = High;
               assignee = Some "Igor";
               events = 312;
               users = 140;
               first_seen = "2026-11-18T08:21:00Z";
               last_seen = "2026-11-18T09:55:00Z";
               release = "kaiten@2.3.4";
               request = "POST https://kaiten.app/api/checkout";
               frames =
                 [
                   frame "src/routes/checkout.ts" "handler" 27 5 "  return placeOrder(await readOrder(req))";
                   frame "src/checkout.ts" "placeOrder" 142 12 "  const delivery = buildDelivery(order)";
                   frame "src/checkout.ts" "buildDelivery" 88 31 "  const street = order.address.street.trim()";
                 ];
               tags =
                 [
                   ("environment", [ ("production", 290); ("staging", 22) ]);
                   ("release", [ ("kaiten@2.3.4", 312) ]);
                   ("url", [ ("https://kaiten.app/api/checkout", 312) ]);
                   ("browser", [ ("Chrome 131", 170); ("Safari 18.1", 102); ("Yandex 24.10", 40) ]);
                 ];
               cause = Some "Orders placed before the address step have no address; buildDelivery reads order.address.street without a guard.";
               suspect = Some address;
               ticket = Some "KAI-111";
               notes = [ { author = "Igor"; time = "2026-11-18T09:02:00Z"; text = "Same as KAI-111, the empty address on staging." } ];
             };
             {
               id = "S-874";
               title = "PaymentTimeout: SBP gateway 504";
               culprit = "payments/sbp.ts in createQr";
               level = Error;
               status = Unresolved;
               priority = Medium;
               assignee = None;
               events = 48;
               users = 31;
               first_seen = "2026-11-17T12:40:00Z";
               last_seen = "2026-11-18T08:58:00Z";
               release = "kaiten@2.3.4";
               request = "POST https://kaiten.app/api/pay";
               frames =
                 [
                   frame "payments/index.ts" "pay" 63 9 "  return method === \"sbp\" ? createQr(order) : chargeCard(order)";
                   frame "payments/sbp.ts" "createQr" 41 11 "  const qr = await gateway.post(\"/qr\", { order, amount })";
                 ];
               tags = [ ("environment", [ ("production", 48) ]); ("release", [ ("kaiten@2.3.4", 48) ]); ("bank", [ ("Sber", 30); ("T-Bank", 18) ]) ];
               cause = None;
               suspect = None;
               ticket = Some "KAI-104";
               notes = [];
             };
             {
               id = "S-860";
               title = "Push token is not registered";
               culprit = "ios/PushService.swift in register(token:)";
               level = Warning;
               status = Unresolved;
               priority = Medium;
               assignee = Some "Misha";
               events = 1290;
               users = 610;
               first_seen = "2026-11-12T07:00:00Z";
               last_seen = "2026-11-18T09:57:00Z";
               release = "kaiten@2.3.3";
               request = "POST https://api.kaiten.app/v1/push/register";
               frames =
                 [
                   frame "ios/AppDelegate.swift" "application(_:didRegisterForRemoteNotificationsWithDeviceToken:)" 54 7 "PushService.shared.register(token: deviceToken)";
                   frame "ios/PushService.swift" "register(token:)" 120 9 "try await api.registerToken(token, platform: .ios)";
                 ];
               tags = [ ("environment", [ ("production", 1290) ]); ("release", [ ("kaiten@2.3.4", 820); ("kaiten@2.3.3", 470) ]); ("os", [ ("iOS 18.1", 1100); ("iOS 18.0", 190) ]) ];
               cause = None;
               suspect = None;
               ticket = Some "KAI-108";
               notes = [];
             };
           ];
         releases =
           [
             {
               version = "kaiten@2.4.0-rc1";
               created = "2026-11-18T07:30:00Z";
               released = None;
               commits = [];
               deploys = [ { environment = "staging"; started = "2026-11-18T07:31:00Z"; finished = "2026-11-18T07:39:00Z" } ];
             };
             {
               version = "kaiten@2.3.4";
               created = "2026-11-17T11:00:00Z";
               released = Some "2026-11-17T11:20:00Z";
               commits = [ address ];
               deploys = [ { environment = "production"; started = "2026-11-17T11:10:00Z"; finished = "2026-11-17T11:20:00Z" } ];
             };
             {
               version = "kaiten@2.3.3";
               created = "2026-11-11T10:00:00Z";
               released = Some "2026-11-11T10:15:00Z";
               commits = [];
               deploys = [ { environment = "production"; started = "2026-11-11T10:05:00Z"; finished = "2026-11-11T10:15:00Z" } ];
             };
           ];
       });
    notion =
      (let id n = Printf.sprintf "7c3a9e1b5d2f4a68b0e2c4d6f8a1%04d" n in
       let checklist = id 1 and research = id 2 and rota = id 3 and launch = id 50 in
       let page id title icon parent author edited properties blocks = { World.Notion.id; title; icon; parent; author; edited; properties; blocks } in
       let task n title status owner due =
         page (id (100 + n)) title "" (World.Notion.Row launch) owner "2026-11-19T07:00:00.000Z"
           [ ("Status", status); ("Owner", owner); ("date:Due:start", due); ("Jira", "KAI-113") ]
           [ World.Notion.Paragraph title ]
       in
       {
         World.Notion.pages =
           [
             page checklist "Release 2.4 checklist" "🚀" World.Notion.Workspace "Anya" "2026-11-18T18:00:00.000Z" []
               [
                 World.Notion.Paragraph "Release owner: Igor. Freeze Thursday 18:00, go/no-go Friday 17:30.";
                 World.Notion.Todo (`Checked, "APNs certificate renewed (MOB-32)");
                 World.Notion.Todo (`Unchecked, "iOS push registers again (KAI-108)");
                 World.Notion.Todo (`Unchecked, "Address step blocks Next on an empty field (KAI-111)");
                 World.Notion.Todo (`Unchecked, "TestFlight smoke test of 2.4");
                 World.Notion.Database launch;
               ];
             page research "Onboarding: research" "🧭" World.Notion.Workspace "Lena" "2026-11-16T11:00:00.000Z" []
               [
                 World.Notion.Paragraph "8 of 12 users drop off at the address step.";
                 World.Notion.Heading "Hypothesis";
                 World.Notion.Bullet "Detect the address from the location";
               ];
             page rota "Prod on-call rota" "📟" World.Notion.Workspace "Igor" "2026-11-11T09:00:00.000Z" []
               [ World.Notion.Table [ [ "Week"; "Primary" ]; [ "47"; "Igor" ]; [ "48"; "Misha" ] ] ];
             task 1 "Store copy for 2.4" "In progress" "Anya" "2026-11-19";
             task 2 "Store screenshots" "Not started" "Lena" "2026-11-19";
             task 3 "TestFlight smoke test" "Not started" "Oleg" "2026-11-20";
           ];
         databases =
           [
             {
               World.Notion.id = launch;
               source = "4d8b2f6a-1c3e-4a5b-9d7f-000000000050";
               title = "Launch tasks";
               parent = checklist;
               columns =
                 [
                   ("Name", World.Notion.Title);
                   ("Status", World.Notion.Status { to_do = [ "Not started" ]; in_progress = [ "In progress" ]; complete = [ "Done" ] });
                   ("Owner", World.Notion.Select [ "Anya"; "Igor"; "Lena"; "Misha"; "Oleg" ]);
                   ("Due", World.Notion.Date);
                   ("Jira", World.Notion.Text);
                 ];
             };
           ];
         discussions =
           [
             {
               World.Notion.id = "d1";
               page = checklist;
               anchor = "";
               state = `Open;
               comments = [ { World.Notion.author = "Igor"; created = "2026-11-18T18:30:00.000Z"; text = "Push fix is in review, MOB-31." } ];
             };
           ];
       });
    linear =
      {
        World.Linear.team = ("MOB", "Mobile");
        me = "Misha";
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
            { World.Linear.number = 11; name = "Cycle 11"; phase = World.Linear.Previous; starts = "2026-10-26"; ends = "2026-11-08" };
            { World.Linear.number = 12; name = "Cycle 12"; phase = World.Linear.Current; starts = "2026-11-09"; ends = "2026-11-22" };
            { World.Linear.number = 13; name = "Cycle 13"; phase = World.Linear.Next; starts = "2026-11-23"; ends = "2026-12-06" };
          ];
        projects =
          [
            { World.Linear.name = "Release 2.4"; lead = "Anya"; state = "started"; target = "2026-11-20"; summary = "SBP payments and the new onboarding." };
            { World.Linear.name = "Release 2.5"; lead = "Misha"; state = "planned"; target = "2026-12-04"; summary = "Reorder and address auto-detection." };
          ];
        issues =
          [
            {
              World.Linear.id = "MOB-31";
              title = "Push notifications not arriving on iOS 18";
              status = "In Progress";
              assignee = Some "Misha";
              priority = 1;
              project = Some "Release 2.4";
              cycle = Some 12;
              labels = [ "ios" ];
              created = "2026-11-10T09:00:00.000Z";
              updated = "2026-11-18T17:00:00.000Z";
              description = "Since the move to iOS 18, APNs tokens don't register. Sentry S-860, 1290 events. Jira KAI-108.";
              comments = [ { World.Linear.author = "Oleg"; created = "2026-11-18T17:00:00.000Z"; body = "Reproduced on two test devices." } ];
            };
            {
              World.Linear.id = "MOB-32";
              title = "Renew the APNs certificate";
              status = "Done";
              assignee = Some "Misha";
              priority = 2;
              project = Some "Release 2.4";
              cycle = Some 12;
              labels = [ "ios" ];
              created = "2026-11-09T10:00:00.000Z";
              updated = "2026-11-12T10:00:00.000Z";
              description = "The old certificate expires December 1. Reissued, the key is in the vault. Jira KAI-108.";
              comments = [  ];
            };
            {
              World.Linear.id = "MOB-34";
              title = "Onboarding screens in the app";
              status = "In Progress";
              assignee = Some "Misha";
              priority = 2;
              project = Some "Release 2.4";
              cycle = Some 12;
              labels = [ "onboarding" ];
              created = "2026-11-09T11:00:00.000Z";
              updated = "2026-11-18T12:00:00.000Z";
              description = "Build from Lena's mockups in Figma \"Kaiten — Onboarding 2.4\", screens 1–4. Jira KAI-105.";
              comments = [  ];
            };
            {
              World.Linear.id = "MOB-35";
              title = "Address step: block Next while the field is empty";
              status = "To Do";
              assignee = Some "Misha";
              priority = 1;
              project = Some "Release 2.4";
              cycle = Some 12;
              labels = [ "checkout" ];
              created = "2026-11-19T09:05:00.000Z";
              updated = "2026-11-19T09:05:00.000Z";
              description = "Client-side guard against an empty address while Igor fixes checkout.ts:88. Jira KAI-111.";
              comments = [  ];
            };
            {
              World.Linear.id = "MOB-36";
              title = "SBP button on the payment screen";
              status = "In Review";
              assignee = Some "Misha";
              priority = 2;
              project = Some "Release 2.4";
              cycle = Some 12;
              labels = [ "payments" ];
              created = "2026-11-11T10:00:00.000Z";
              updated = "2026-11-18T15:00:00.000Z";
              description = "Hand off to the bank via deeplink and return to kaiten://pay/result. Jira KAI-104.";
              comments = [  ];
            };
            {
              World.Linear.id = "MOB-37";
              title = "Geolocation for address auto-detection";
              status = "Backlog";
              assignee = Some "Lena";
              priority = 3;
              project = Some "Release 2.5";
              cycle = Some 13;
              labels = [ "onboarding" ];
              created = "2026-11-07T10:00:00.000Z";
              updated = "2026-11-07T10:00:00.000Z";
              description = "Ask for location permission at the address step. Needs a denied-permission screen. Jira KAI-112.";
              comments = [  ];
            };
            {
              World.Linear.id = "MOB-38";
              title = "Reorder from history";
              status = "Backlog";
              assignee = Some "Misha";
              priority = 4;
              project = Some "Release 2.5";
              cycle = Some 13;
              labels = [ "orders" ];
              created = "2026-11-06T10:00:00.000Z";
              updated = "2026-11-17T10:00:00.000Z";
              description = "Moved out of 2.4 as decided at standup. Jira KAI-109.";
              comments = [  ];
            };
            {
              World.Linear.id = "MOB-39";
              title = "Smoke test of the 2.4 build in TestFlight";
              status = "To Do";
              assignee = Some "Oleg";
              priority = 2;
              project = Some "Release 2.4";
              cycle = Some 12;
              labels = [ "qa" ];
              created = "2026-11-17T10:00:00.000Z";
              updated = "2026-11-17T10:00:00.000Z";
              description = "Run the Airtable checklist, especially the payment retry. Jira KAI-113.";
              comments = [  ];
            };
          ];
      };
    asana =
      {
        World.Asana.projects = [ ("1201", "Launch 2.4"); ("1202", "Partners: SBP onboarding") ];
        tasks =
          [
            ("8801", "\"What's new in 2.4\" copy for the stores", "In Progress", "Anya", "2026-11-19", "1201", "SBP, new onboarding, iOS push fix (KAI-108).");
            ("8802", "Store screenshots of the new onboarding", "To Do", "Lena", "2026-11-19", "1201", "Take the final screens from Figma after the onboarding review.");
            ("8803", "\"Pay with SBP\" push campaign", "To Do", "Anya", "2026-11-21", "1201", "Only after the iOS push fix (KAI-108), otherwise half won't get it.");
            ("8804", "Promo code for the first SBP order", "Done", "Anya", "2026-11-17", "1201", "Code KAITEN-SBP, 200 ₽ off, until the end of the year.");
            ("8805", "Train support: double charges and refunds", "In Progress", "Oleg", "2026-11-20", "1201", "Script in Confluence, related bug KAI-113.");
            ("8806", "Email restaurants about the SBP launch", "In Progress", "Anya", "2026-11-20", "1202", "Recipients: pilot restaurants from HubSpot.");
            ("8807", "SBP addendum with Voskhod bank", "Done", "Igor", "2026-11-14", "1202", "Signed, production merchant ID received.");
            ("8808", "Onboard 5 pilot restaurants", "To Do", "Igor", "2026-11-25", "1202", "Vesla, Testo, Khinkali 108, Grill Bro, Bulka.");
          ];
      };
    trello =
      {
        World.Trello.board = "Kaiten: release 2.4 checklist";
        lists = [ ("L1", "To Do"); ("L2", "In Progress"); ("L3", "Done") ];
        cards =
          [
            ("c1", "L1", "Freeze the release/2.4 branch (Thu 18:00)", "Igor", "2026-11-19", [ "Release" ]);
            ("c2", "L2", "2.4 regression on staging", "Oleg", "2026-11-19", [ "QA" ]);
            ("c3", "L1", "Fix KAI-111 before the freeze", "Igor", "2026-11-19", [ "Blocker" ]);
            ("c4", "L1", "iOS build to TestFlight", "Misha", "2026-11-20", [ "iOS" ]);
            ("c5", "L2", "Android build to internal testing", "Misha", "2026-11-20", [ "Android" ]);
            ("c6", "L2", "Release notes 2.4 in Confluence", "Anya", "2026-11-20", [ "Docs" ]);
            ("c7", "L1", "Release 2.4 go/no-go (17:30)", "Anya", "2026-11-18", [ "Release" ]);
            ("c8", "L3", "Staging monitoring (retro action item)", "Igor", "2026-11-14", [ "Process" ]);
            ("c9", "L3", "Onboarding mockups approved", "Lena", "2026-11-16", [ "Design" ]);
          ];
      };
    confluence =
      {
        World.Confluence.me = "Anya";
        spaces =
          [ { World.Confluence.key = "KAI"; name = "Kaiten"; about = "Product and engineering docs for Kaiten" }; { World.Confluence.key = "SUP"; name = "Support"; about = "Scripts for the support team" } ];
        pages =
          [
            {
              World.Confluence.id = "100";
              space = "KAI";
              parent = None;
              title = "Kaiten home";
              author = "Anya";
              updated = "2026-11-17";
              body = "Release 2.4 ships Friday. Start with the release notes and the test plan; engineering notes live under Engineering.";
              comments = [  ];
            };
            {
              World.Confluence.id = "101";
              space = "KAI";
              parent = Some "100";
              title = "Release notes 2.4";
              author = "Anya";
              updated = "2026-11-17";
              body = "SBP payments (KAI-104). New four-screen onboarding (KAI-105). Push notifications on iOS 18 arrive again (KAI-108). Fixed the cart crash on an empty address (KAI-111).";
              comments = [  ];
            };
            {
              World.Confluence.id = "102";
              space = "KAI";
              parent = Some "108";
              title = "SBP: integration flow and refunds";
              author = "Igor";
              updated = "2026-11-12";
              body = "Client → Voskhod bank via deeplink → webhook /payments/sbp/callback → kaiten://pay/result. Refunds go through the bank API within 3 days. Gateway 504 timeouts are retried (Sentry S-874).";
              comments = [  ];
            };
            {
              World.Confluence.id = "103";
              space = "KAI";
              parent = Some "100";
              title = "Onboarding 2.4: requirements";
              author = "Lena";
              updated = "2026-11-15";
              body = "Screens: Welcome → Address → Catalog → First order. 8 of 12 users drop off at the address step, so 2.5 gets auto-detection (KAI-112).";
              comments = [  ];
            };
            {
              World.Confluence.id = "104";
              space = "KAI";
              parent = Some "101";
              title = "Release 2.4 test plan";
              author = "Oleg";
              updated = "2026-11-17";
              body = "Regression on staging Thursday before the freeze. Blockers: KAI-111 (cart) and KAI-113 (double charge). Cases are in Airtable \"2.4 test cases\".";
              comments = [  ];
            };
            {
              World.Confluence.id = "105";
              space = "KAI";
              parent = Some "108";
              title = "Postmortem: cart crash on an empty address";
              author = "Igor";
              updated = "2026-11-18";
              body = "After the profile migration some users have address = null. checkout.ts:88 reads address.street without a check. 312 events in Sentry (S-881).";
              comments = [ { World.Confluence.author = "Anya"; created = "2026-11-19T09:10"; body = "Please add how many orders were affected." } ];
            };
            {
              World.Confluence.id = "106";
              space = "SUP";
              parent = Some "109";
              title = "Support script: double charge";
              author = "Oleg";
              updated = "2026-11-16";
              body = "Apologize, check the payment in the admin panel, refund the second charge. Bug KAI-113 is being fixed for 2.4.";
              comments = [  ];
            };
            {
              World.Confluence.id = "107";
              space = "KAI";
              parent = Some "108";
              title = "iOS push: APNs checklist";
              author = "Misha";
              updated = "2026-11-14";
              body = "New APNs certificate, token re-registration on launch, testing on iOS 18. Issue MOB-31 in Linear.";
              comments = [  ];
            };
            {
              World.Confluence.id = "108";
              space = "KAI";
              parent = Some "100";
              title = "Engineering";
              author = "Igor";
              updated = "2026-11-18";
              body = "How the app is built: payments, push notifications and the postmortems.";
              comments = [  ];
            };
            {
              World.Confluence.id = "109";
              space = "SUP";
              parent = None;
              title = "Support home";
              author = "Oleg";
              updated = "2026-11-16";
              body = "Scripts for the most common tickets. Payment questions first.";
              comments = [  ];
            };
          ];
      };
    figma =
      {
        World.Figma.files =
          [
            ( "fK7onb",
              "Kaiten — Onboarding 2.4",
              "2026-11-17T16:40",
              "Lena",
              [
                ("0:1", "Screens", [ "Welcome"; "Address"; "Address auto-detection"; "Catalog"; "First order" ]);
                ("0:2", "Components", [ "Buttons"; "Inputs"; "Icons" ]);
              ] );
            ("fP4pay", "Kaiten — Payments and SBP", "2026-11-12T11:05", "Lena", [ ("0:1", "Checkout", [ "Cart"; "Empty address error"; "Payment method"; "SBP: bank handoff"; "Success" ]) ]);
            ("fDS001", "Kaiten — Design system", "2026-11-03T09:30", "Lena", [ ("0:1", "Tokens", [ "Colors"; "Typography" ]); ("0:2", "Components", [ "Restaurant card"; "Cart" ]) ]);
          ];
        comments =
          [
            ("1", "fK7onb", "Anya", "Do we really need the address step before the catalog?", "Address", "2026-11-17T10:20", `Resolved);
            ("2", "fK7onb", "Lena", "Added an auto-detection variant, see KAI-112", "Address auto-detection", "2026-11-17T10:44", `Open);
            ("3", "fK7onb", "Misha", "The welcome animation is heavy for old Androids, can we use a lighter Lottie?", "Welcome", "2026-11-17T12:10", `Open);
            ("4", "fK7onb", "Oleg", "What do we show if location access is denied?", "Address auto-detection", "2026-11-17T15:02", `Open);
            ("5", "fP4pay", "Igor", "The bank sends us back to kaiten://pay/result, so we need a waiting screen", "SBP: bank handoff", "2026-11-11T14:30", `Open);
            ("6", "fP4pay", "Oleg", "No state for an empty address, which is where KAI-111 comes from", "Empty address error", "2026-11-12T09:15", `Resolved);
            ("7", "fP4pay", "Lena", "Drew the address error screen, Igor, take a look", "Empty address error", "2026-11-12T11:05", `Open);
          ];
      };
    gdrive =
      (let doc = "application/vnd.google-apps.document" and sheet = "application/vnd.google-apps.spreadsheet" in
       let file ?(parent = "root") id title mime owner modified content =
         {
           World.Gdrive.id;
           title;
           parent;
           mime;
           owner = String.lowercase_ascii owner ^ "@kaiten.example";
           created = "2026-11-03T09:00:00Z";
           modified = modified ^ ":00Z";
           description = "";
           content;
           shared =
             [
               { role = "owner"; kind = "user"; name = owner; email = String.lowercase_ascii owner ^ "@kaiten.example" };
               { role = "reader"; kind = "domain"; name = "Kaiten"; email = "" };
             ];
         }
       in
       {
         World.Gdrive.me = "anya@kaiten.example";
         files =
           [
             file "f1" "Release 2.4" "application/vnd.google-apps.folder" "Anya" "2026-11-17T12:00" "";
             file "d1" "Kaiten — onboarding metrics (November)" sheet "Anya" "2026-11-17T18:20" "Step,Users,Conversion\nWelcome,12400,100%\nAddress,9100,73%\nCatalog,7300,59%\nFirst order,3900,31%";
             file "d2" "Release 2.4 rollout plan" doc "Anya" "2026-11-17T12:00" ~parent:"f1"
               "Thu 18:00: freeze. Fri 10:00: 10% Android, 12:00: 50%, 16:00: 100% if Sentry shows no new errors. iOS after App Store review.";
             file "d3" "SBP: Voskhod bank fees" sheet "Igor" "2026-11-10T15:45" "Type,Fee\nPayment,0.4%\nRefund,0 ₽\nPer-transaction limit,1 000 000 ₽";
             file "d4" "Research: why users drop off at the address step" doc "Lena" "2026-11-14T11:30"
               "12 interviews. 8 people quit at the address: it takes long to type and they mix up the entrance. Recommendation: auto-detect from geolocation (KAI-112).";
             file "d5" "KAI-111: cart crash logs" "text/plain" "Oleg" "2026-11-18T09:10" ~parent:"f1"
               "TypeError: Cannot read properties of undefined (reading 'street')\n  at checkout.ts:88\nuser_id=48211 address=null after the profile migration";
             file "d6" "Sprint 13 retro: summary" doc "Anya" "2026-11-14T17:00"
               "Went well: shipped the catalog fast. Slowed us down: staging went down 3 times, SBP requirements kept changing. Action items: staging monitoring, freeze one day before release.";
             file "d7" "Kaiten — 2.5 roadmap" doc "Anya" "2026-11-16T10:00" "Address auto-detection (KAI-112), one-tap reorder (KAI-109), onboarding funnel analytics (KAI-107).";
           ];
       });
    gmail =
      (let me = "you@kaiten.example" in
       let single ?(recipients = [ me ]) id sender subject date body labels =
         { World.Gmail.id = "t" ^ id; messages = [ { World.Gmail.id = "m" ^ id; sender; recipients; cc = []; subject; date; body; labels } ] }
       in
       {
         World.Gmail.address = me;
         labels = [ { id = "INBOX"; name = "Inbox" }; { id = "UNREAD"; name = "Unread" }; { id = "STARRED"; name = "Starred" }; { id = "SENT"; name = "Sent" }; { id = "DRAFT"; name = "Drafts" } ];
         threads =
           [
             single "1" "App Store Connect <no-reply@apple.com>" "Kaiten 2.4 (1187): Waiting for Review" "2026-11-18 08:02"
               "Build 2.4 (1187) was submitted for review. Review usually takes up to 48 hours." [ "INBOX"; "UNREAD" ];
             single "2" "Voskhod Bank <sbp@voskhod-bank.example>" "SBP: production merchant ID issued" "2026-11-14 16:30"
               "The addendum is signed. Production merchant ID: MRC-KAI-0042. The test environment will be switched off on December 1." [ "INBOX" ];
             single "3" "Sentry <noreply@sentry.io>" "kaiten: 3 new errors this week" "2026-11-18 07:00"
               "TypeError in checkout.ts:88: 312 events; PaymentTimeout SBP 504: 48; Push token is not registered: 1290." [ "INBOX"; "UNREAD" ];
             single "4" "Anya <anya@kaiten.example>" "2.4 rollout plan" "2026-11-17 12:05" ~recipients:[ "team@kaiten.example" ]
               "Team, the plan is in Google Drive, \"Release 2.4 rollout plan\". Go/no-go today at 17:30, we decide on KAI-111 and KAI-113." [ "INBOX" ];
             single "5" "Artyom Li <owner@vesla-sushi.example>" "When will SBP payments be available?" "2026-11-17 19:40"
               "Our guests ask about SBP. We're ready to join the pilot and have reviewed the contract." [ "INBOX"; "UNREAD" ];
             single "6" "Figma <comments@figma.com>" "Oleg commented on \"Kaiten — Onboarding 2.4\"" "2026-11-17 15:02"
               "\"What do we show if location access is denied?\" on the frame \"Address auto-detection\"." [ "INBOX" ];
             single "7" "Oleg <oleg@kaiten.example>" "2.4 regression: two blockers" "2026-11-18 09:30" ~recipients:[ "team@kaiten.example" ]
               "Failed cases: cart with an empty address (KAI-111) and payment retry (KAI-113). Everything else is green." [ "INBOX"; "UNREAD" ];
             single "8" "Zoom <no-reply@zoom.us>" "\"Onboarding review\" recording is ready" "2026-11-17 13:10"
               "The meeting recording and transcript are available in the Zoom cloud." [ "INBOX" ];
           ];
       });
    zoom =
      (let upcoming id topic start minutes host agenda = { World.Zoom.id; topic; start; minutes; host; agenda; recap = None } in
       let recorded id topic start minutes host summary =
         {
           World.Zoom.id;
           topic;
           start;
           minutes;
           host;
           agenda = "";
           recap = Some { summary; next_steps = []; transcript = [ { at = "00:02:00"; speaker = host; text = summary } ] };
         }
       in
       {
         World.Zoom.meetings =
           [
             recorded 85310009 "Sprint 13 retro" "2026-11-14T16:00" 58 "Anya" "Staging went down 3 times, Igor will set up monitoring. Freeze one day before release.";
             recorded 85310012 "Kaiten standup" "2026-11-17T10:00" 14 "Anya" "Reorder (KAI-109) moves to 2.5. Igor takes KAI-111 first thing.";
             recorded 85310011 "Onboarding review" "2026-11-17T12:00" 52 "Lena"
               "The address step stays before the catalog. Auto-detection goes into 2.5 (KAI-112). Lena will draw the location-denied screen.";
             upcoming 85310021 "Kaiten standup" "2026-11-18T10:00" 15 "Anya" "Who is doing what, release 2.4 blockers.";
             upcoming 85310022 "2.5 grooming" "2026-11-18T15:00" 30 "Anya" "Address auto-detection (KAI-112), reorder (KAI-109).";
             upcoming 85310023 "Release 2.4 go/no-go" "2026-11-18T17:30" 30 "Anya" "Status of KAI-111 and KAI-113, App Store review, rollout plan.";
             upcoming 85310024 "SBP call with Voskhod bank" "2026-11-19T11:00" 45 "Igor" "Gateway 504 timeouts, refunds, going to production.";
             upcoming 85310025 "Onboarding demo for partner restaurants" "2026-11-20T14:00" 60 "Lena" "Show the new onboarding and SBP payments to the pilot restaurants.";
           ];
       });
    discord =
      (let message id author content timestamp = { World.Discord.id; author; content; timestamp = timestamp ^ ":00Z"; reactions = [] } in
       let joined id name roles = { World.Discord.id; name; roles } in
       {
         World.Discord.guild = "9001";
         server = "Kaiten beta testers";
         me = "u1";
         members =
           [
             joined "u1" "Anya (Kaiten)" [ "team" ];
             joined "u2" "Oleg (Kaiten)" [ "team" ];
             joined "u3" "Lena (Kaiten)" [ "team" ];
             joined "u4" "kira_m" [];
             joined "u5" "dimon_ios" [];
             joined "u6" "petr_r" [];
             joined "u7" "vasya_k" [];
           ];
         channels =
           [
             {
               id = "1001";
               name = "announcements";
               topic = "App news";
               messages =
                 [
                   message "m11" "u1" "2.4 ships on Friday: SBP payments and a new onboarding 🎉" "2026-11-17T12:00";
                   message "m12" "u1" "Promo code KAITEN-SBP: 200 ₽ off your first SBP order" "2026-11-17T12:05";
                 ];
             };
             {
               id = "1002";
               name = "bugs";
               topic = "Found a bug? Post here";
               messages =
                 [
                   message "m21" "u4" "After the beta update the cart crashes if the address is empty 😩" "2026-11-18T09:41";
                   message "m22" "u5" "On iOS 18 order status push notifications don't arrive at all" "2026-11-18T09:55";
                   message "m23" "u2" "Thanks! Both bugs are known: KAI-111 and KAI-108, fixing them for 2.4" "2026-11-18T10:10";
                   message "m24" "u6" "I was charged twice when I retried the payment, will I get the money back?" "2026-11-18T10:32";
                   message "m25" "u2" "You will, message support in the app and we'll issue a refund" "2026-11-18T10:40";
                 ];
             };
             {
               id = "1003";
               name = "ideas";
               topic = "What Kaiten is missing";
               messages =
                 [
                   message "m31" "u4" "Detect the address from geolocation, I'm tired of typing it every time" "2026-11-16T20:14";
                   message "m32" "u7" "One-tap reorder! I order the same thing every Friday" "2026-11-16T21:02";
                   message "m33" "u3" "Address auto-detection is already planned for 2.5 👀" "2026-11-17T10:00";
                 ];
             };
           ];
       });
    telegram =
      {
        World.Telegram.chats = [ (-1001, "Kaiten couriers", "group", 14); (-1002, "Kaiten: release 2.4", "group", 3); (5001, "Lena", "private", 1) ];
        messages =
          [
            ( -1001,
              [
                (1, "Dispatcher Sveta", "Folks, we expect a peak from 18 to 21 today, the SBP promo starts on Friday", "09:00");
                (2, "Azamat (courier)", "Another order with no address, the customer isn't picking up. #48211", "09:12");
                (3, "Dispatcher Sveta", "It's an app bug, the developers know. We cancel the order with no penalty", "09:15");
                (4, "Denis (courier)", "Third time today the address has no entrance number", "11:40");
                (5, "Dispatcher Sveta", "Passed it to Lena: the address step will get an entrance field and auto-detection", "11:52");
              ] );
            ( -1002,
              [
                (1, "Igor", "Reproduced KAI-111: address = null after the profile migration, fix by tonight", "10:20");
                (2, "Misha", "TestFlight build 1187 is uploaded, push on iOS 18 works on my two devices", "11:05");
                (3, "Oleg", "KAI-113 still reproduces on payment retry, we don't ship without it", "12:30");
                (4, "Anya", "Ok, we decide on KAI-113 at the 17:30 go/no-go", "12:34");
              ] );
            (5001, [ (1, "Lena", "Updated the empty address error screen in Figma, take a look before the freeze", "11:05"); (2, "Lena", "And the location-denied screen for KAI-112", "11:07") ]);
          ];
      };
    hubspot =
      {
        World.Hubspot.companies =
          [
            ("501", "Vesla Sushi", "Moscow", "Artyom Li", "Customer");
            ("502", "Testo Pizzeria", "Kazan", "Maria Guseva", "Customer");
            ("503", "Grill Bro Burgers", "Moscow", "Ruslan Akhmetov", "Customer");
            ("504", "Khinkali 108", "Saint Petersburg", "Nino Gelashvili", "Lead");
            ("505", "Lapsha-Lapsha Wok", "Novosibirsk", "Den Pak", "Customer");
            ("506", "Bulka Bakery", "Moscow", "Olga Belova", "Opportunity");
          ];
        deals =
          [
            ("901", "Vesla: SBP pilot", "Contract sent", 120000, "501", "Anya", "2026-11-25");
            ("902", "Testo: SBP pilot", "Negotiation", 80000, "502", "Anya", "2026-11-28");
            ("903", "Grill Bro: SBP pilot", "Closed won", 95000, "503", "Igor", "2026-11-14");
            ("904", "Khinkali 108: joining Kaiten", "Qualification", 150000, "504", "Anya", "2026-12-05");
            ("905", "Lapsha-Lapsha: contract renewal", "Contract sent", 60000, "505", "Anya", "2026-11-30");
            ("906", "Bulka: new onboarding promo", "Negotiation", 40000, "506", "Lena", "2026-12-01");
            ("907", "Testo: delivery to new districts", "Closed lost", 70000, "502", "Anya", "2026-11-10");
          ];
      };
    zendesk =
      {
        World.Zendesk.tickets =
          [
            (4101, "App crashes in the cart", "Open", "Urgent", "Kira Morozova", "Oleg", "2026-11-18T09:44", "KAI-111", "I add food to the cart, tap Checkout and the app closes. The address in my profile is empty for some reason.");
            (4102, "Order notifications don't arrive", "Open", "High", "Dmitry Kim", "Misha", "2026-11-18T09:58", "KAI-108", "iPhone 15, iOS 18.1. Notifications are on, but nothing arrives about the order status.");
            (4103, "Charged twice", "Pending", "Urgent", "Pyotr Romanov", "Igor", "2026-11-18T10:35", "KAI-113", "The payment failed the first time, I tapped again and was charged 1 340 ₽ twice.");
            (4104, "Can I pay with SBP?", "Solved", "Low", "Alina Safina", "Anya", "2026-11-16T14:20", "KAI-104", "I want to pay with SBP, paying by card is inconvenient.");
            (4105, "I have to enter my address every time", "New", "Normal", "Olga Belova", "Lena", "2026-11-17T19:05", "KAI-112", "Why can't you detect the address from geolocation? Couriers mix up the entrance.");
            (4106, "Promo code KAITEN-SBP doesn't apply", "Open", "Normal", "Maxim Orlov", "Oleg", "2026-11-18T08:30", "", "I enter the promo code and it says \"invalid\". I pay by card.");
            (4107, "Can't get through onboarding, Next is greyed out", "New", "High", "Sergey Volkov", "Lena", "2026-11-18T07:50", "KAI-105", "Beta version. On the second screen the Next button is disabled unless you allow location access.");
            (4108, "The courier couldn't find the address", "Solved", "Normal", "Irina Kotova", "Oleg", "2026-11-15T21:10", "", "The order arrived an hour late, the courier couldn't find the entrance.");
          ];
        comments =
          [
            (4101, [ ("Oleg", "Thanks, we reproduced it. The fix ships in version 2.4 on Friday.") ]);
            (4103, [ ("Igor", "We'll refund the second charge within 3 days."); ("Pyotr Romanov", "Waiting, thanks.") ]);
            (4104, [ ("Anya", "SBP payments arrive on Friday in version 2.4!") ]);
            (4106, [ ("Oleg", "The promo code only works when paying with SBP, please check your payment method.") ]);
          ];
      };
    intercom =
      {
        World.Intercom.contacts =
          [
            ("u1", "Kira Morozova", "kira.m@mail.example", "Moscow", 23);
            ("u2", "Dmitry Kim", "dkim@post.example", "Moscow", 41);
            ("u3", "Pyotr Romanov", "p.romanov@inbox.example", "Kazan", 7);
            ("u4", "Alina Safina", "alina.s@mail.example", "Kazan", 12);
            ("u5", "Olga Belova", "belova.o@post.example", "Saint Petersburg", 58);
            ("u6", "Sergey Volkov", "volkov.s@inbox.example", "Novosibirsk", 0);
          ];
        conversations =
          [
            ("215", "u1", "Cart crashes", "open", "2026-11-18T09:50", [ ("Kira Morozova", "The cart closes at checkout", "09:41"); ("Oleg", "It's a known bug, KAI-111, we'll fix it on Friday", "09:50") ]);
            ("216", "u3", "Double charge", "open", "2026-11-18T10:40", [ ("Pyotr Romanov", "Charged 1 340 ₽ twice", "10:32"); ("Igor", "We'll refund the second charge within 3 days", "10:40") ]);
            ("217", "u2", "Push notifications don't arrive", "snoozed", "2026-11-18T10:05", [ ("Dmitry Kim", "No order status notifications on iPhone", "09:58"); ("Misha", "The fix is in 2.4, we'll follow up after the release", "10:05") ]);
            ("218", "u4", "How do I pay with SBP?", "closed", "2026-11-16T14:30", [ ("Alina Safina", "Where's the SBP button?", "14:20"); ("Anya", "It arrives in version 2.4 on Friday", "14:30") ]);
            ("219", "u5", "Address from scratch every time", "open", "2026-11-17T19:05", [ ("Olga Belova", "Why can't you remember my address or detect it from geolocation?", "19:05") ]);
            ("220", "u6", "Onboarding: Next doesn't respond", "open", "2026-11-18T07:55", [ ("Sergey Volkov", "Stuck on the second screen, the button is grey", "07:50"); ("Lena", "Skip location access and enter the address manually", "07:55") ]);
          ];
      };
    airtable =
      {
        World.Airtable.base = "Kaiten: release 2.4";
        tables =
          [
            ("tblTests", "2.4 test cases", [ "Case"; "Issue"; "Platform"; "Status"; "Tester" ]);
            ("tblPilots", "SBP pilot restaurants", [ "Restaurant"; "City"; "Status"; "Owner"; "Launch" ]);
          ];
        records =
          [
            ("tblTests", "rec01", [ "SBP payment: happy path"; "KAI-104"; "iOS and Android"; "Passed"; "Oleg" ]);
            ("tblTests", "rec02", [ "SBP: refund"; "KAI-104"; "Android"; "Passed"; "Oleg" ]);
            ("tblTests", "rec03", [ "Payment retry doesn't charge twice"; "KAI-113"; "iOS and Android"; "Failed"; "Oleg" ]);
            ("tblTests", "rec04", [ "Cart with an empty address"; "KAI-111"; "iOS and Android"; "Failed"; "Oleg" ]);
            ("tblTests", "rec05", [ "Order status push on iOS 18"; "KAI-108"; "iOS"; "Blocked"; "Misha" ]);
            ("tblTests", "rec06", [ "Onboarding: four screens"; "KAI-105"; "iOS and Android"; "In Progress"; "Oleg" ]);
            ("tblTests", "rec07", [ "Catalog cuisine filter"; "KAI-101"; "iOS and Android"; "Passed"; "Oleg" ]);
            ("tblPilots", "rec11", [ "Vesla Sushi"; "Moscow"; "Contract"; "Anya"; "2026-11-25" ]);
            ("tblPilots", "rec12", [ "Testo Pizzeria"; "Kazan"; "Negotiation"; "Anya"; "2026-11-28" ]);
            ("tblPilots", "rec13", [ "Grill Bro Burgers"; "Moscow"; "Live"; "Igor"; "2026-11-20" ]);
            ("tblPilots", "rec14", [ "Khinkali 108"; "Saint Petersburg"; "Qualification"; "Anya"; "2026-12-05" ]);
            ("tblPilots", "rec15", [ "Bulka Bakery"; "Moscow"; "Waiting for SBP"; "Lena"; "2026-12-01" ]);
          ];
      };
    gitlab =
      {
        World.Gitlab.repository = "kaiten/infra";
        me = "Anya";
        merge_requests =
          [
            ({
              iid = 42;
              title = "new-onboarding flag in the web config";
              author = "Misha";
              state = World.Gitlab.Opened;
              source = "infra/onboarding-flag";
              target = "main";
              issue = "KAI-105";
              description = "Adds the new-onboarding flag to the web config map.";
              labels = [ "config" ];
              reviewers = [ "Igor" ];
              approved_by = [  ];
              changes = [ ({ path = "helm/web/values.yaml"; additions = 2; deletions = 0; patch = "@@ -20,3 +20,5 @@ flags:\n   sbp-payments: true\n+  new-onboarding: false\n+  new-onboarding-rollout: 0\n" } : World.Gitlab.change) ];
              notes = [  ];
              created = "2026-11-19T09:10";
              updated = "2026-11-19T09:18";
            }
              : World.Gitlab.merge_request);
            ({
              iid = 41;
              title = "Helm: memory limits and readiness for checkout";
              author = "Igor";
              state = World.Gitlab.Opened;
              source = "infra/checkout-limits";
              target = "main";
              issue = "KAI-111";
              description = "checkout pods restart under load; raise the memory limit and add a readiness probe.";
              labels = [ "helm"; "incident" ];
              reviewers = [ "Oleg" ];
              approved_by = [  ];
              changes = [ ({ path = "helm/checkout/values.yaml"; additions = 6; deletions = 1; patch = "@@ -10,7 +10,12 @@ resources:\n   limits:\n-    memory: 256Mi\n+    memory: 512Mi\n+readinessProbe:\n+  httpGet:\n+    path: /healthz\n+    port: 8080\n+  periodSeconds: 5\n" } : World.Gitlab.change) ];
              notes = [ ({ author = "Oleg"; created = "2026-11-19T09:35"; body = "deploy-staging failed on the readiness probe: /healthz answers 404." } : World.Gitlab.note) ];
              created = "2026-11-19T09:25";
              updated = "2026-11-19T09:35";
            }
              : World.Gitlab.merge_request);
            ({
              iid = 40;
              title = "Terraform: fallback SBP gateway";
              author = "Igor";
              state = World.Gitlab.Opened;
              source = "infra/sbp-fallback";
              target = "main";
              issue = "KAI-104";
              description = "A second SBP gateway for when Voskhod bank is down.";
              labels = [ "terraform" ];
              reviewers = [ "Oleg" ];
              approved_by = [ "Oleg" ];
              changes = [ ({ path = "terraform/sbp/gateway.tf"; additions = 8; deletions = 0; patch = "@@ -30,3 +30,11 @@\n+resource \"kaiten_gateway\" \"sbp_fallback\" {\n+  name     = \"sbp-fallback\"\n+  upstream = var.sbp_fallback_url\n+}\n" } : World.Gitlab.change) ];
              notes = [  ];
              created = "2026-11-19T08:55";
              updated = "2026-11-19T09:05";
            }
              : World.Gitlab.merge_request);
            ({
              iid = 39;
              title = "Datadog alert on checkout error rate";
              author = "Oleg";
              state = World.Gitlab.Merged;
              source = "infra/checkout-alert";
              target = "main";
              issue = "KAI-111";
              description = "Pages the on-call when checkout errors pass 5%.";
              labels = [ "monitoring" ];
              reviewers = [ "Igor" ];
              approved_by = [ "Igor" ];
              changes = [ ({ path = "terraform/datadog/monitors.tf"; additions = 9; deletions = 0; patch = "@@ -40,3 +40,12 @@\n+resource \"datadog_monitor\" \"checkout_errors\" {\n+  name = \"checkout: error rate > 5%\"\n+}\n" } : World.Gitlab.change) ];
              notes = [  ];
              created = "2026-11-19T08:05";
              updated = "2026-11-19T08:20";
            }
              : World.Gitlab.merge_request);
            ({
              iid = 38;
              title = "APNs: new push notification key";
              author = "Misha";
              state = World.Gitlab.Opened;
              source = "infra/apns-key";
              target = "main";
              issue = "KAI-108";
              description = "The new APNs key from the vault for iOS 18 pushes.";
              labels = [ "ios" ];
              reviewers = [ "Igor" ];
              approved_by = [  ];
              changes = [ ({ path = "terraform/push/apns.tf"; additions = 3; deletions = 3; patch = "@@ -4,7 +4,7 @@ resource \"kaiten_push_key\" \"apns\" {\n-  key_id = \"8XK2\"\n+  key_id = \"Q4T9\"\n" } : World.Gitlab.change) ];
              notes = [  ];
              created = "2026-11-19T09:32";
              updated = "2026-11-19T09:40";
            }
              : World.Gitlab.merge_request);
            ({
              iid = 36;
              title = "Canary rollout of 2.4 to 10% of traffic";
              author = "Igor";
              state = World.Gitlab.Merged;
              source = "infra/canary-2.4";
              target = "main";
              issue = "KAI-101";
              description = "Routes 10% of traffic to 2.4.";
              labels = [ "release" ];
              reviewers = [ "Anya" ];
              approved_by = [ "Anya" ];
              changes = [ ({ path = "helm/web/canary.yaml"; additions = 2; deletions = 2; patch = "@@ -3,4 +3,4 @@ canary:\n-  weight: 0\n+  weight: 10\n" } : World.Gitlab.change) ];
              notes = [  ];
              created = "2026-11-18T18:45";
              updated = "2026-11-18T19:02";
            }
              : World.Gitlab.merge_request);
          ];
        pipelines =
          [
            ({
              id = 9814;
              branch = "infra/apns-key";
              status = World.Gitlab.Running;
              seconds = 95;
              author = "Misha";
              created = "2026-11-19T09:40";
              jobs = [ ({ id = 98140; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 31; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98141; name = "plan"; stage = "plan"; status = World.Gitlab.Running; seconds = 64; log = [ "$ make plan" ] } : World.Gitlab.job); ({ id = 98142; name = "deploy-staging"; stage = "deploy-staging"; status = World.Gitlab.Created; seconds = 0; log = [  ] } : World.Gitlab.job); ({ id = 98143; name = "deploy-prod"; stage = "deploy-prod"; status = World.Gitlab.Created; seconds = 0; log = [  ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
            ({
              id = 9813;
              branch = "infra/checkout-limits";
              status = World.Gitlab.Failed;
              seconds = 412;
              author = "Igor";
              created = "2026-11-19T09:31";
              jobs = [ ({ id = 98130; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 103; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98131; name = "plan"; stage = "plan"; status = World.Gitlab.Success; seconds = 103; log = [ "$ make plan"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98132; name = "deploy-staging"; stage = "deploy-staging"; status = World.Gitlab.Failed; seconds = 206; log = [ "$ helm upgrade --install checkout helm/checkout --wait"; "Error: timed out waiting for the condition"; "Readiness probe failed: HTTP probe failed with statuscode: 404"; "ERROR: Job failed: exit code 1" ] } : World.Gitlab.job); ({ id = 98133; name = "deploy-prod"; stage = "deploy-prod"; status = World.Gitlab.Skipped; seconds = 0; log = [  ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
            ({
              id = 9812;
              branch = "infra/onboarding-flag";
              status = World.Gitlab.Success;
              seconds = 380;
              author = "Misha";
              created = "2026-11-19T09:18";
              jobs = [ ({ id = 98120; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 95; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98121; name = "plan"; stage = "plan"; status = World.Gitlab.Success; seconds = 95; log = [ "$ make plan"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98122; name = "deploy-staging"; stage = "deploy-staging"; status = World.Gitlab.Success; seconds = 190; log = [ "$ make deploy-staging"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98123; name = "deploy-prod"; stage = "deploy-prod"; status = World.Gitlab.Skipped; seconds = 0; log = [  ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
            ({
              id = 9811;
              branch = "infra/sbp-fallback";
              status = World.Gitlab.Success;
              seconds = 230;
              author = "Igor";
              created = "2026-11-19T09:05";
              jobs = [ ({ id = 98110; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 76; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98111; name = "plan"; stage = "plan"; status = World.Gitlab.Success; seconds = 154; log = [ "$ make plan"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98112; name = "deploy-staging"; stage = "deploy-staging"; status = World.Gitlab.Skipped; seconds = 0; log = [  ] } : World.Gitlab.job); ({ id = 98113; name = "deploy-prod"; stage = "deploy-prod"; status = World.Gitlab.Skipped; seconds = 0; log = [  ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
            ({
              id = 9810;
              branch = "main";
              status = World.Gitlab.Success;
              seconds = 655;
              author = "Igor";
              created = "2026-11-19T08:44";
              jobs = [ ({ id = 98100; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 131; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98101; name = "plan"; stage = "plan"; status = World.Gitlab.Success; seconds = 131; log = [ "$ make plan"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98102; name = "deploy-staging"; stage = "deploy-staging"; status = World.Gitlab.Success; seconds = 131; log = [ "$ make deploy-staging"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98103; name = "deploy-prod"; stage = "deploy-prod"; status = World.Gitlab.Success; seconds = 262; log = [ "$ make deploy-prod"; "Job succeeded" ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
            ({
              id = 9809;
              branch = "infra/checkout-alert";
              status = World.Gitlab.Success;
              seconds = 298;
              author = "Oleg";
              created = "2026-11-19T08:20";
              jobs = [ ({ id = 98090; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 59; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98091; name = "plan"; stage = "plan"; status = World.Gitlab.Success; seconds = 59; log = [ "$ make plan"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98092; name = "deploy-staging"; stage = "deploy-staging"; status = World.Gitlab.Success; seconds = 59; log = [ "$ make deploy-staging"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98093; name = "deploy-prod"; stage = "deploy-prod"; status = World.Gitlab.Success; seconds = 121; log = [ "$ make deploy-prod"; "Job succeeded" ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
            ({
              id = 9808;
              branch = "infra/canary-2.4";
              status = World.Gitlab.Success;
              seconds = 512;
              author = "Igor";
              created = "2026-11-18T19:02";
              jobs = [ ({ id = 98080; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 102; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98081; name = "plan"; stage = "plan"; status = World.Gitlab.Success; seconds = 102; log = [ "$ make plan"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98082; name = "deploy-staging"; stage = "deploy-staging"; status = World.Gitlab.Success; seconds = 102; log = [ "$ make deploy-staging"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98083; name = "deploy-prod"; stage = "deploy-prod"; status = World.Gitlab.Success; seconds = 206; log = [ "$ make deploy-prod"; "Job succeeded" ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
            ({
              id = 9807;
              branch = "main";
              status = World.Gitlab.Canceled;
              seconds = 41;
              author = "Igor";
              created = "2026-11-18T18:40";
              jobs = [ ({ id = 98070; name = "lint"; stage = "validate"; status = World.Gitlab.Success; seconds = 8; log = [ "$ make lint"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98071; name = "plan"; stage = "plan"; status = World.Gitlab.Success; seconds = 8; log = [ "$ make plan"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98072; name = "deploy-staging"; stage = "deploy-staging"; status = World.Gitlab.Success; seconds = 8; log = [ "$ make deploy-staging"; "Job succeeded" ] } : World.Gitlab.job); ({ id = 98073; name = "deploy-prod"; stage = "deploy-prod"; status = World.Gitlab.Canceled; seconds = 17; log = [  ] } : World.Gitlab.job) ];
            }
              : World.Gitlab.pipeline);
          ];
        issues =
          [
            ({
              iid = 12;
              title = "checkout has no /healthz endpoint";
              state = World.Gitlab.Issue_opened;
              author = "Oleg";
              assignee = Some "Igor";
              labels = [ "incident" ];
              created = "2026-11-19T09:36";
              description = "The readiness probe from !41 gets 404, so staging never becomes ready.";
              notes = [  ];
            }
              : World.Gitlab.issue);
            ({
              iid = 11;
              title = "Rotate the APNs key before December 1";
              state = World.Gitlab.Issue_opened;
              author = "Misha";
              assignee = Some "Misha";
              labels = [ "ios" ];
              created = "2026-11-12T10:00";
              description = "See !38.";
              notes = [  ];
            }
              : World.Gitlab.issue);
            ({
              iid = 10;
              title = "Staging went down 3 times this sprint";
              state = World.Gitlab.Issue_closed;
              author = "Anya";
              assignee = Some "Igor";
              labels = [ "staging" ];
              created = "2026-11-06T10:00";
              description = "From the Sprint 13 retro.";
              notes = [  ];
            }
              : World.Gitlab.issue);
          ];
      };
    vercel =
      {
        World.Vercel.team = { team_id = "team_K4iten9pZ"; slug = "kaiten"; team_name = "Kaiten" };
        projects =
          (let env key targets secrecy = { World.Vercel.key; value = ""; targets; secrecy; updated = "2026-10-20T12:00" } in
           [
             {
               World.Vercel.project_id = "prj_K4itenWeb1";
               name = "kaiten-web";
               framework = "nextjs";
               repo = "kaiten/app";
               updated = "2026-11-18T09:41";
               domains =
                 [
                   { domain = "kaiten.app"; serves = Production_domain };
                   { domain = "www.kaiten.app"; serves = Redirect "kaiten.app" };
                   { domain = "beta.kaiten.app"; serves = Branch "release/2.4" };
                 ];
               envs =
                 [
                   env "DATABASE_URL" [ Production; Preview ] Sensitive;
                   env "SBP_MERCHANT_ID" [ Production; Preview ] Encrypted;
                   env "SBP_SECRET" [ Production ] Sensitive;
                   env "NEXT_PUBLIC_MAPS_KEY" [ Production; Preview ] Plain;
                 ];
             };
             {
               World.Vercel.project_id = "prj_K4itenLnd2";
               name = "kaiten-landing";
               framework = "astro";
               repo = "kaiten/landing";
               updated = "2026-11-17T12:30";
               domains = [ { domain = "go.kaiten.app"; serves = Production_domain } ];
               envs = [ env "PUBLIC_PROMO" [ Production; Preview ] Plain ];
             };
           ]);
        deployments =
          (let deployment id project state target branch sha message author created seconds =
             { World.Vercel.id; project; state; target; branch; sha; message; author; created; seconds }
           in
           [
             deployment "dpl_4Dj8sK" "kaiten-web" Building Preview "fix/ios-push" "8e1f0a2" "Fix push notifications on iOS 18 (#216)" "Misha" "2026-11-18T09:41" 0;
             deployment "dpl_6Fp1aZ" "kaiten-web" Error Preview "feat/onboarding-screens" "3c7d9b1" "Onboarding: screens 1–3 (#215)" "Lena" "2026-11-18T09:22" 52;
             deployment "dpl_5Ek9mQ" "kaiten-web" Ready Preview "fix/sbp-payments" "f2a6e40" "SBP: payments and refunds (#212)" "Igor" "2026-11-18T09:02" 88;
             deployment "dpl_7Hq2wR" "kaiten-web" Ready Production "main" "a1b9c37" "Release 2.4-rc3: new checkout" "Igor" "2026-11-18T08:46" 94;
             deployment "dpl_3Ci7tY" "kaiten-web" Ready Production "main" "6d2e8f5" "Cuisine filter (#209)" "Igor" "2026-11-17T18:10" 90;
             deployment "dpl_2Bh6uP" "kaiten-landing" Ready Production "main" "0b4c1d9" "Friday promo banner" "Anya" "2026-11-17T12:30" 31;
             deployment "dpl_1Ag5vN" "kaiten-landing" Canceled Preview "promo-copy" "9a3f7e6" "Promo copy" "Anya" "2026-11-17T11:05" 9;
           ]);
        failures =
          [
            {
              failed = "dpl_6Fp1aZ";
              cause = Code;
              log =
                [
                  "src/onboarding/AddressStep.tsx(42,7): error TS2322: Type 'string | undefined' is not assignable to type 'string'.";
                  "Error: Command \"npm run build\" exited with 2";
                ];
            };
          ];
      };
    datadog =
      (let errors = "sum:trace.http.request.errors{service:checkout}.as_rate() / sum:trace.http.request.hits{service:checkout}.as_rate() * 100" in
       let sbp = "p95:sbp.request.duration{env:prod}" in
       let hits = "sum:trace.http.request.hits{service:api}.as_rate()" in
       let monitor id name kind service query priority state triggered =
         { World.Datadog.id; name; kind; service; query; message = name ^ ". @pagerduty-" ^ service; priority; state; sound = Notifying; triggered }
       in
       let log time service status message = { World.Datadog.time; service; status; host = "prod-" ^ service ^ "-1"; message } in
       {
         World.Datadog.site = "https://app.datadoghq.eu";
         start = "2026-11-18T08:00:00Z";
         monitors =
           [
             monitor 4101 "Checkout: error rate > 5%" "metric alert" "checkout" "sum(last_5m):sum:trace.http.request.errors{service:checkout}.as_count() / sum:trace.http.request.hits{service:checkout}.as_count() > 0.05" 1 Alert (Some "2026-11-18T08:56:00Z");
             monitor 4107 "Checkout: orders without an address" "log alert" "checkout" "logs(\"reading 'street'\").index(\"*\").rollup(\"count\").last(\"5m\") > 50" 2 Alert (Some "2026-11-18T08:58:00Z");
             monitor 4102 "Payments: SBP p95 > 3s" "metric alert" "payments" "percentile(last_10m):p95:sbp.request.duration{env:prod} > 3000" 2 Alert (Some "2026-11-18T09:04:00Z");
             monitor 4103 "Push: APNs delivery < 90%" "metric alert" "push" "avg(last_15m):avg:push.delivered{platform:ios} / avg:push.sent{platform:ios} < 0.9" 3 Warn (Some "2026-11-18T07:40:00Z");
             monitor 4104 "API: 5xx > 1%" "metric alert" "api" "sum(last_5m):sum:http.5xx{service:api}.as_count() / sum:http.requests{service:api}.as_count() > 0.01" 2 Ok (Some "2026-11-17T21:15:00Z");
             monitor 4105 "Web: LCP p75 > 2.5s" "rum alert" "web" "rum(\"service:web\").rollup(\"pc75\", \"@view.largest_contentful_paint\").last(\"30m\") > 2500000000" 3 Ok (Some "2026-11-16T10:00:00Z");
             monitor 4106 "Postgres: replica lag > 30s" "metric alert" "api" "max(last_5m):max:postgresql.replication_delay{env:prod} > 30" 2 Ok (Some "2026-11-17T03:10:00Z");
           ];
         metrics =
           ( {
               words = [ "error"; "checkout" ];
               query = errors;
               name = "trace.http.request.errors";
               unit = "%";
               values = [ 0.4; 0.5; 0.4; 0.6; 0.5; 0.4; 0.5; 0.6; 0.5; 0.4; 0.7; 6.8; 8.4; 9.1; 8.7; 7.9; 8.2; 7.6; 7.1; 6.9; 7.4; 6.8; 6.5; 6.2 ];
             },
             [
               {
                 words = [ "sbp"; "latency"; "payments"; "p95" ];
                 query = sbp;
                 name = "sbp.request.duration";
                 unit = "ms";
                 values = [ 410.; 430.; 420.; 450.; 440.; 460.; 430.; 470.; 520.; 610.; 890.; 1400.; 2900.; 4800.; 5100.; 5000.; 4700.; 3900.; 3200.; 2600.; 2100.; 1800.; 1500.; 1300. ];
               };
               {
                 words = [ "rps"; "hits"; "requests"; "api" ];
                 query = hits;
                 name = "trace.http.request.hits";
                 unit = "req/s";
                 values = [ 180.; 192.; 205.; 220.; 236.; 251.; 262.; 270.; 284.; 296.; 301.; 315.; 322.; 330.; 341.; 338.; 352.; 360.; 371.; 366.; 380.; 392.; 401.; 410. ];
               };
             ] );
         logs =
           [
             log "2026-11-18T09:41:00Z" "checkout" "error" "TypeError: Cannot read properties of undefined (reading 'street') at checkout.ts:88";
             log "2026-11-18T09:40:00Z" "payments" "error" "SBP gateway responded 504 Gateway Timeout after 30000ms, order=1047";
             log "2026-11-18T09:38:00Z" "push" "warn" "APNs: BadDeviceToken for 212 tokens, batch=ios-7731";
             log "2026-11-18T09:35:00Z" "api" "info" "GET /v1/restaurants 200 84ms";
             log "2026-11-18T09:31:00Z" "checkout" "error" "Order 1050 rejected: delivery address is empty";
             log "2026-11-18T09:20:00Z" "payments" "warn" "Duplicate capture detected for order 1049 (KAI-113)";
             log "2026-11-18T09:06:00Z" "payments" "error" "SBP gateway responded 504 Gateway Timeout after 30000ms, order=1044";
             log "2026-11-18T08:58:00Z" "checkout" "error" "TypeError: Cannot read properties of undefined (reading 'street') at checkout.ts:88";
             log "2026-11-18T08:46:00Z" "web" "info" "Deployed web 2.4.0-rc3 (dpl_7Hq2wR)";
           ];
         dashboards =
           [
             {
               id = "kai-checkout";
               title = "Kaiten checkout";
               about = "Errors and payments";
               author = "Igor";
               modified = "2026-11-17T12:00:00Z";
               tiles = [ { title = "Checkout error rate"; query = errors }; { title = "SBP p95"; query = sbp }; { title = "API requests per second"; query = hits } ];
             };
           ];
       });
    pagerduty =
      {
        World.Pagerduty.you = "PKAI000";
        users =
          [
            { id = "PKAI000"; name = "You"; email = "you@kaiten.example"; role = "admin"; title = "Engineer"; team = "PKTEAM1" };
            { id = "PKAI001"; name = "Anya"; email = "anya@kaiten.example"; role = "owner"; title = "Product manager"; team = "PKTEAM3" };
            { id = "PKAI002"; name = "Igor"; email = "igor@kaiten.example"; role = "admin"; title = "Backend engineer"; team = "PKTEAM1" };
            { id = "PKAI004"; name = "Misha"; email = "misha@kaiten.example"; role = "user"; title = "Mobile engineer"; team = "PKTEAM2" };
            { id = "PKAI005"; name = "Oleg"; email = "oleg@kaiten.example"; role = "user"; title = "QA engineer"; team = "PKTEAM3" };
          ];
        teams =
          [
            { id = "PKTEAM1"; name = "Backend"; about = "Checkout, payments and the API" };
            { id = "PKTEAM2"; name = "Mobile"; about = "iOS and Android apps, push" };
            { id = "PKTEAM3"; name = "Release"; about = "Release 2.4 and QA" };
          ];
        policies =
          [
            { id = "PKPOL01"; name = "Kaiten: backend"; about = "Backend on-call, then mobile, then Anya"; rules = [ { minutes = 15; targets = [ Rota "PKSCH01" ] }; { minutes = 15; targets = [ Rota "PKSCH02" ] }; { minutes = 30; targets = [ Person "PKAI001" ] } ] };
            { id = "PKPOL02"; name = "Kaiten: mobile"; about = "Mobile on-call, then backend"; rules = [ { minutes = 15; targets = [ Rota "PKSCH02" ] }; { minutes = 15; targets = [ Rota "PKSCH01" ] } ] };
          ];
        schedules =
          [
            { id = "PKSCH01"; name = "Kaiten: backend"; about = "Weekly"; zone = "Europe/Moscow"; turn = 7; since = "2026-11-16T07:00:00Z"; rota = [ "PKAI002"; "PKAI004"; "PKAI000" ]; handoff = "2026-11-23T07:00:00Z" };
            { id = "PKSCH02"; name = "Kaiten: mobile"; about = "Weekly"; zone = "Europe/Moscow"; turn = 7; since = "2026-11-16T07:00:00Z"; rota = [ "PKAI004"; "PKAI002" ]; handoff = "2026-11-23T07:00:00Z" };
            { id = "PKSCH03"; name = "Kaiten: release QA"; about = "For the 2.4 freeze"; zone = "Europe/Moscow"; turn = 3; since = "2026-11-18T06:00:00Z"; rota = [ "PKAI005"; "PKAI001" ]; handoff = "2026-11-21T06:00:00Z" };
          ];
        services =
          [
            { id = "PKSVC01"; name = "checkout"; about = "Cart and order placement"; policy = "PKPOL01"; team = "PKTEAM1" };
            { id = "PKSVC02"; name = "payments"; about = "SBP and cards"; policy = "PKPOL01"; team = "PKTEAM1" };
            { id = "PKSVC03"; name = "api"; about = "Public API and Postgres"; policy = "PKPOL01"; team = "PKTEAM1" };
            { id = "PKSVC04"; name = "push"; about = "APNs and FCM delivery"; policy = "PKPOL02"; team = "PKTEAM2" };
            { id = "PKSVC05"; name = "web"; about = "The web menu"; policy = "PKPOL01"; team = "PKTEAM1" };
          ];
        incidents =
          [
            { id = "Q1KAI4B1"; number = 231; title = "[CloudWatch] RDS CPU > 80%"; service = "PKSVC03"; urgency = Low; status = Triggered; created = "2026-11-18T09:16:00Z"; assignee = "PKAI002"; priority = Some "P3"; notes = [] };
            {
              id = "Q1KAI7P2";
              number = 230;
              title = "[Datadog] Payments: SBP p95 > 3s";
              service = "PKSVC02";
              urgency = High;
              status = Acknowledged "2026-11-18T09:08:00Z";
              created = "2026-11-18T09:05:00Z";
              assignee = "PKAI002";
              priority = Some "P2";
              notes = [ ("PKAI002", "2026-11-18T09:09:00Z", "The bank gateway answers 504; asked their support.") ];
            };
            { id = "Q1KAI6F9"; number = 229; title = "[Sentry] S-881 TypeError in checkout.ts:88"; service = "PKSVC01"; urgency = High; status = Triggered; created = "2026-11-18T09:00:00Z"; assignee = "PKAI002"; priority = Some "P1"; notes = [] };
            {
              id = "Q1KAI8C3";
              number = 228;
              title = "[Datadog] Checkout: error rate > 5%";
              service = "PKSVC01";
              urgency = High;
              status = Triggered;
              created = "2026-11-18T08:57:00Z";
              assignee = "PKAI002";
              priority = Some "P1";
              notes = [ ("PKAI002", "2026-11-18T09:01:00Z", "Orders without an address crash buildDelivery, KAI-111.") ];
            };
            { id = "Q1KAI5D4"; number = 227; title = "[Datadog] Push: APNs delivery < 90%"; service = "PKSVC04"; urgency = Low; status = Acknowledged "2026-11-18T07:45:00Z"; created = "2026-11-18T07:41:00Z"; assignee = "PKAI004"; priority = Some "P3"; notes = [] };
            { id = "Q1KAI3Z7"; number = 221; title = "Web: 5xx on /menu"; service = "PKSVC05"; urgency = High; status = Resolved "2026-11-17T21:40:00Z"; created = "2026-11-17T21:15:00Z"; assignee = "PKAI002"; priority = Some "P2"; notes = [] };
            { id = "Q1KAI2X5"; number = 214; title = "Postgres: replica lag > 30s"; service = "PKSVC03"; urgency = Low; status = Resolved "2026-11-17T03:50:00Z"; created = "2026-11-17T03:10:00Z"; assignee = "PKAI004"; priority = None; notes = [] };
          ];
      };
    grafana =
      (let orders = "sum(rate(orders_created_total[5m])) * 60" in
       let errors = "sum(rate(http_requests_total{service=\"checkout\",code=~\"5..\"}[5m]))" in
       let cpu = "sum(rate(container_cpu_usage_seconds_total{pod=~\"checkout-.*\"}[5m]))" in
       let sbp = "histogram_quantile(0.95, sum(rate(sbp_request_duration_seconds_bucket[5m])) by (le))" in
       {
         World.Grafana.site = "https://kaiten.grafana.net";
         start = "2026-11-18T08:00:00Z";
         datasources = [ { uid = "prom-prod"; name = "Prometheus (prod)"; kind = "prometheus" }; { uid = "loki-prod"; name = "Loki (prod)"; kind = "loki" } ];
         folders = [ ("f-kaiten", "Kaiten"); ("f-infra", "Infrastructure"); ("f-releases", "Releases"); ("f-business", "Business") ];
         dashboards =
           [
             {
               uid = "kaiten-checkout";
               title = "Checkout: errors and latency";
               about = "Order placement";
               folder = "f-kaiten";
               tags = [ "checkout"; "sre" ];
               pin = Plain;
               panels = [ { title = "5xx per second"; drawing = Timeseries; expr = errors; unit = "reqps" }; { title = "Checkout CPU"; drawing = Timeseries; expr = cpu; unit = "short" } ];
             };
             {
               uid = "kaiten-payments";
               title = "Payments: SBP and cards";
               about = "Gateway latency";
               folder = "f-kaiten";
               tags = [ "payments"; "sbp" ];
               pin = Plain;
               panels = [ { title = "SBP p95"; drawing = Timeseries; expr = sbp; unit = "s" } ];
             };
             {
               uid = "kaiten-release";
               title = "Release 2.4: canary";
               about = "Errors and orders during the canary";
               folder = "f-releases";
               tags = [ "release"; "2.4" ];
               pin = Plain;
               panels = [ { title = "5xx per second"; drawing = Timeseries; expr = errors; unit = "reqps" }; { title = "Orders per minute"; drawing = Timeseries; expr = orders; unit = "short" } ];
             };
             {
               uid = "kaiten-k8s";
               title = "Prod cluster: nodes and pods";
               about = "CPU of the checkout pods";
               folder = "f-infra";
               tags = [ "kubernetes" ];
               pin = Plain;
               panels = [ { title = "Checkout CPU"; drawing = Timeseries; expr = cpu; unit = "short" } ];
             };
             {
               uid = "kaiten-business";
               title = "Orders and revenue";
               about = "Orders per minute";
               folder = "f-business";
               tags = [ "orders" ];
               pin = Starred;
               panels = [ { title = "Orders per minute"; drawing = Timeseries; expr = orders; unit = "short" } ];
             };
           ];
         series =
           ( { words = [ "order" ]; expr = orders; metric = "orders_created_total"; labels = [ ("service", "checkout") ]; values = [ 42.; 48.; 55.; 61.; 66.; 52.; 38.; 35.; 37.; 40.; 43.; 45. ] },
             [
               { words = [ "5.."; "5xx"; "error" ]; expr = errors; metric = "http_requests_total"; labels = [ ("service", "checkout"); ("code", "500") ]; values = [ 0.1; 0.1; 0.2; 0.1; 0.2; 3.4; 4.1; 3.8; 3.6; 3.9; 3.2; 3.0 ] };
               { words = [ "cpu" ]; expr = cpu; metric = "container_cpu_usage_seconds_total"; labels = [ ("pod", "checkout") ]; values = [ 0.8; 0.9; 1.0; 1.1; 1.2; 1.9; 2.3; 2.2; 2.1; 2.4; 2.0; 1.9 ] };
               { words = [ "sbp"; "latency" ]; expr = sbp; metric = "sbp_request_duration_seconds_bucket"; labels = [ ("env", "prod") ]; values = [ 0.4; 0.4; 0.5; 0.6; 0.9; 2.9; 4.8; 5.1; 4.7; 3.2; 2.1; 1.5 ] };
             ] );
         rules =
           [
             { uid = "ar-checkout-5xx"; title = "Checkout 5xx > 1 req/s"; state = Firing; folder = "f-kaiten"; group = "checkout"; wait = "5m0s"; expr = errors ^ " > 1"; labels = [ ("service", "checkout"); ("severity", "critical") ]; summary = "Orders without an address crash checkout" };
             { uid = "ar-orders-drop"; title = "Fewer than 40 orders per minute"; state = Firing; folder = "f-kaiten"; group = "checkout"; wait = "10m0s"; expr = orders ^ " < 40"; labels = [ ("service", "api"); ("severity", "warning") ]; summary = "Orders dropped after the checkout errors" };
             { uid = "ar-sbp-latency"; title = "SBP p95 > 3 s"; state = Firing; folder = "f-kaiten"; group = "payments"; wait = "5m0s"; expr = sbp ^ " > 3"; labels = [ ("service", "payments"); ("severity", "warning") ]; summary = "The bank gateway is slow" };
             { uid = "ar-checkout-cpu"; title = "Checkout CPU > 2 cores"; state = Pending; folder = "f-infra"; group = "checkout"; wait = "15m0s"; expr = cpu ^ " > 2"; labels = [ ("service", "checkout"); ("severity", "info") ]; summary = "Retries burn CPU" };
           ];
       });
    kubernetes =
      {
        World.Kubernetes.cluster = "kaiten-prod";
        nodes = [ "node-1"; "node-2"; "node-3" ];
        namespaces = [ ("kaiten-prod", "400d"); ("kube-system", "400d"); ("default", "400d") ];
        deployments =
          (let deployment name hash image age replicas = { World.Kubernetes.name; namespace = "kaiten-prod"; hash; image; age; replicas } in
           [
             deployment "api" "7d9f8b6c5" "registry.kaiten.ru/api:2.4.0-rc3" "1h" 4;
             deployment "checkout" "5c4b7f9d8" "registry.kaiten.ru/checkout:2.4.0-rc3" "1h" 3;
             deployment "payments" "6f8d9c7b4" "registry.kaiten.ru/payments:2.3.7" "3d" 2;
             deployment "push" "84b6c9d7f" "registry.kaiten.ru/push:2.3.9" "3d" 2;
             deployment "web" "9b7c6d5f4" "registry.kaiten.ru/web:2.4.0-rc3" "1h" 2;
             deployment "sbp-gateway" "78c5d4b9f" "registry.kaiten.ru/sbp-gateway:1.8.2" "12d" 1;
           ]);
        troubles =
          [
            { owner = "checkout"; index = 1; health = Crashing { reason = "CrashLoopBackOff"; exit_code = 1; restarts = 14 } };
            { owner = "sbp-gateway"; index = 0; health = Restarted 3 };
          ];
        events =
          [
            { about = "checkout"; pod = 1; severity = Warning; reason = "BackOff"; message = "Back-off restarting failed container checkout in pod {pod}"; age = "1m"; count = 61 };
            { about = "sbp-gateway"; pod = 0; severity = Warning; reason = "Unhealthy"; message = "Liveness probe failed: HTTP probe failed with statuscode: 504"; age = "6m"; count = 3 };
            { about = "checkout"; pod = 1; severity = Normal; reason = "Scheduled"; message = "Successfully assigned kaiten-prod/{pod} to {node}"; age = "1h"; count = 1 };
          ];
        logs =
          [
            ( "checkout",
              [
                "09:41:02 INFO  POST /v1/checkout order=1050";
                "09:41:02 ERROR TypeError: Cannot read properties of undefined (reading 'street')";
                "09:41:02 ERROR     at buildDelivery (src/checkout.ts:88:31)";
                "09:41:02 ERROR     at placeOrder (src/checkout.ts:142:12)";
                "09:41:03 FATAL unhandled rejection, exiting";
              ] );
            ( "sbp-gateway",
              [
                "09:40:11 INFO  SBP createQr order=1047 amount=1340.00";
                "09:40:41 ERROR SBP upstream 504 Gateway Timeout after 30000ms";
                "09:40:41 WARN  retry 1/3 order=1047";
                "09:41:11 ERROR SBP upstream 504 Gateway Timeout after 30000ms";
              ] );
            ( "payments",
              [
                "09:40:11 INFO  SBP createQr order=1047 amount=1340.00";
                "09:40:41 ERROR SBP upstream 504 Gateway Timeout after 30000ms";
                "09:40:41 WARN  retry 1/3 order=1047";
                "09:41:11 ERROR SBP upstream 504 Gateway Timeout after 30000ms";
              ] );
            ("push", [ "09:38:20 WARN  APNs BadDeviceToken x212"; "09:38:21 INFO  FCM sent 1840, failed 3" ]);
          ];
        quiet = [ "09:41:00 INFO  GET /healthz 200 2ms"; "09:41:05 INFO  GET /v1/restaurants 200 84ms" ];
      };
    postgres =
      {
        World.Postgres.database = "kaiten";
        version = "PostgreSQL 16.4";
        tables =
          List.map
            (fun (name, columns, rows) ->
              {
                World.Postgres.table = name;
                columns =
                  List.map
                    (fun (column, kind) -> { World.Postgres.column; kind; nullability = (if column = "id" then Not_null else Nullable); default = None })
                    columns;
                indexes = [ { index = name ^ "_pkey"; on = [ "id" ]; uniqueness = Primary } ];
                references =
                  (if name = "orders" then [ { constraint_name = "orders_user_id_fkey"; from = "user_id"; target = "users"; target_column = "id" } ] else []);
                rows;
              })
          [
            ( "orders",
              [ ("id", "integer"); ("user_id", "integer"); ("total", "integer"); ("status", "order_status"); ("payment", "payment_method"); ("created_at", "timestamp") ],
              [
                [ `Int 1041; `Int 3; `Int 1890; `String "delivered"; `String "card"; `String "2026-11-18 08:12" ];
                [ `Int 1042; `Int 5; `Int 2450; `String "delivered"; `String "sbp"; `String "2026-11-18 08:20" ];
                [ `Int 1043; `Int 1; `Int 990; `String "in_delivery"; `String "card"; `String "2026-11-18 08:41" ];
                [ `Int 1044; `Int 7; `Int 3120; `String "failed"; `String "sbp"; `String "2026-11-18 08:57" ];
                [ `Int 1045; `Int 2; `Int 1560; `String "failed"; `String "card"; `String "2026-11-18 08:58" ];
                [ `Int 1046; `Int 4; `Int 2780; `String "paid"; `String "sbp"; `String "2026-11-18 09:03" ];
                [ `Int 1047; `Int 6; `Int 1340; `String "failed"; `String "sbp"; `String "2026-11-18 09:06" ];
                [ `Int 1048; `Int 3; `Int 2210; `String "cancelled"; `String "card"; `String "2026-11-18 09:12" ];
                [ `Int 1049; `Int 8; `Int 4050; `String "paid"; `String "card"; `String "2026-11-18 09:20" ];
                [ `Int 1050; `Int 2; `Int 1170; `String "failed"; `String "card"; `String "2026-11-18 09:31" ];
              ] );
            ( "users",
              [ ("id", "integer"); ("name", "text"); ("city", "text"); ("platform", "platform"); ("address", "text"); ("created_at", "date") ],
              [
                [ `Int 1; `String "Maria Koroleva"; `String "Moscow"; `String "ios"; `String "12 Tverskaya St"; `String "2025-03-14" ];
                [ `Int 2; `String "Dmitry Orlov"; `String "Moscow"; `String "android"; `String ""; `String "2026-11-17" ];
                [ `Int 3; `String "Alina Safina"; `String "Kazan"; `String "ios"; `String "5 Baumana St"; `String "2024-09-02" ];
                [ `Int 4; `String "Pavel Gromov"; `String "Saint Petersburg"; `String "web"; `String "88 Nevsky Ave"; `String "2025-06-21" ];
                [ `Int 5; `String "Ekaterina Lis"; `String "Moscow"; `String "android"; `String "41 Leninsky Ave"; `String "2025-12-30" ];
                [ `Int 6; `String "Timur Akhmetov"; `String "Kazan"; `String "ios"; `String "3 Pushkina St"; `String "2026-02-11" ];
                [ `Int 7; `String "Olga Belova"; `String "Saint Petersburg"; `String "android"; `String "20 Rubinshteyna St"; `String "2026-08-05" ];
                [ `Int 8; `String "Nikita Zuev"; `String "Moscow"; `String "web"; `String "7 Tsvetnoy Blvd"; `String "2026-10-19" ];
              ] );
          ]
      };
    stripe =
      (let nov19 = 1_795_046_400 in
       let customer id name email = { World.Stripe.id; name; email; description = ""; created = nov19 - 2_592_000 } in
       let timeout = World.Stripe.Failed { code = "processing_error"; decline_code = ""; message = "The SBP gateway did not respond within 30 s (504)." } in
       let paid id amount customer description outcome minutes = { World.Stripe.id; amount; customer; description; outcome; created = nov19 + 28_800 + (minutes * 60); subscription = "" } in
       {
         World.Stripe.account = "acct_1QKaiten24";
         name = "Kaiten";
         currency = "rub";
         available = 4_812_300_00;
         pending = 1_244_000_00;
         customers =
           [
             customer "cus_KaiMaria" "Maria Koroleva" "maria@example.org";
             customer "cus_KaiEkaterina" "Ekaterina Lis" "ekaterina@example.org";
             customer "cus_KaiOlga" "Olga Belova" "olga@example.org";
             customer "cus_KaiPavel" "Pavel Gromov" "pavel@example.org";
             customer "cus_KaiTimur" "Timur Akhmetov" "timur@example.org";
             customer "cus_KaiNikita" "Nikita Zuev" "nikita@example.org";
             customer "cus_KaiDmitry" "Dmitry Orlov" "dmitry@example.org";
           ];
         prices = [];
         subscriptions = [];
         intents =
           [
             paid "pi_3QKa1050" 117000 "cus_KaiDmitry" "Order #1050" World.Stripe.Canceled 90;
             paid "pi_3QKb1049" 405000 "cus_KaiNikita" "Order #1049 (duplicate charge, KAI-113)" World.Stripe.Succeeded 81;
             paid "pi_3QKa1049" 405000 "cus_KaiNikita" "Order #1049" World.Stripe.Succeeded 80;
             paid "pi_3QKa1047" 134000 "cus_KaiTimur" "Order #1047" timeout 70;
             paid "pi_3QKa1046" 278000 "cus_KaiPavel" "Order #1046" World.Stripe.Succeeded 60;
             paid "pi_3QKa1044" 312000 "cus_KaiOlga" "Order #1044" timeout 40;
             paid "pi_3QKa1043" 99000 "cus_KaiMaria" "Order #1043" World.Stripe.Processing 30;
             paid "pi_3QKa1042" 245000 "cus_KaiEkaterina" "Order #1042" World.Stripe.Succeeded 20;
             paid "pi_3QKa1041" 189000 "cus_KaiMaria" "Order #1041" World.Stripe.Succeeded 10;
           ];
       });
    aws =
      {
        World.Aws.account = "kaiten-prod";
        account_id = "730918264455";
        region = "eu-central-1";
        functions =
          [
            { function_name = "kaiten-receipts"; runtime = "python3.12"; memory = 512; timeout = 30; modified = "2026-11-12T11:00:00Z" };
            { function_name = "kaiten-push-fanout"; runtime = "nodejs20.x"; memory = 256; timeout = 15; modified = "2026-11-15T09:30:00Z" };
          ];
        buckets = [ { bucket = "kaiten-prod-menus"; created = "2025-02-01T08:00:00Z" }; { bucket = "kaiten-prod-receipts"; created = "2025-02-01T08:05:00Z" } ];
        instances =
          [
            ("i-0a1f3c9e2b7d40001", "kaiten-eks-node-1", "m6i.xlarge", "eu-central-1a", 71);
            ("i-0b2e4d0f3c8a50002", "kaiten-eks-node-2", "m6i.xlarge", "eu-central-1b", 64);
            ("i-0c3d5e1a4d9b60003", "kaiten-eks-node-3", "m6i.xlarge", "eu-central-1c", 58);
            ("i-0d4e6f2b5e0c70004", "kaiten-ci-runner", "c6i.2xlarge", "eu-central-1a", 37);
            ("i-0e5f7a3c6f1d80005", "kaiten-bastion", "t3.micro", "eu-central-1a", 2);
            ("i-0f6a8b4d7a2e90006", "kaiten-sbp-proxy-standby", "t3.small", "eu-central-1b", 0);
          ];
        stopped = [ "i-0f6a8b4d7a2e90006" ];
        alarms =
          [
            ("kaiten-prod-checkout-5xx", "ALARM", "AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "> 50 in 5 min", "08:56");
            ("kaiten-prod-sbp-latency", "ALARM", "Kaiten/Payments", "SbpLatencyP95", "> 3000 ms", "09:04");
            ("kaiten-prod-rds-cpu", "ALARM", "AWS/RDS", "CPUUtilization", "> 80%", "09:15");
            ("kaiten-prod-sqs-push-backlog", "ALARM", "AWS/SQS", "ApproximateNumberOfMessagesVisible", "> 5000", "07:40");
            ("kaiten-prod-lambda-receipts-errors", "INSUFFICIENT_DATA", "AWS/Lambda", "Errors", "> 5", "09:30");
          ];
        metrics =
          ( ([ "cpu" ], "AWS/RDS", "CPUUtilization", "Percent", [ 34.; 36.; 41.; 44.; 47.; 63.; 78.; 84.; 86.; 82.; 79.; 77. ]),
            [
            ([ "5xx"; "http" ], "AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "Count", [ 3.; 2.; 4.; 3.; 5.; 212.; 268.; 241.; 230.; 251.; 204.; 190. ]);
            ( [ "queue"; "sqs"; "messages"; "push" ],
              "AWS/SQS",
              "ApproximateNumberOfMessagesVisible",
              "Count",
              [ 1200.; 2400.; 4100.; 5600.; 6300.; 6900.; 7200.; 6800.; 6100.; 5900.; 5400.; 5200. ] );
            ] );
      };
    cloudflare =
      {
        World.Cloudflare.zones =
          ( ("023e105f4ecef8ad9ca31a8372d0c353", "kaiten.ru", "Business", 1_840_000, 2_310),
            [
            ("1a2b3c4d5e6f708192a3b4c5d6e7f801", "kaiten.app", "Pro", 612_000, 410);
            ("2b3c4d5e6f708192a3b4c5d6e7f80912", "kaitenpay.ru", "Business", 96_000, 1_120);
            ("3c4d5e6f708192a3b4c5d6e7f8091223", "kaiten-promo.ru", "Free", 48_000, 35);
            ("4d5e6f708192a3b4c5d6e7f809122334", "kaiten.dev", "Free", 3_200, 4);
            ] );
        requests = [ 9800.; 11200.; 12900.; 14100.; 15300.; 14800.; 13900.; 13600.; 14200.; 14900.; 15600.; 16100. ];
        errors = [ 12.; 9.; 14.; 11.; 15.; 640.; 810.; 760.; 720.; 790.; 650.; 610. ];
        workers =
          [
            ("geo-redirect", "kaiten.ru/*", 1_210_000, 14, "3 days ago");
            ("menu-cache", "api.kaiten.ru/v1/restaurants*", 402_000, 2, "yesterday 18:10");
            ("sbp-webhook-relay", "kaitenpay.ru/sbp/*", 38_000, 1_870, "09:12");
            ("promo-ab", "kaiten-promo.ru/*", 48_000, 0, "yesterday 12:30");
            ("onboarding-flags", "kaiten.app/onboarding*", 96_000, 31, "yesterday 17:40");
          ];
      };
    actions =
      {
        World.Actions.repository = "kaiten/app";
        runs =
          [
            (7101, "CI", "feat/onboarding-screens", Some 215, "pull_request", "Lena", 512, "09:24");
            (7099, "CI", "fix/ios-push", Some 216, "pull_request", "Misha", 0, "09:42");
            (7102, "iOS build", "fix/ios-push", Some 216, "pull_request", "Misha", 0, "09:43");
            (7100, "CI", "fix/sbp-payments", Some 212, "pull_request", "Igor", 468, "09:03");
            (7098, "Deploy prod", "main", None, "push", "Igor", 655, "08:44");
            (7096, "CI", "main", None, "push", "Igor", 431, "08:38");
            (7097, "E2E nightly", "main", None, "schedule", "github-actions", 1430, "03:00");
            (7095, "CI", "feat/reorder", Some 214, "pull_request", "Misha", 96, "yesterday 16:20");
          ];
        run_states = [ (7101, `Failure); (7099, `In_progress); (7102, `Queued); (7100, `Success); (7098, `Success); (7096, `Success); (7097, `Failure); (7095, `Cancelled) ];
        jobs =
          [
            (71011, 7101, "lint", 48); (71012, 7101, "unit", 131); (71013, 7101, "e2e", 512); (71014, 7101, "build", 204);
            (70991, 7099, "lint", 45); (70992, 7099, "unit", 0); (70993, 7099, "e2e", 0);
            (71021, 7102, "xcodebuild", 0);
            (71001, 7100, "lint", 51); (71002, 7100, "unit", 140); (71003, 7100, "e2e", 468);
            (70981, 7098, "build", 210); (70982, 7098, "deploy", 445);
            (70971, 7097, "e2e-full", 1430);
            (70951, 7095, "lint", 96);
          ];
        job_states =
          [
            (71011, `Success); (71012, `Success); (71013, `Failed_at "Playwright: onboarding"); (71014, `Success);
            (70991, `Success); (70992, `In_progress); (70993, `Queued);
            (71021, `Queued);
            (71001, `Success); (71002, `Success); (71003, `Success);
            (70981, `Success); (70982, `Success);
            (70971, `Failed_at "Playwright: SBP payment");
            (70951, `Success);
          ];
        failures =
          [
            ( "Playwright: onboarding",
              [
                "Running 24 tests using 4 workers";
                "✓ catalog › filter by cuisine (2.1s)";
                "✘ onboarding › address step is shown before catalog (30.0s)";
                "Error: locator('[data-test=address-input]') not visible: timeout 30000ms";
                "The new-onboarding flag is off in the test environment, so the old onboarding was shown";
                "1 failed, 23 passed (4m 12s)";
              ] );
            ( "Playwright: SBP payment",
              [ "Running Playwright: SBP payment"; "✘ payments › SBP QR is paid (30.0s)"; "Error: SBP sandbox responded 504 Gateway Timeout"; "1 failed, 61 passed" ] );
          ];
      };
    launchdarkly =
      (let flag key name maintainer issue description state rollout updated rules targets =
         let everywhere = { World.Launchdarkly.state = `On; rollout = 100; updated = "2026-11-12T10:00:00Z"; rules = []; targets = [] } in
         {
           World.Launchdarkly.key;
           name;
           maintainer;
           description;
           tags = [ issue; "release" ];
           environments = [ ("production", { World.Launchdarkly.state; rollout; updated; rules; targets }); ("staging", everywhere); ("test", everywhere) ];
         }
       in
       {
         World.Launchdarkly.project = "kaiten";
         title = "Kaiten";
         environments = [ ("production", "Production"); ("staging", "Staging"); ("test", "Test") ];
         flags =
           [
             flag "new-onboarding" "New onboarding: screens 1–3" "Lena" "KAI-105" "New onboarding screens with the address step before the catalog." `On 20 "2026-11-18T08:10:00Z" [ { World.Launchdarkly.description = "Staff first"; attribute = "email"; op = "endsWith"; values = [ "@kaiten.ru" ] } ] [ "user-lena" ];
             flag "checkout-v2" "New checkout 2.4" "Igor" "KAI-111" "Kill switch for the new checkout: turning it off brings back the old address form." `On 100 "2026-11-19T09:10:00Z" [] [];
             flag "sbp-payments" "SBP payments" "Igor" "KAI-104" "Show SBP among the payment methods." `On 50 "2026-11-18T10:10:00Z" [] [];
             flag "ios-push-v2" "Push notifications via the new APNs key" "Misha" "KAI-108" "Send iOS push notifications with the new key and tokens." `On 10 "2026-11-19T11:10:00Z" [] [];
             flag "address-autodetect" "Address auto-detection" "Lena" "KAI-112" "Fill in the address from geolocation at the address step." `Off 0 "2026-11-18T12:10:00Z" [] [];
             flag "reorder-one-tap" "One-tap reorder" "Misha" "KAI-109" "A \"Reorder\" button in the order history." `Off 0 "2026-11-19T13:10:00Z" [] [];
           ];
       });
    posthog =
      {
        World.Posthog.project = "Kaiten";
        flags =
          [
            { World.Posthog.id = 21; key = "new-onboarding"; name = "New onboarding screens"; active = `Active; rollout = 20; tags = [ "KAI-105" ] };
            { World.Posthog.id = 22; key = "sbp-payments"; name = "SBP payments"; active = `Active; rollout = 50; tags = [ "KAI-104" ] };
            { World.Posthog.id = 23; key = "address-autodetect"; name = "Address auto-detection"; active = `Inactive; rollout = 0; tags = [ "KAI-112" ] };
          ];
        insights =
          [
            ( 301,
              "Onboarding funnel",
              "All users over 7 days: 8 of 12 interviewees dropped off at the address step, and the data shows the same.",
              "yesterday",
              World.Posthog.Funnel
                [
                  ("Opened the app", 12400);
                  ("Welcome screen", 11200);
                  ("Address step", 9800);
                  ("Catalog", 3900);
                  ("Cart", 2100);
                  ("Payment", 1500);
                  ("Order placed", 1320);
                ] );
            ( 302,
              "new-onboarding: path to the first order",
              "Only users with the new-onboarding flag (20% rollout).",
              "today 09:00",
              World.Posthog.Funnel [ ("New onboarding shown", 2480); ("Address step", 2290); ("Catalog", 1240); ("First order", 610) ] );
            ( 303,
              "Orders by hour (yesterday)",
              "Peaks at lunch and in the evening.",
              "today 00:05",
              World.Posthog.Trend
                {
                  start = (0, 0);
                  step = 60;
                  values = [ 12.; 6.; 3.; 2.; 2.; 4.; 18.; 46.; 88.; 120.; 140.; 210.; 380.; 420.; 300.; 190.; 170.; 260.; 520.; 640.; 590.; 410.; 220.; 90. ];
                } );
            ( 304,
              "Client-side checkout errors",
              "The checkout_error event; rising since 08:50 after the 2.4-rc3 rollout.",
              "09:45",
              World.Posthog.Trend { start = (8, 0); step = 10; values = [ 3.; 4.; 2.; 5.; 4.; 96.; 140.; 131.; 122.; 118.; 109.; 101. ] } );
            ( 305,
              "Active users now",
              "Unique users over 10 minutes.",
              "09:50",
              World.Posthog.Trend { start = (8, 0); step = 10; values = [ 3100.; 3400.; 3900.; 4300.; 4800.; 4600.; 4200.; 4100.; 4300.; 4500.; 4700.; 4900. ] } );
          ];
      };
    docker =
      {
        World.Docker.containers =
          [
            ("a1f3c9e2b7d4", "kaiten-api", "kaiten/api:dev", "0.0.0.0:8080->8080/tcp");
            ("b2e4d0f3c8a5", "kaiten-checkout", "kaiten/checkout:dev", "0.0.0.0:8081->8081/tcp");
            ("c3d5e1a4d9b6", "kaiten-payments", "kaiten/payments:dev", "0.0.0.0:8082->8082/tcp");
            ("d4e6f2b5e0c7", "kaiten-push", "kaiten/push:dev", "0.0.0.0:8083->8083/tcp");
            ("e5f7a3c6f1d8", "kaiten-web", "kaiten/web:dev", "0.0.0.0:3000->3000/tcp");
            ("f6a8b4d7a2e9", "sbp-mock", "kaiten/sbp-mock:1.2", "0.0.0.0:9090->9090/tcp");
            ("a7b9c5e8b3f0", "postgres", "postgres:16", "0.0.0.0:5432->5432/tcp");
            ("b8c0d6f9c4a1", "redis", "redis:7-alpine", "0.0.0.0:6379->6379/tcp");
          ];
        states = [ ("b2e4d0f3c8a5", `Exited (1, "3 minutes ago")); ("e5f7a3c6f1d8", `Up "40 minutes") ];
        images =
          [
            ("sha256:3f9a1c", "kaiten/api", "dev", "212MB", "2 hours ago");
            ("sha256:7b2e4d", "kaiten/checkout", "dev", "188MB", "2 hours ago");
            ("sha256:9c4f6e", "kaiten/payments", "dev", "176MB", "yesterday");
            ("sha256:1d5a7b", "kaiten/push", "dev", "143MB", "3 days ago");
            ("sha256:4e6b8c", "kaiten/web", "dev", "96MB", "40 minutes ago");
            ("sha256:6f7c9d", "kaiten/sbp-mock", "1.2", "54MB", "2 weeks ago");
            ("sha256:8a8d0e", "postgres", "16", "432MB", "a month ago");
            ("sha256:0b9e1f", "redis", "7-alpine", "41MB", "a month ago");
          ];
        logs =
          [
            ( "kaiten-checkout",
              [
                "listening on :8081";
                "POST /v1/checkout user=2 address=\"\"";
                "TypeError: Cannot read properties of undefined (reading 'street')";
                "    at buildDelivery (src/checkout.ts:88:31)";
                "process exited with code 1";
              ] );
            ("sbp-mock", [ "sbp-mock 1.2: mode=slow, delay=30000ms (reproducing KAI-104)"; "POST /qr -> 504 after 30000ms" ]);
            ("kaiten-push", [ "APNs sandbox: BadDeviceToken (KAI-108)"; "FCM: sent 12" ]);
            ("postgres", [ "database system is ready to accept connections" ]);
          ];
        quiet = [ "listening"; "GET /healthz 200" ];
      };
  }
