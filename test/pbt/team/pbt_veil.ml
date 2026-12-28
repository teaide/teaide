open QCheck2

type planted = { said : string; kept : string }

let alnum = List.init 26 (fun at -> Char.chr (97 + at)) @ List.init 26 (fun at -> Char.chr (65 + at)) @ List.init 10 (fun at -> Char.chr (48 + at))
let upper = List.init 26 (fun at -> Char.chr (65 + at)) @ List.init 10 (fun at -> Char.chr (48 + at))
let word = alnum @ [ '_'; '-' ]
let run alphabet low high = Gen.(bind (int_range low high) (fun size -> map (String.concat "") (list_size (return size) (map (String.make 1) (oneof_list alphabet)))))
let whole said = { said; kept = said }

let planted =
  Gen.oneof
    [
      Gen.map (fun body -> whole ("ghp_" ^ body)) (run alnum 36 40);
      Gen.map (fun body -> whole ("github_pat_" ^ body)) (run (alnum @ [ '_' ]) 40 60);
      Gen.map (fun body -> whole ("glpat-" ^ body)) (run word 20 26);
      Gen.map (fun body -> whole ("xoxb-" ^ body)) (run (alnum @ [ '-' ]) 20 40);
      Gen.map (fun body -> whole ("xapp-1-" ^ body)) (run alnum 20 40);
      Gen.map (fun body -> whole ("sk-ant-api03-" ^ body)) (run word 30 60);
      Gen.map (fun body -> whole ("sk-proj-" ^ body)) (run word 40 60);
      Gen.map (fun body -> whole ("sk_live_" ^ body)) (run alnum 24 30);
      Gen.map (fun body -> whole ("AKIA" ^ body)) (run upper 16 16);
      Gen.map (fun body -> whole ("AIza" ^ body)) (run word 35 39);
      Gen.map (fun body -> whole ("npm_" ^ body)) (run alnum 36 40);
      Gen.map (fun body -> { said = "Authorization: Bearer " ^ body; kept = body }) (run (alnum @ [ '.'; '_'; '-' ]) 24 48);
      Gen.map
        (fun (first, second, third) -> whole (String.concat "." [ "eyJ" ^ first; second; third ]))
        Gen.(triple (run word 12 30) (run word 12 30) (run word 12 30));
      Gen.map
        (fun lines ->
          let body = String.concat "\n" lines in
          { said = "-----BEGIN OPENSSH PRIVATE KEY-----\n" ^ body ^ "\n-----END OPENSSH PRIVATE KEY-----"; kept = body })
        Gen.(list_size (int_range 1 4) (run (alnum @ [ '+'; '/' ]) 40 64));
      Gen.map (fun (name, body) -> { said = name ^ "=" ^ "a1" ^ body; kept = "a1" ^ body }) Gen.(pair (oneof_list [ "API_TOKEN"; "export DB_PASSWORD"; "client_secret"; "STRIPE_KEY" ]) (run alnum 8 20));
      Gen.map (fun body -> { said = "\"api_key\": \"z9" ^ body ^ "\""; kept = "z9" ^ body }) (run alnum 8 20);
    ]

let separator = Gen.oneof_list [ " "; "\n"; "\t"; "\""; "'"; "("; ")"; ","; ";"; " — " ]

let text secrets =
  Gen.(
    map
      (fun (fillers, seps) ->
        String.concat ""
          (List.concat
             (List.mapi
                (fun at ({ said; _ } : planted) ->
                  [ List.nth fillers (at mod List.length fillers); List.nth seps (at mod List.length seps); said; List.nth seps ((at + 1) mod List.length seps) ])
                secrets)))
      (pair (list_size (int_range 1 4) Pbt.utf8) (list_size (int_range 2 4) separator)))

