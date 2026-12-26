open QCheck2

let shuffled seed list = List.map snd (List.sort compare (List.mapi (fun at item -> (Hashtbl.hash (seed, at), item)) list))
let handle text = Result.get_ok (Team.Handle.of_string text)
let people = [ "ravi-patel"; "maya-chen"; "sam-okafor"; "lena-fischer"; "ada" ]
let role = Gen.oneof_list Team.Role.all
let right = Gen.oneof_list Team.Right.all

let profile name : Team.Member.profile =
  { handle = handle name; name; email = name ^ "@dream.dev"; team = (if name = "lena-fischer" then "platform" else "web"); title = ""; layer = None; github = Some (name ^ "-gh") }

let spelled : (Team.Role.t * Team.Right.t list) list =
  [
    (Guest, [ View; Comment ]);
    (Member, [ View; Comment; Ask ]);
    (Builder, [ View; Comment; Ask; Start_goal; Steer ]);
    (Approver, [ View; Comment; Ask; Start_goal; Steer; Rule; Answer_consent; Invite ]);
  ]

let matrix_total =
  Test.make ~name:"the role matrix is total and is the one spelled out: guests read and comment, members ask, builders start and steer, approvers rule, answer consent and invite"
    ~count:(Pbt.count 200) (Gen.pair role right) (fun (role, right) ->
      let granted = Result.is_ok (Team.Permit.grant (Team.Member.seated (profile "ada") role) right) in
      granted = List.mem right (List.assoc role spelled))

let monotone =
  Test.make ~name:"the matrix is monotone: guest ⊆ member ⊆ builder ⊆ approver for every right" ~count:(Pbt.count 300) (Gen.triple role role right) (fun (low, high, right) ->
      let low, high = if Team.Role.rank low <= Team.Role.rank high then (low, high) else (high, low) in
      let holds role = Result.is_ok (Team.Permit.grant (Team.Member.seated (profile "ada") role) right) in
      (not (holds low)) || holds high)

let settled =
  let body =
    Gen.map2
      (fun at widget ->
        let widget = Protocol.Widget_id widget in
        match at with
        | 0 -> Protocol.Widget_installed { widget; title = "A"; source = ""; path = Some "a"; config = None }
        | 1 -> Widget_live { widget; shape = Card_shape; parts = [] }
        | 2 -> Widget_failed { widget; failure = Name_taken }
        | _ -> Chat_vanished { widget })
      (Gen.int_range 0 3) (Gen.oneof_list [ "A"; "B"; "C" ])
  in
  Test.make ~name:"a settled log keeps each widget's first and last standing, everything else, and their order" ~count:(Pbt.count 400) Gen.(list_size (int_range 0 60) body)
    (fun bodies ->
      let events = List.mapi (fun at body -> { Protocol.seq = at + 1; ts = 0.; session = Protocol.Session_id "s"; body }) bodies in
      let kept = Log.settled events in
      let ends events body = List.filter (fun (event : Protocol.event) -> event.body = body) events in
      let edges found = (List.nth_opt found 0, List.nth_opt (List.rev found) 0) in
      List.for_all (fun body -> edges (ends events body) = edges (ends kept body)) bodies
      && List.for_all
           (fun (event : Protocol.event) ->
             match event.body with Widget_installed _ | Widget_live _ -> List.length (ends kept event.body) <= 2 | _ -> List.mem event kept)
           events
      && List.filter (fun event -> List.mem event kept) events = kept
      && Log.settled kept = kept)

let seats =
  Test.make ~name:"a seat bounds the roles it holds, and a role's seat is the cheapest that holds it" ~count:(Pbt.count 200) (Gen.pair (Gen.oneof_list Team.Seat.all) role)
    (fun (seat, role) ->
      let fits = Result.is_ok (Team.Member.make (profile "ada") ~seat ~role) in
      let cheapest = Team.Seat.for_role role in
      fits = (Team.Role.rank role <= Team.Role.rank (Team.Seat.ceiling seat))
      && Result.is_ok (Team.Member.make (profile "ada") ~seat:cheapest ~role)
      && List.for_all (fun other -> Team.Role.rank (Team.Seat.ceiling other) >= Team.Role.rank (Team.Seat.ceiling cheapest) || Result.is_error (Team.Member.make (profile "ada") ~seat:other ~role)) Team.Seat.all)

