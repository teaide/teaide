let world =
  {
    Taxonomy.world with
    sentry =
      (let rotation =
         {
           World.Sentry.sha = "7d3f0a92c4e1b85d6a0f2c9e3b7d41a8e5c60b17";
           message = "Rotate DREAM_SECRET and bump dream to b1221293 (#212)";
           author = "Lena Fischer";
           date = "2026-11-19T14:05:00Z";
         }
       in
       let admin_scope =
         {
           World.Sentry.sha = "c2a81e5f97d04b3a6e1f8c0d5b92a7e43f6d1c08";
           message = "Admin: move user pages under Dream.scope \"/admin\" (#209)";
           author = "Ravi Patel";
           date = "2026-11-18T16:40:00Z";
         }
       in
       let browsers total =
         ("browser", [ ("Chrome 131", total * 55 / 100); ("Firefox 132", total * 21 / 100); ("Safari 18.1", total * 18 / 100); ("Edge 131", total * 6 / 100) ])
       in
       {
         World.Sentry.organization = "dream-team";
         region = "https://de.sentry.io";
         project = "dream-web";
         tracker = "https://dream-team.atlassian.net";
         you = { id = "3000"; name = "Sam Okafor"; email = "sam@dream.dev" };
         members =
           [
             { id = "3001"; name = "Maya Chen"; email = "maya@dream.dev" };
             { id = "3002"; name = "Ravi Patel"; email = "ravi@dream.dev" };
             { id = "3003"; name = "Lena Fischer"; email = "lena@dream.dev" };
             { id = "3000"; name = "Sam Okafor"; email = "sam@dream.dev" };
           ];
         teams = [ ("web", "51"); ("platform", "52") ];
         reporters =
           [
             ("Jonas Weber", "jonas.weber@example.com", "Hamburg");
             ("Aiko Tanaka", "aiko@kumo.jp", "Kyoto");
             ("Marta Silva", "marta.silva@example.com", "Porto");
             ("Owen Hughes", "owen@hughes.io", "Cardiff");
           ];
         issues =
           [
             {
               id = "DREAM-3K";
               title = "Failure: Dream.form: CSRF token invalid";
               culprit = "src/server/csrf.ml in verify_csrf_token";
               level = Error;
               status = Unresolved;
               priority = High;
               assignee = Some "Ravi Patel";
               events = 1873;
               users = 642;
               first_seen = "2026-11-20T09:12:31Z";
               last_seen = "2026-11-23T11:41:07Z";
               release = "dream-web@1.4.0";
               request = "POST https://web.dream.dev/login";
               frames =
                 [
                   {
                     World.Sentry.file = "src/http/http.ml";
                     call = "wrap_handler.httpaf_request_handler";
                     line = 127;
                     column = 9;
                     code = "        let%lwt response = user's_dream_handler request in";
                     before = [ "      Lwt.catch begin fun () ->"; "        (* Do the big call. *)" ];
                     after = [ ""; "        (* Extract the Dream response's headers. *)" ];
                   };
                   {
                     file = "src/server/form.ml";
                     call = "form";
                     line = 73;
                     column = 9;
                     code = "        sort_and_check_form ~now (fun string -> string) form request";
                     before = [ "      let form = Formats.from_form_urlencoded body in"; "      if csrf then" ];
                     after = [ "      else"; "        Lwt.return (`Ok (sort form))" ];
                   };
                   {
                     file = "src/server/form.ml";
                     call = "sort_and_check_form";
                     line = 36;
                     column = 5;
                     code = "    begin match%lwt Csrf.verify_csrf_token ~now request (to_value value) with";
                     before = [ "  match csrf_token with"; "  | [_, value] ->" ];
                     after = [ "    | `Ok ->"; "      Lwt.return (`Ok form)" ];
                   };
                   {
                     file = "src/server/csrf.ml";
                     call = "verify_csrf_token";
                     line = 49;
                     column = 5;
                     code = "    log.warning (fun log -> log ~request \"CSRF token could not be verified\");";
                     before = [ ""; "  match Cipher.decrypt ~associated_data:field_name request token with"; "  | None ->" ];
                     after = [ "    `Invalid"; "  | Some token ->" ];
                   };
                 ];
               tags =
                 [
                   ("environment", [ ("production", 1873) ]);
                   ("release", [ ("dream-web@1.4.0", 1873) ]);
                   ("url", [ ("https://web.dream.dev/login", 1544); ("https://web.dream.dev/account/settings", 329) ]);
                   browsers 1873;
                   ("ocaml", [ ("5.2.1", 1873) ]);
                 ];
               cause =
                 Some
                   "Release 1.4.0 rotated DREAM_SECRET but started Dream.run without ~old_secrets, so Cipher.decrypt cannot open CSRF \
                    tokens rendered before the deploy; verify_csrf_token returns `Invalid (src/server/csrf.ml:49) and the login \
                    handler raises on `Invalid_token.";
               suspect = Some rotation;
               ticket = Some "DREAM-15";
               notes =
                 [
                   { author = "Maya Chen"; time = "2026-11-20T09:40:00Z"; text = "Started right after the 1.4.0 deploy. Ravi, can you take it?" };
                   {
                     author = "Ravi Patel";
                     time = "2026-11-20T10:15:00Z";
                     text = "Old login pages still post tokens sealed with the previous secret. Passing it in ~old_secrets should fix it.";
                   };
                 ];
             };
             {
               id = "DREAM-41";
               title = "Failure: Dream.param: missing path parameter \"id\"";
               culprit = "src/server/router.ml in missing_param";
               level = Error;
               status = Unresolved;
               priority = Medium;
               assignee = None;
               events = 214;
               users = 37;
               first_seen = "2026-11-20T09:31:44Z";
               last_seen = "2026-11-23T10:58:19Z";
               release = "dream-web@1.4.0";
               request = "GET https://web.dream.dev/admin/users";
               frames =
                 [
                   {
                     World.Sentry.file = "src/server/router.ml";
                     call = "router.try_node";
                     line = 313;
                     column = 7;
                     code = "      | Scope routes -> try_routes bindings prefix path routes ok fail";
                     before = [ ""; "      | Handler _ -> fail ()" ];
                     after = [ ""; "    in" ];
                   };
                   {
                     file = "src/server/router.ml";
                     call = "router.try_node";
                     line = 308;
                     column = 13;
                     code = "            ok handler request";
                     before = [ "        end"; "        else"; "          if path = [] then" ];
                     after = [ "          else"; "            fail ()" ];
                   };
                   {
                     file = "src/server/router.ml";
                     call = "param";
                     line = 264;
                     column = 5;
                     code = "    with _ -> missing_param request name";
                     before = [ "  | None -> missing_param request name"; "  | Some params ->"; "    try List.assoc name params" ];
                     after = [ "" ];
                   };
                   {
                     file = "src/server/router.ml";
                     call = "missing_param";
                     line = 257;
                     column = 3;
                     code = "  failwith message";
                     before =
                       [
                         "let missing_param request name =";
                         "  let message = Printf.sprintf \"Dream.param: missing path parameter %S\" name in";
                         "  log.error (fun log -> log ~request \"%s\" message);";
                       ];
                     after = [ ""; "let param request name =" ];
                   };
                 ];
               tags =
                 [
                   ("environment", [ ("production", 214) ]);
                   ("release", [ ("dream-web@1.4.0", 214) ]);
                   ("url", [ ("https://web.dream.dev/admin/users", 214) ]);
                   browsers 214;
                   ("ocaml", [ ("5.2.1", 214) ]);
                 ];
               cause =
                 Some
                   "Inside Dream.scope \"/admin\" the route \"/users\" has no :id segment, but its handler calls Dream.param request \
                    \"id\"; List.assoc raises Not_found and param turns it into this Failure (src/server/router.ml:264).";
               suspect = Some admin_scope;
               ticket = Some "DREAM-12";
               notes =
                 [ { author = "Maya Chen"; time = "2026-11-21T09:30:00Z"; text = "Small and self-contained: a good first issue for Sam (DREAM-12)." } ];
             };
             {
               id = "DREAM-2Z";
               title = "Failure: Bad payload";
               culprit = "src/server/session.ml in Cookie.load";
               level = Error;
               status = Resolved;
               priority = Medium;
               assignee = Some "Lena Fischer";
               events = 96;
               users = 41;
               first_seen = "2026-11-04T08:21:10Z";
               last_seen = "2026-11-12T15:47:52Z";
               release = "dream-web@1.3.2";
               request = "GET https://web.dream.dev/dashboard";
               frames =
                 [
                   {
                     World.Sentry.file = "src/server/session.ml";
                     call = "middleware";
                     line = 23;
                     column = 3;
                     code = "  let%lwt session = back_end.load request in";
                     before = [ "let middleware field back_end = fun inner_handler request ->" ];
                     after = [ "  Message.set_field request field session;"; "  let%lwt response = inner_handler request in" ];
                   };
                   {
                     file = "src/server/session.ml";
                     call = "Cookie.load";
                     line = 278;
                     column = 19;
                     code = "                  | _ -> failwith \"Bad payload\")";
                     before = [ "                (* TODO Don't raise. *)"; "                payload |> List.map (function"; "                  | name, `String value -> name, value" ];
                     after = [ "              in"; "              Some {" ];
                   };
                 ];
               tags =
                 [
                   ("environment", [ ("production", 96) ]);
                   ("release", [ ("dream-web@1.3.2", 96) ]);
                   ("url", [ ("https://web.dream.dev/dashboard", 71); ("https://web.dream.dev/account/settings", 25) ]);
                   browsers 96;
                 ];
               cause = None;
               suspect = None;
               ticket = None;
               notes =
                 [
                   {
                     author = "Lena Fischer";
                     time = "2026-11-12T16:10:00Z";
                     text = "Session cookies written by the 1.3.1 beta stored the cart count as a number. Those cookies have expired now.";
                   };
                 ];
             };
             {
               id = "DREAM-4C";
               title = "dream.csrf: CSRF token expired";
               culprit = "src/server/csrf.ml in verify_csrf_token";
               level = Warning;
               status = Ignored;
               priority = Low;
               assignee = None;
               events = 3412;
               users = 1288;
               first_seen = "2026-11-03T16:02:00Z";
               last_seen = "2026-11-23T11:52:36Z";
               release = "dream-web@1.3.2";
               request = "POST https://web.dream.dev/checkout";
               frames =
                 [
                   {
                     World.Sentry.file = "src/server/form.ml";
                     call = "sort_and_check_form";
                     line = 36;
                     column = 5;
                     code = "    begin match%lwt Csrf.verify_csrf_token ~now request (to_value value) with";
                     before = [ "  match csrf_token with"; "  | [_, value] ->" ];
                     after = [ "    | `Ok ->"; "      Lwt.return (`Ok form)" ];
                   };
                   {
                     file = "src/server/csrf.ml";
                     call = "verify_csrf_token";
                     line = 77;
                     column = 9;
                     code = "        log.warning (fun log -> log ~request \"CSRF token expired\");";
                     before = [ "      if expires_at > now then"; "        `Ok"; "      else begin" ];
                     after = [ "        `Expired expires_at"; "      end" ];
                   };
                 ];
               tags =
                 [
                   ("environment", [ ("production", 3412) ]);
                   ("release", [ ("dream-web@1.4.0", 1960); ("dream-web@1.3.2", 1452) ]);
                   ("url", [ ("https://web.dream.dev/checkout", 2310); ("https://web.dream.dev/login", 1102) ]);
                   browsers 3412;
                 ];
               cause = None;
               suspect = None;
               ticket = None;
               notes = [ { author = "Maya Chen"; time = "2026-11-05T11:00:00Z"; text = "Tabs left open for over an hour. Expected, ignoring." } ];
             };
           ];
         releases =
           [
             {
               version = "dream-web@1.4.0";
               created = "2026-11-20T08:50:00Z";
               released = Some "2026-11-20T09:04:00Z";
               commits = [ rotation; admin_scope ];
               deploys = [ { environment = "production"; started = "2026-11-20T08:58:00Z"; finished = "2026-11-20T09:04:00Z" } ];
             };
             {
               version = "dream-web@1.3.2";
               created = "2026-11-03T15:30:00Z";
               released = Some "2026-11-03T15:42:00Z";
               commits =
                 [
                   {
                     sha = "4e9b1d0c6a2f83e7b5d4c1a09f6e2b8d3a7c5e14";
                     message = "Checkout: render Dream.csrf_tag in the payment form (#198)";
                     author = "Ravi Patel";
                     date = "2026-11-03T11:20:00Z";
                   };
                   {
                     sha = "a0f5c3e8d2b74196e0c8a5f3d1b6e9a27c4d8f63";
                     message = "Sessions: switch to Dream.cookie_sessions (#195)";
                     author = "Lena Fischer";
                     date = "2026-11-02T17:05:00Z";
                   };
                 ];
               deploys = [ { environment = "production"; started = "2026-11-03T15:37:00Z"; finished = "2026-11-03T15:42:00Z" } ];
             };
           ];
       });
  }