let messages text =
  let session = Protocol.Session_id "s" and conversation = Protocol.Conversation_id "c1" in
  let logged body = Protocol.inbound_to_json (Logged { seq = 1; ts = 1.; session; body }) in
  let result = `Assoc [ ("content", `List [ `Assoc [ ("type", `String "text"); ("text", `String text) ] ]) ] in
  [
    logged (Room_said { conversation; from = "gleb"; addressed = "Codex"; text; hops = 0 });
    logged (Question_acted { question = Question_id "q1"; action = Action_ran { command = "cat .env"; why = None; outcome = Ran_done { seconds = 0.1 }; output = text } });
    logged (Question_asked { question = Question_id "q1"; text; items = []; conversation = None; turn = None });
    Protocol.inbound_to_json (Replied (Tool_answered { call = "c1"; result }));
    Protocol.inbound_to_json (Replied (File_opened { path = "README.md"; text; version = "v"; access = Writable }));
    (Brought.Wire.down_to_json (Mcp_answer { call = 1; answer = Some (Derived.Foreign.taken (`Assoc [ ("jsonrpc", `String "2.0"); ("id", `Int 1); ("result", result) ])) }) :> Yojson.Safe.t);
    (Brought.Wire.down_to_json (Turn { turn = 1; text = "The room so far:\n" ^ text }) :> Yojson.Safe.t);
    Protocol.inbound_to_json
      (Replied
         (Browser_logged
            { console = [ { level = "error"; text } ]; network = [ { verb = "POST"; status = 201; path = "/api/posts?token=" ^ text; ms = 84 } ]; sites = [ { origin = text; cookies = 2 } ] }));
    Protocol.inbound_to_json
      (Replied
         (Browser_picked
            {
              pick =
                {
                  target = Browser_element { node = 3 };
                  selector = "button#publish";
                  tag = "button \"" ^ text ^ "\" · 96 × 44";
                  box = { x = 1.; y = 2.; width = 96.; height = 44. };
                  html = "<button data-key=\"" ^ text ^ "\">Publish</button>";
                  styles = "color: red;";
                  crop = "data:image/png;base64,iVBORw0KGgo=";
                  source = Some text;
                  path = [ { node = 1; label = text } ];
                  url = "http://127.0.0.1:3000/?" ^ text;
                };
            }));
    Protocol.inbound_to_json
      (Replied
         (Browser_frame
            {
              project = None;
              seq = 4;
              image = Some "data:image/jpeg;base64,/9j/4AAQSkZJRg==";
              width = 960;
              height = 600;
              url = "http://127.0.0.1:3000/" ^ text;
              title = text;
              driver = Person_drives { by = { person = "asya"; name = "Asya" } };
              pointers = [ { person = "asya"; name = "Asya"; x = 1.; y = 2.; outline = Some { box = { x = 1.; y = 2.; width = 3.; height = 4. }; tag = text } } ];
              marks = [];
              pins = 0;
              console = 1;
              network = 1;
            }));
  ]

let rec leaves (json : Yojson.Safe.t) =
  match json with
  | `String text -> [ text ]
  | `Assoc fields -> List.concat_map (fun (_, value) -> leaves value) fields
  | `List items -> List.concat_map leaves items
  | `Null | `Bool _ | `Int _ | `Intlit _ | `Float _ -> []

let contains text part =
  let size = String.length part in
  let rec at from = from + size <= String.length text && (String.sub text from size = part || at (from + 1)) in
  size > 0 && at 0

let folder =
  let made = Filename.temp_dir "teaide-veil-" "" in
  Unix.mkdir (Filename.concat made "deploy") 0o755;
  made

let known = Gen.map (fun body -> "p" ^ body ^ "9") (run (alnum @ [ '-'; '_'; '.'; '~'; '/'; '+'; '@'; '%' ]) 8 24)