let commands : (Protocol.command * Team.Right.t) list =
  [
    (Log_since { seq = 0 }, View);
    (Source_watch { sources = [ "mcp:workspace/read_file?{}" ] }, View);
    (Source_watch { sources = [ "integrations"; "mcp:terminal/run_command?{}" ] }, Steer);
    (Source_watch { sources = [ "mcp:node/projects" ] }, Steer);
    (Trust_grant { runs = [] }, Answer_consent);
    (File_open { path = "a" }, View);
    (Layout_commit { device = "d"; form = Desktop_form; layout = ""; changes = [] }, View);
    (Widget_event { widget = Widget_id "w"; version = None; path = `Null; text = None }, View);
    (Comment_reply { thread = Comment_id "c1"; text = "x" }, Comment);
    (Conversation_ask { question = "q"; context = `Null }, Ask);
    (Input_submit { text = "goal" }, Start_goal);
    (File_save { path = "a"; base = ""; text = "" }, Start_goal);
    (Decision_answer { decision = Decision_id "q1"; choice = "y" }, Steer);
    (Goal_stop { goal = Goal_id "g1" }, Steer);
    (Tool_call { call = "c"; integration = "git"; tool = "status"; arguments = `Null }, Steer);
    (Diff_accept { diff = Diff_id "d1" }, Rule);
    (Diff_return { diff = Diff_id "d1"; note = "n" }, Rule);
    (Layer_accept { proposal = Proposal_id "p1" }, Rule);
    (Access_answer { access = Access_id "a1"; answer = Allow_access; note = "" }, Rule);
    (Pull_rule { pull = Pull_id "o/r#1"; ruling = Approve_pull }, Rule);
    (Consent_answer { consent = Consent_id "c1"; grant = "once" }, Answer_consent);
    (Person_invite { name = "Ada"; role = None; hours = None; scope = None; audience = None }, Invite);
    (Invite_revoke { invite = "0123456789abcdef" }, Invite);
  ]

let needed =
  Test.make ~name:"every command needs the right its kind names, so a guest's Accept is refused and an approver's is not" ~count:(Pbt.count 100)
    (Gen.pair (Gen.oneof_list commands) role) (fun ((command, right), role) ->
      Team.Right.needed command = right
      && Result.is_ok (Team.Permit.grant (Team.Member.seated (profile "ada") role) (Team.Right.needed command)) = List.mem right (List.assoc role spelled))

let item = Gen.oneof_list Team.Review.Item.[ Diff (Diff_id "d1"); Diff (Diff_id "d2"); Layer (Proposal_id "p1"); Access (Access_id "a1"); Pull { pull = Pull_id "o/r#7"; revision = "abc" } ]

let ruling =
  Gen.map4
    (fun item who verdict (time, count) ->
      {
        Team.Review.item;
        by = handle who;
        name = who;
        role = Approver;
        verdict = (match verdict with 0 -> Team.Review.Approve | n -> Ask_changes (Printf.sprintf "note %d" n));
        stamp = Option.get (Chat.Stamp.make ~time ~count);
      })
    item (Gen.oneof_list people) (Gen.int_range 0 2)
    (Gen.pair (Gen.int_range 1_700_000_000_000 1_700_000_000_020) (Gen.int_range 0 3))

let rulings = Gen.list_size (Gen.int_range 0 25) ruling

let fold_any_order =
  Test.make ~name:"rulings fold to the same queue in any order and with repeats: each person's latest ruling per item" ~count:(Pbt.count 500) (Gen.pair rulings Gen.int)
    (fun (rulings, seed) ->
      let once = Team.Review.of_list rulings and again = Team.Review.of_list (shuffled seed (rulings @ rulings)) in
      Team.Review.equal once again
      && List.for_all
           (fun (ruling : Team.Review.ruling) ->
             let latest = List.find (fun (found : Team.Review.ruling) -> Team.Handle.compare found.by ruling.by = 0) (Team.Review.rulings once ruling.item) in
             Chat.Stamp.compare latest.stamp ruling.stamp >= 0)
           rulings)

let policy =
  Gen.map
    (fun rules -> Team.Policy.make rules)
    (Gen.list_size (Gen.int_range 0 3)
       (Gen.oneof
          [
            Gen.map (fun n -> Team.Policy.Approvals n) (Gen.int_range 0 3);
            Gen.map2 (fun owner n -> Team.Policy.Owned { owner; approvals = n }) (Gen.oneof_list [ "@dream/web"; "@maya-chen-gh"; "@dream/platform" ]) (Gen.int_range 1 3);
            Gen.pure Team.Policy.Independent;
          ]))

let owners_of path = if String.starts_with ~prefix:"src/http" path then [ "@dream/web" ] else if String.starts_with ~prefix:"docs" path then [ "@maya-chen-gh" ] else [ "@dream/platform" ]
let stands_for handle owners =
  List.concat_map (fun name -> if Team.Handle.compare (Team.Handle.of_name name) handle = 0 then Team.Member.stands_for (Team.Member.seated (profile name) Approver) owners else []) people

let facts =
  Gen.map2
    (fun paths asker -> { Team.Policy.paths; asker = Option.map handle asker })
    (Gen.list_size (Gen.int_range 0 3) (Gen.oneof_list [ "src/http/router.ml"; "docs/index.md"; "deploy/fly.toml" ]))
    (Gen.option (Gen.oneof_list people))

let policy_order =
  Test.make ~name:"policy evaluation is deterministic and order-independent: shuffled paths, rulings and repeats give the same need and standing"
    ~count:(Pbt.count 500) (Gen.quad policy facts rulings Gen.int) (fun (policy, facts, rulings, seed) ->
      let item = Team.Review.Item.Diff (Diff_id "d1") in
      let need = Team.Policy.need policy ~owners_of facts in
      let need' = Team.Policy.need policy ~owners_of { facts with paths = shuffled seed (facts.paths @ facts.paths) } in
      let stand rulings = Team.Policy.stand need ~stands_for (Team.Review.rulings (Team.Review.of_list rulings) item) in
      need = need' && stand rulings = stand (shuffled seed (rulings @ rulings)))

let policy_oracle =
  Test.make ~name:"an item is approved exactly when enough people other than its asker approve, the owners its paths need are among them, and nobody asks for changes"
    ~count:(Pbt.count 500) (Gen.triple policy facts rulings) (fun (policy, facts, rulings) ->
      let item = Team.Review.Item.Diff (Diff_id "d1") in
      let latest = Team.Review.rulings (Team.Review.of_list rulings) item in
      let rules : Team.Policy.rule list = (policy :> Team.Policy.rule list) in
      let counted =
        List.filter
          (fun (ruling : Team.Review.ruling) ->
            not (List.mem Team.Policy.Independent rules && Option.fold ~none:false ~some:(fun asker -> Team.Handle.compare asker ruling.by = 0) facts.asker))
          latest
      in
      let approvers = List.filter_map (fun (ruling : Team.Review.ruling) -> match ruling.verdict with Approve -> Some ruling.by | Ask_changes _ -> None) counted in
      let touched owner = List.exists (fun path -> List.mem owner (owners_of path)) facts.paths in
      let needed = List.fold_left (fun need -> function Team.Policy.Approvals n -> max need n | Owned { owner; approvals } when touched owner -> max need approvals | Owned _ | Independent -> need) 0 rules in
      let owners = List.filter_map (function Team.Policy.Owned { owner; _ } when touched owner -> Some owner | _ -> None) rules in
      let expected =
        if List.exists (fun (ruling : Team.Review.ruling) -> match ruling.verdict with Ask_changes _ -> true | Approve -> false) counted then `Changes
        else if List.length approvers >= needed && List.for_all (fun owner -> List.exists (fun handle -> stands_for handle [ owner ] <> []) approvers) owners then `Approved
        else `Waiting
      in
      match (Team.Policy.stand (Team.Policy.need policy ~owners_of facts) ~stands_for latest, expected) with
      | Approved _, `Approved | Changes_asked _, `Changes | Waiting _, `Waiting -> true
      | _ -> false)

let entropy = Gen.string_size ~gen:Gen.char (Gen.pure 40)

let invites =
  Test.make ~name:"invite links: an expired or revoked invite never admits, a live one admits its person and role, a wrong secret admits nobody, codes and the book read back"
    ~count:(Pbt.count 300)
    (Gen.quad entropy (Gen.float_range 60. 100_000.) (Gen.float_range 0. 200_000.) (Gen.oneof_list [ `Kept; `Revoked ]))
    (fun (entropy, lifetime, after, fate) ->
      let now = 1_800_000_000. in
      let book, invite, code =
        Team.Invite.mint Team.Invite.empty ~now ~lifetime ~by:(handle "ravi-patel") ~handle:(handle "maya-chen") ~name:"Maya Chen" ~role:Approver ~scope:Project ~audience:Anyone ~entropy
      in
      let book = match fate with `Kept -> book | `Revoked -> fst (Result.get_ok (Team.Invite.revoke book ~now ~by:(handle "ravi-patel") invite.id)) in
      let read = Result.get_ok (Team.Invite.of_json (Team.Invite.to_json book)) in
      let at = now +. after in
      let admitted book = Team.Invite.admit book ~now:at code in
      let forged = Result.get_ok (Team.Invite.Code.of_string (invite.id ^ "." ^ String.make 64 '0')) in
      let expected = match fate with `Revoked -> `Refused | `Kept when at >= now +. lifetime -> `Refused | `Kept -> `Admitted in
      Team.Invite.Code.of_string (Team.Invite.Code.to_string code) |> Result.map Team.Invite.Code.to_string = Ok (Team.Invite.Code.to_string code)
      && (match (admitted book, expected) with Ok found, `Admitted -> found.role = Approver && Team.Handle.compare found.handle (handle "maya-chen") = 0 | Error _, `Refused -> true | _ -> false)
      && Result.is_ok (admitted book) = Result.is_ok (admitted read)
      && Result.is_error (Team.Invite.admit book ~now forged))

let codes =
  Test.make ~name:"an invite code reads only as 16 and 64 hex digits joined by a dot" ~count:(Pbt.count 300) Gen.(string_size ~gen:printable (int_range 0 90)) (fun text ->
      match Team.Invite.Code.of_string text with
      | Ok code -> Team.Invite.Code.to_string code = text && String.length text = 81
      | Error _ -> true)

let roster =
  Test.make ~name:"the roster reads back from its JSON, a departed person is never admitted, a seat below its role is left out" ~count:(Pbt.count 200)
    Gen.(list_size (int_range 0 5) (triple (oneof_list people) role (oneof_list [ `Active; `Departed; `Low ])))
    (fun entries ->
      let json =
        `Assoc
          [
            ( "members",
              `List
                (List.map
                   (fun (name, role, fate) ->
                     `Assoc
                       ([ ("handle", `String name); ("name", `String name); ("role", `String (Team.Role.to_string role)) ]
                       @ (match fate with `Low -> [ ("seat", `String "guest") ] | `Active | `Departed -> [])
                       @ match fate with `Departed -> [ ("active", `Bool false) ] | `Active | `Low -> []))
                   entries) );
          ]
      in
      let read = Team.Roster.of_json json in
      let again = Team.Roster.of_json (Team.Roster.to_json read) in
      Team.Roster.entries read = Team.Roster.entries again
      && List.for_all
           (function
             | Team.Roster.Departed (member : Team.Member.t) -> Result.is_error (Team.Roster.admit read member.profile.handle)
             | Active member -> Result.is_ok (Team.Roster.admit read member.profile.handle))
           (Team.Roster.entries read)
      && List.for_all (fun (member : Team.Roster.entry) -> match member with Active m | Departed m -> Team.Role.rank m.role <= Team.Role.rank (Team.Seat.ceiling m.seat)) (Team.Roster.entries read))

let config : Team.Sso.config =
  match
    Team.Sso.read
      ~folder:
        (let dir = Filename.temp_dir "teaide-sso-" "" in
         Out_channel.with_open_bin (Filename.concat dir "sso.json") (fun channel ->
             output_string channel {|{"issuer":"http://idp","client_id":"teaide","roles":{"approvers":"approver","builders":"builder","staff":"member"}}|});
         dir)
  with
  | Ok (Some config) -> config
  | _ -> failwith "sso.json"

let sign ~secret header claims =
  let encode text = Base64.encode_exn ~pad:false ~alphabet:Base64.uri_safe_alphabet text in
  let signing = encode (Yojson.Safe.to_string header) ^ "." ^ encode (Yojson.Safe.to_string claims) in
  signing ^ "." ^ encode Digestif.SHA256.(to_raw_string (hmac_string ~key:secret signing))

let sso =
  Test.make ~name:"an ID token verifies only when HS256-signed with the secret, for this issuer and client, unexpired and answering the nonce; the highest mapped group gives the role"
    ~count:(Pbt.count 300)
    Gen.(pair (oneof_list [ `Good; `Wrong_secret; `None_alg; `Expired; `Other_nonce; `Other_audience; `Other_issuer ]) (list_size (int_range 0 3) (oneof_list [ "approvers"; "builders"; "staff"; "visitors" ])))
    (fun (variant, groups) ->
      let now = 1_800_000_000. in
      let claims =
        `Assoc
          [
            ("iss", `String (if variant = `Other_issuer then "http://evil" else "http://idp"));
            ("aud", `String (if variant = `Other_audience then "someone" else "teaide"));
            ("exp", `Int (if variant = `Expired then 1_700_000_000 else 1_900_000_000));
            ("nonce", `String (if variant = `Other_nonce then "n2" else "n1"));
            ("sub", `String "u1");
            ("email", `String "maya@dream.dev");
            ("name", `String "Maya Chen");
            ("groups", `List (List.map (fun group -> `String group) groups));
          ]
      in
      let header = `Assoc [ ("alg", `String (if variant = `None_alg then "none" else "HS256")); ("typ", `String "JWT") ] in
      let token = sign ~secret:(if variant = `Wrong_secret then "other" else "s3cret") header claims in
      let verified = Team.Sso.verify config ~secret:"s3cret" ~nonce:"n1" ~now token in
      let best = List.fold_left (fun best group -> max best (match group with "approvers" -> 3 | "builders" -> 2 | "staff" -> 1 | _ -> 0)) 0 groups in
      (match (variant, verified) with `Good, Ok claims -> claims.email = "maya@dream.dev" | `Good, Error _ -> false | _, Ok _ -> false | _, Error _ -> true)
      && Option.fold ~none:(best = 0) ~some:(fun role -> Team.Role.rank role = best) (Team.Sso.role config groups))

let unverified =
  Test.make ~name:"an ID token whose provider has not verified the email is refused, so it cannot take over a roster entry by address"
    ~count:(Pbt.count 50)
    Gen.(oneof_list [ `Bool false; `String "false"; `Bool true; `Null ])
    (fun verified ->
      let claims =
        `Assoc
          ([ ("iss", `String "http://idp"); ("aud", `String "teaide"); ("exp", `Int 1_900_000_000); ("nonce", `String "n1"); ("sub", `String "u1"); ("email", `String "maya@dream.dev"); ("groups", `List [ `String "staff" ]) ]
          @ match verified with `Null -> [] | given -> [ ("email_verified", given) ])
      in
      match (verified, Team.Sso.verify config ~secret:"s3cret" ~nonce:"n1" ~now:1_800_000_000. (sign ~secret:"s3cret" (`Assoc [ ("alg", `String "HS256") ]) claims)) with
      | (`Bool false | `String "false"), Error (`Sso Team.Sso.Unverified_email) -> true
      | (`Bool true | `Null), Ok _ -> true
      | _ -> false)

let claims =
  Test.make ~name:"an invite or a new SSO person never gets a handle the roster or the owner already holds, whatever name they are given"
    ~count:(Pbt.count 60)
    Gen.(pair (oneof_list [ "Ravi Patel"; "Maya Chen"; "maya chen!"; "MAYA-CHEN"; "Sam Okafor"; "Lena"; "" ]) (oneof_list [ `Invite; `Sso ]))
    (fun (name, way) ->
      let project = Filename.temp_dir "teaide-pbt-claims" "" in
      let org = Filename.concat project "org" in
      Unix.mkdir org 0o700;
      Out_channel.with_open_bin (Filename.concat org "people.json") (fun channel ->
          output_string channel
            {|{"members":[{"handle":"ravi-patel","name":"Ravi Patel","email":"ravi@dream.dev","seat":"full","role":"approver","github":"ravi-gh"},{"handle":"maya-chen","name":"Maya Chen","email":"maya@dream.dev","seat":"full","role":"approver","github":"maya-gh"},{"handle":"lena","name":"Lena","email":"lena@dream.dev","seat":"guest","role":"guest","active":false}]}|});
      Fun.protect ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote project))) (fun () ->
          match Log.open_ ~dir:project with
          | Error _ -> false
          | Ok log ->
              let door = Team.Door.create log ~session:(Protocol.Session_id "s") ~project ~org ~owner:(profile "ravi-patel") in
              let held = [ "ravi-patel"; "maya-chen"; "lena" ] in
              let fresh handle = not (List.mem (Team.Handle.to_string handle) held) in
              match way with
              | `Invite -> (
                  match Team.Door.invite door (Result.get_ok (Team.Permit.grant (Team.Door.owner door) Invite)) ~name ~role:Approver ~hours:1 ~scope:Project ~audience:Anyone with
                  | Ok (invite, code) ->
                      fresh invite.handle
                      && Option.fold ~none:false ~some:(fun ((member : Team.Member.t), _) -> fresh member.profile.handle && member.profile.github = None) (Team.Door.enter door ~way:Straight (Team.Invite.Code.to_string code))
                  | Error _ -> false)
              | `Sso -> (
                  match Team.Door.sign_in door { subject = "u9"; email = "new@elsewhere.dev"; name; groups = [] } Member ~issuer:"http://idp" with
                  | Ok ((member : Team.Member.t), _) -> fresh member.profile.handle && member.profile.github = None
                  | Error _ -> false)))

let isolation =
  Test.make ~name:"a person's own layers never appear in another person's effective desktop, and each gets their own role layer" ~count:(Pbt.count 60)
    Gen.(list_size (int_range 0 4) (pair (oneof_list [ "owner"; "maya-chen"; "sam-okafor" ]) (oneof_list [ "Personal"; "Extra"; "PersonalHere" ])))
    (fun files ->
      let project = Filename.temp_dir "teaide-people-" "" in
      let config = Filename.concat project "config" in
      let rec made dir = if not (Sys.file_exists dir) then (made (Filename.dirname dir); Sys.mkdir dir 0o755) in
      let viewer = function "owner" -> Layers.Stack.Owner | handle -> Member { handle; layer = Some (if handle = "maya-chen" then "Lead" else "Backend") } in
      let starter = Filename.concat project "Start.elm" in
      Out_channel.with_open_bin starter (fun channel -> output_string channel "module Start exposing (starter)\n");
      List.iter
        (fun role ->
          made (List.fold_left Filename.concat config [ "org"; "roles" ]);
          Out_channel.with_open_bin (List.fold_left Filename.concat config [ "org"; "roles"; role ^ ".elm" ]) (fun channel ->
              output_string channel (Printf.sprintf "module %s exposing (layer)\n" role)))
        [ "Lead"; "Backend" ];
      List.iter
        (fun (who, name) ->
          let places = { Layers.Stack.config; project; pack = "start"; starter; viewer = viewer who } in
          let folder =
            if name = "PersonalHere" then Filename.dirname (Result.get_ok (Layers.Stack.target places Person_here_scope)) else Layers.Stack.folder ~config (viewer who)
          in
          made folder;
          Out_channel.with_open_bin (Filename.concat folder (name ^ ".elm")) (fun channel -> output_string channel (Printf.sprintf "module %s exposing (layer)\n" name)))
        files;
      let stack who = Result.get_ok (Layers.Stack.discover { config; project; pack = "start"; starter; viewer = viewer who }) in
      let own who = List.filter_map (fun (layer : Layers.Stack.layer) -> match layer.scope with Person_scope | Person_here_scope -> Some layer.path | _ -> None) (stack who).layers in
      let roles who = List.filter_map (fun (layer : Layers.Stack.layer) -> match layer.scope with Role_scope { name } -> Some name | _ -> None) (stack who).layers in
      let everyone = [ "owner"; "maya-chen"; "sam-okafor" ] in
      let isolated =
        List.for_all
          (fun who -> List.for_all (fun other -> other = who || List.for_all (fun path -> not (List.mem path (own other))) (own who)) everyone)
          everyone
      in
      let counted = List.for_all (fun who -> List.length (own who) = List.length (List.sort_uniq compare (List.filter (fun (owner, _) -> owner = who) files))) everyone in
      let surfaces = List.sort_uniq compare (List.map (fun who -> Layers.Stack.surface (stack who)) everyone) in
      let own_roles = (roles "maya-chen", roles "sam-okafor") in
      ignore (Sys.command ("rm -rf " ^ Filename.quote project));
      isolated && counted && own_roles = ([ "Lead" ], [ "Backend" ]) && List.length surfaces = 3)

let scope =
  Gen.(
    oneof
      [
        return Team.Invite.Scope.Project;
        map (fun key -> Team.Invite.Scope.Chat (Result.get_ok (Team.Room.of_key key))) (oneof_list [ "goal:g1"; "thread:t9"; "goal:g1@sqlgg"; "goal:g1:x" ]);
      ])

let scopes =
  Test.make ~name:"an invite's scope reads back from its words, the protocol and the book, and nothing else reads as one"
    ~count:(Pbt.count 300)
    Gen.(triple scope (string_size ~gen:printable (int_range 0 12)) entropy)
    (fun (scope, noise, entropy) ->
      let book, _, _ =
        Team.Invite.mint Team.Invite.empty ~now:1_800_000_000. ~lifetime:60. ~by:(handle "ravi-patel") ~handle:(handle "maya-chen") ~name:"Maya Chen" ~role:Member ~scope ~audience:Anyone ~entropy
      in
      Team.Invite.Scope.of_string (Team.Invite.Scope.to_string scope) = Ok scope
      && Team.Invite.Scope.of_protocol (Team.Invite.Scope.to_protocol scope) = Ok scope
      && Result.bind (Protocol.invite_scope_parsed (Protocol.invite_scope_to_json (Team.Invite.Scope.to_protocol scope) :> Yojson.Safe.t)) Team.Invite.Scope.of_protocol = Ok scope
      && List.map (fun (invite : Team.Invite.t) -> invite.scope) (Team.Invite.invites (Result.get_ok (Team.Invite.of_json (Team.Invite.to_json book)))) = [ scope ]
      && (match Team.Invite.Scope.of_string noise with
         | Ok Project -> noise = "project"
         | Ok (Chat room) -> noise = "chat:" ^ Team.Room.to_key room
         | Error _ ->
             noise <> "project"
             && not (String.starts_with ~prefix:"chat:" noise && Result.is_ok (Team.Room.of_key (String.sub noise 5 (String.length noise - 5))))))

let ceiling =
  Test.make
    ~name:"an invite never brings in a role above its inviter's, opens the project or the one chat it names, only an approver mints one, and a revoked one never admits"
    ~count:(Pbt.count 40)
    Gen.(quad role role scope (oneof_list [ `Kept; `Revoked ]))
    (fun (runner, asked, scope, fate) ->
      let project = Filename.temp_dir "teaide-pbt-ceiling" "" in
      Fun.protect ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote project))) (fun () ->
          match Log.open_ ~dir:project with
          | Error _ -> false
          | Ok log -> (
              let door = Team.Door.create log ~session:(Protocol.Session_id "s") ~project ~org:(Filename.concat project "org") ~owner:(profile "ravi-patel") in
              match Team.Permit.grant (Team.Member.seated (profile "lena-fischer") runner) Invite with
              | Error _ -> Team.Role.rank runner < Team.Role.rank Approver
              | Ok permit -> (
                  match (Team.Door.invite door permit ~name:"Sam Okafor" ~role:asked ~hours:1 ~scope ~audience:Anyone, scope) with
                  | Error (`Door (Team.Door.Above_inviter _)), _ -> Team.Role.rank asked > Team.Role.rank runner
                  | Ok (invite, code), _ -> (
                      Team.Role.rank invite.role <= Team.Role.rank runner
                      && invite.scope = scope
                      &&
                      let token = Team.Invite.Code.to_string code in
                      match fate with
                      | `Kept -> Option.is_some (Team.Door.enter door ~way:Straight token)
                      | `Revoked -> Result.is_ok (Team.Door.revoke door permit invite.id) && Option.is_none (Team.Door.enter door ~way:Straight token))
                  | Error _, _ -> false))))