let veil value =
  Out_channel.with_open_bin (Filename.concat folder ".env") (fun out -> Out_channel.output_string out ("# local\nDATABASE_URL=" ^ value ^ "\n"));
  Out_channel.with_open_bin (Filename.concat folder "README.md") (fun out -> Out_channel.output_string out "nothing here\n");
  Team.Veil.create ~folder

let () =
  Pbt.run
    [
      Test.make ~name:"no recognised secret, of any shape or known from a file of secrets, survives any message bound for a guest" ~count:(Pbt.count 400)
        ~print:Print.(pair string (list (fun ({ said; _ } : planted) -> said)))
        Gen.(pair known (list_size (int_range 1 6) planted))
        (fun (value, secrets) ->
          let veil = veil value in
          let secrets = { said = value; kept = value } :: secrets in
          let text = QCheck2.Gen.generate1 (text secrets) in
          List.for_all
            (fun message ->
              let drawn = Team.Veil.drawn veil Guest message in
              List.for_all (fun leaf -> List.for_all (fun ({ kept; _ } : planted) -> not (contains leaf kept)) secrets) (leaves drawn)
              || Test.fail_reportf "left in %s" (Yojson.Safe.to_string drawn))
            (messages text));
      Test.make ~name:"a picture the browser sends a guest, as a data URL of base64, arrives whole" ~count:(Pbt.count 200)
        Gen.(triple known (oneof_list [ "png"; "jpeg"; "webp" ]) (run (alnum @ [ '+'; '/' ]) 4 400))
        (fun (value, kind, body) ->
          let veil = veil value in
          let picture = `String ("data:image/" ^ kind ^ ";base64," ^ body ^ "==") in
          Team.Veil.drawn veil Guest (`Assoc [ ("image", picture); ("crop", `List [ picture ]) ]) = `Assoc [ ("image", picture); ("crop", `List [ picture ]) ]);
      Test.make ~name:"a data URL that is not a picture of base64 is read like any other text" ~count:(Pbt.count 200)
        Gen.(pair known planted)
        (fun (value, secret) ->
          let veil = veil value in
          let drawn = Team.Veil.drawn veil Guest (`String ("data:image/png;base64, " ^ secret.said)) in
          List.for_all (fun leaf -> not (contains leaf secret.kept)) (leaves drawn));
      Test.make ~name:"the owner's messages are untouched" ~count:(Pbt.count 300)
        Gen.(triple known (list_size (int_range 0 6) planted) Pbt.json)
        (fun (value, secrets, json) ->
          let veil = veil value in
          let text = QCheck2.Gen.generate1 (text ({ said = value; kept = value } :: secrets)) in
          List.for_all (fun message -> Team.Veil.drawn veil Owner message = message) (json :: messages text));
      Test.make ~name:"drawing for a guest is idempotent" ~count:(Pbt.count 400)
        Gen.(triple known (list_size (int_range 0 6) planted) Pbt.json)
        (fun (value, secrets, json) ->
          let veil = veil value in
          let text = QCheck2.Gen.generate1 (text ({ said = value; kept = value } :: secrets)) in
          List.for_all
            (fun message ->
              let once = Team.Veil.drawn veil Guest message in
              Team.Veil.drawn veil Guest once = once || Test.fail_reportf "%s\nthen\n%s" (Yojson.Safe.to_string once) (Yojson.Safe.to_string (Team.Veil.drawn veil Guest once)))
            (json :: `String text :: messages text));
      Test.make ~name:"a guest never opens a file of secrets or one a secret was found in; the owner opens anything" ~count:(Pbt.count 100)
        Gen.(pair known (oneof_list [ ".env"; ".env.local"; "deploy/id_ed25519"; "deploy/server.pem"; "config/credentials.json"; ".npmrc" ]))
        (fun (value, hidden) ->
          let veil = veil value in
          Team.Veil.opens veil Guest hidden = Error (Protocol.Hidden_from_guests { path = hidden })
          && Team.Veil.opens veil Guest "README.md" = Ok "README.md"
          && Team.Veil.opens veil Owner hidden = Ok hidden
          && Team.Veil.command Guest (File_open { path = hidden }) = Error (Protocol.Hidden_from_guests { path = hidden })
          && Team.Veil.command Guest (Tool_call { call = "c"; integration = "agents"; tool = "chat_file"; arguments = `Assoc [ ("path", `String hidden) ] })
             = Error (Protocol.Hidden_from_guests { path = hidden })
          && Team.Veil.command Owner (File_open { path = hidden }) = Ok (File_open { path = hidden })
          && Team.Veil.command Guest (File_open { path = ".env.example" }) = Ok (File_open { path = ".env.example" }));
      Test.make ~name:"the check names every secret in the chat's steps and the files of secrets, once each" ~count:(Pbt.count 100)
        Gen.(pair known planted)
        (fun (value, secret) ->
          let veil = veil value in
          let session = Protocol.Session_id "s" in
          let ran = Protocol.Question_acted { question = Question_id "q1"; action = Action_ran { command = "gh auth status"; why = None; outcome = Ran_done { seconds = 0.1 }; output = "token: " ^ secret.said ^ "\n" } } in
          let events = List.mapi (fun seq body -> { Protocol.seq; ts = float_of_int seq; session; body }) [ ran; ran ] in
          let found = Team.Veil.check veil events Project in
          List.exists (fun (found : Protocol.secret_found) -> found.place = Secret_in_chat { step = "Ran gh auth status" }) found
          && List.mem { Protocol.kind = Secret_secrets_file; place = Secret_in_file { path = ".env" } } found
          && List.length found = List.length (List.sort_uniq compare found));
      Test.make ~name:"a check after warming the log in pieces, as it grows, says what a fresh look at the whole log says" ~count:(Pbt.count 100)
        Gen.(triple known (list_size (int_range 0 12) (pair (oneof_list [ `Ran; `Answered ]) planted)) (int_range 0 12))
        (fun (value, steps, cut) ->
          let session = Protocol.Session_id "s" in
          let events =
            List.mapi
              (fun seq (step, (secret : planted)) ->
                let body : Protocol.body =
                  match step with
                  | `Ran -> Question_acted { question = Question_id "q1"; action = Action_ran { command = "echo " ^ secret.said; why = None; outcome = Ran_done { seconds = 0.1 }; output = secret.said } }
                  | `Answered -> Question_answered { question = Question_id "q1"; answer = "here: " ^ secret.said; sources = []; tokens = 1; cost_usd = None }
                in
                { Protocol.seq; ts = float_of_int seq; session; body })
              steps
          in
          let warm = veil value in
          Lwt_main.run (Team.Veil.warmed warm (List.take cut events));
          ignore (Team.Veil.check warm (List.take cut events) Project);
          Lwt_main.run (Team.Veil.warmed warm events);
          Team.Veil.check warm events Project = Team.Veil.check (veil value) events Project);
      Test.make ~name:"scanning stays linear: thousands of certificate blocks and one key are read in well under a second" ~count:(Pbt.count 5)
        Gen.(int_range 4000 6000)
        (fun blocks ->
          let text =
            String.concat "" (List.init blocks (fun _ -> "-----BEGIN CERTIFICATE-----\nMIIBszCCAVmgAwIBAgI\n-----END CERTIFICATE-----\n"))
            ^ "-----BEGIN PRIVATE KEY-----\nMIIEvQIBADANBgkqhkiG9w0BAQEFAASC\n-----END PRIVATE KEY-----\n"
          in
          let started = Unix.gettimeofday () in
          let spans = Chat.Redaction.spans text in
          Unix.gettimeofday () -. started < 1.0
          && List.exists (fun ({ shape; _ } : Chat.Redaction.span) -> shape = Private_key) spans
          && not (List.exists (fun ({ first; _ } : Chat.Redaction.span) -> first < String.length text - 200) spans));
    ]