let audience =
  let domain = Gen.map (fun name -> Option.get (Cloud_wire.Domain.of_string (name ^ ".example"))) (Gen.oneof_list [ "acme"; "other" ]) in
  let company domain = Team.Invite.Company { name = Option.get (Cloud_wire.Name.of_string "Acme"); domain } in
  Test.make
    ~name:"a company's link admits only through the cloud, a rule that keeps links inside stops the ones for anyone and the ones for another company, for good, and a link's audience outlives a restart"
    ~count:(Pbt.count 60)
    Gen.(quad (option domain) (option domain) (oneof_list [ Team.Door.Straight; Through_cloud ]) (oneof_list [ `Running; `Restarted ]))
    (fun (kept, only, way, run) ->
      let project = Filename.temp_dir "teaide-pbt-audience" "" in
      Fun.protect ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote project))) (fun () ->
          let log = Result.get_ok (Log.open_ ~dir:project) in
          let opened () = Team.Door.create log ~session:(Protocol.Session_id "s") ~project ~org:(Filename.concat project "org") ~owner:(profile "ravi-patel") in
          let door = opened () in
          let permit = Result.get_ok (Team.Permit.grant (Team.Member.seated (profile "ravi-patel") Approver) Invite) in
          let minted door audience = Team.Door.invite door permit ~name:"Sam Okafor" ~role:Member ~hours:1 ~scope:Project ~audience in
          let invite, code = Result.get_ok (minted door (Option.fold ~none:Team.Invite.Anyone ~some:company kept)) in
          let door = match run with `Running -> door | `Restarted -> opened () in
          let turned = Team.Door.keep door only in
          let admits =
            match (kept, way, only) with
            | None, _, None | Some _, Through_cloud, None -> true
            | Some kept, Through_cloud, Some only -> Cloud_wire.Domain.equal kept only
            | None, _, Some _ | Some _, Straight, _ -> false
          in
          (turned = `Turned) = Option.is_some only
          && Team.Door.keep door only = `Same
          && Option.is_some (Team.Door.enter door ~way (Team.Invite.Code.to_string code)) = admits
          && Option.is_some (Team.Door.keyed door ~way invite.id) = admits
          && Result.is_error (minted door Anyone) = Option.is_some only
          &&
          let stays = match (kept, only) with _, None -> true | None, Some _ -> false | Some kept, Some only -> Cloud_wire.Domain.equal kept only in
          let live door = List.exists (fun (held : Team.Invite.t) -> held.id = invite.id && held.state = Live) (Team.Door.invites door) in
          let relaxed = Team.Door.keep door None in
          (relaxed = `Turned) = Option.is_some only
          && live door = stays
          && Option.is_some (Team.Door.enter door ~way:Through_cloud (Team.Invite.Code.to_string code)) = stays
          && live (opened ()) = stays))

let sight =
  let session = Protocol.Session_id "s" in
  let whose (Protocol.Widget_id name) : Team.Sight.whose = match name with "Devices" | "People" -> Owners | _ -> Anyones in
  let about widget =
    let widget = Protocol.Widget_id widget in
    [
      Protocol.Widget_installed { widget; title = "Your devices"; source = "cloud.account"; path = Some "/Users/owner/packs/home/devices/Devices.elm"; config = None };
      Protocol.Widget_waiting { widget; integration = "cloud" };
      Protocol.Widget_dropped { widget; config = None };
      Protocol.Pack_installed { widget; pack = "home" };
      Protocol.Consent_asked
        {
          consent = Protocol.Consent_id "c1";
          asker = For_widget widget;
          call = Teagent_question { question = "sign this computer in to your TeaIDE account" };
          steered = None;
          reach = None;
          said = None;
          control = None;
          binds = None;
          question = None;
        };
    ]
  in
  let body =
    Gen.oneof_list
      ([
         (`Owners, Protocol.Device_paired { device = Protocol.Device_id "d1"; name = "iPhone"; pairing = "p1" });
         (`Owners, Protocol.Device_revoked { device = Protocol.Device_id "d1"; by = Protocol.By_owner });
         (`Anyones, Protocol.Invite_revoked { invite = "i1"; by = "gleb" });
         (`Anyones, Protocol.Member_departed { person = "asya"; by = "gleb" });
         (`Anyones, Protocol.Thread_resolved { thread = Protocol.Comment_id "c1"; by = Protocol.Person_id "asya" });
       ]
      @ List.map (fun body -> (`Owners, body)) (about "Devices" @ about "People")
      @ List.map (fun body -> (`Anyones, body)) (about "Clock"))
  in
  Test.make ~name:"a guest's feed is the owner's, in order, without the owner's own devices and widgets; the owner's has every event"
    ~count:(Pbt.count 300) (Gen.list_size (Gen.int_range 0 20) body)
    (fun tagged ->
      let events = List.mapi (fun seq (_, body) -> { Protocol.seq; ts = float_of_int seq; session; body }) tagged in
      let shown reader = List.filter_map (fun event -> snd (Team.Sight.shown reader event)) events in
      shown Owner = events
      && shown (Guest whose) = List.filteri (fun at _ -> match fst (List.nth tagged at) with `Owners -> false | `Anyones -> true) events)

let appearances =
  let session = Protocol.Session_id "s" in
  let apps = [ ("eye-break", Protocol.Widget_id "EyeBreak"); ("pomodoro", Protocol.Widget_id "Pomodoro") ] in
  let act =
    Gen.(
      oneof_weighted
        [
          (2, map (fun app -> `Ask app) (oneof_list apps));
          (3, map3 (fun ask person grant -> `Answer (ask, person, grant)) (int_range 0 5) (oneof_list [ "max"; "asya"; "bo" ]) (oneof_list [ Protocol.Once; Always; Deny; Grant_revoked ]));
          ( 4,
            map2
              (fun app place -> `Appear (app, place))
              (oneof_list apps)
              (oneof_list [ Protocol.Appears_inline; Appears_banner; Appears_cover { seconds = 20 }; Appears_in_bar; Appears_above ]) );
          (1, map (fun app -> `Vanish app) (oneof_list apps));
          (1, map (fun app -> `Granted app) (oneof_list apps));
          (1, map (fun app -> `Removed app) (oneof_list apps));
          (1, map (fun app -> `Placed app) (oneof_list apps));
          (1, return `Other);
        ])
  in
  let body asks = function
    | `Ask (name, widget) ->
        Protocol.Consent_asked
          {
            consent = Protocol.Consent_id (Printf.sprintf "c%d" asks);
            asker = For_widget widget;
            call =
              App_rights { app = name; title = name; version = "1"; author = "a"; standing = Unknown_author; reach = None; rights = [ "chats" ]; access = None };
            steered = None;
            reach = None;
            said = None;
            control = None;
            binds = None;
            question = None;
          }
    | `Answer (ask, person, grant) ->
        Consent_answered { consent = Protocol.Consent_id (Printf.sprintf "c%d" (ask mod max 1 asks)); grant; by = Some { person; name = String.capitalize_ascii person } }
    | `Appear ((_, widget), place) -> Chat_appeared { widget; place }
    | `Vanish (_, widget) -> Chat_vanished { widget }
    | `Granted (name, widget) -> Chat_access_granted { app = name; widget; title = name; rights = []; opens = [] }
    | `Removed (name, _) -> Chat_access_removed { app = name }
    | `Placed (name, _) -> Bar_placed { app = name; standing = In_bar }
    | `Other -> Chat_queue_started { number = 1 }
  in
  Test.make
    ~name:"a widget's appearance in chats (inline, banner, cover, bar), its access and its place reach the owner who installed and allowed it, never a guest, whoever answered its ask"
    ~count:(Pbt.count 300) (Gen.list_size (Gen.int_range 0 30) act)
    (fun acts ->
      let events =
        List.rev
          (snd
             (List.fold_left
                (fun (asks, events) act ->
                  ( (match act with `Ask _ -> asks + 1 | _ -> asks),
                    { Protocol.seq = List.length events + 1; ts = float_of_int (List.length events); session; body = body asks act } :: events ))
                (0, []) acts))
      in
      let read reader = List.filter_map (fun event -> snd (Team.Sight.shown reader event)) events in
      read Owner = events
      && read (Guest (fun _ -> Anyones))
         = List.filter
             (fun (event : Protocol.event) ->
               match event.body with
               | Chat_appeared _ | Chat_vanished _ | Chat_access_granted _ | Chat_access_removed _ | Bar_placed _ | Consent_asked { call = App_rights _; _ } -> false
               | _ -> true)
             events)

let owners_asks =
  let event n body : Protocol.event = { seq = n + 1; ts = float_of_int n; session = Protocol.Session_id "s"; body } in
  let ask n (asker : Protocol.asker) call =
    event n
      (Consent_asked { consent = Protocol.Consent_id (Printf.sprintf "c%d" n); asker; call; steered = None; reach = None; said = None; control = None; binds = None; question = None })
  in
  let kind =
    Gen.oneof_list
      [
        `Widget (Protocol.Widget_id "EyeBreak");
        `Widget (Protocol.Widget_id "Pomodoro");
        `Granted (Protocol.Widget_id "Grafana");
        `Widget_call (Protocol.Widget_id "WhosHere");
        `Agent (Protocol.Agent_id "a1");
      ]
  in
  Test.make
    ~name:
      "what is the owner's (a widget's ask for its rights, its access to chats, its place in the bar) no guest sees or settles, whatever their role, while the owner settles it all and a guest who may still answers an agent's asks"
    ~count:(Pbt.count 300)
    Gen.(triple (list_size (int_range 1 8) kind) (int_range 0 7) (triple role (oneof_list [ "once"; "always"; "deny" ]) (oneof_list [ Protocol.In_bar; Out_of_bar ])))
    (fun (kinds, pick, (role, grant, standing)) ->
      let events =
        List.mapi
          (fun n kind ->
            match kind with
            | `Widget (Protocol.Widget_id name as widget) ->
                ask n (For_widget widget)
                  (App_rights { app = name; title = name; version = "1"; author = "a"; standing = Unknown_author; reach = None; rights = [ "chats" ]; access = None })
            | `Granted (Protocol.Widget_id name as widget) -> event n (Chat_access_granted { app = name; widget; title = name; rights = [ "chats" ]; opens = [] })
            | `Widget_call widget -> ask n (For_widget widget) (Integration_call { integration = "github"; tool = "push"; arguments = `Null })
            | `Agent agent -> ask n (For_agent agent) (Integration_call { integration = "github"; tool = "push"; arguments = `Null }))
          kinds
      in
      let n = pick mod List.length kinds in
      let consent = Protocol.Consent_id (Printf.sprintf "c%d" n) in
      let picked = List.nth kinds n in
      let app = match picked with `Widget (Protocol.Widget_id name) | `Granted (Protocol.Widget_id name) | `Widget_call (Protocol.Widget_id name) -> name | `Agent _ -> "stranger" in
      let owners owned = Team.Sight.owners events owned in
      let member = Team.Member.seated (profile "ada") role in
      let answered reader command = Result.map snd (Team.Admission.command member None reader ~owners command) in
      let shown = List.filter_map (fun event -> snd (Team.Sight.shown (Guest (fun _ -> Anyones)) event)) events in
      List.for_all
        (fun (command : Protocol.command) ->
          match (Team.Permit.grant member Answer_consent, picked, command) with
          | Error _, _, _ -> Result.is_error (answered Guest command) && Result.is_error (answered Owner command)
          | Ok _, `Widget _, _ | Ok _, `Granted _, (Chat_access_remove _ | Bar_place _) ->
              answered Guest command = Error Protocol.Owner_only && answered Owner command = Ok command
          | Ok _, _, _ -> answered Guest command = Ok command && answered Owner command = Ok command)
        [ Consent_answer { consent; grant }; Consent_revoke { consent }; Chat_access_remove { app }; Bar_place { app; standing } ]
      && List.for_all2
           (fun kind (event : Protocol.event) ->
             match kind with `Widget _ | `Granted _ -> not (List.memq event shown) | `Widget_call _ | `Agent _ -> List.memq event shown)
           kinds events)

let () = Pbt.run [ matrix_total; monotone; settled; seats; needed; fold_any_order; policy_order; policy_oracle; invites; codes; roster; sso; unverified; claims; isolation; scopes; ceiling; audience; sight; appearances; owners_asks ]
