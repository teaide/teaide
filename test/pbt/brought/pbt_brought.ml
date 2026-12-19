open QCheck2

let tokens = Gen.map (fun n -> Option.get (Brought.Tokens.of_int n)) Gen.(int_range 1 500_000)

let rules =
  Gen.(
    oneof_weighted
      [
        (1, pure Brought.Rules.Room_agent_only);
        ( 4,
          map4
            (fun running project_skills own_skills cap -> Brought.Rules.Bring_own { running; project_skills; own_skills; cap })
            (oneof_list [ Brought.Rules.Asks_me; Asks_its_owner; Allowed_in_lane ])
            (oneof_list [ Brought.Rules.Project_skills_on; Project_skills_off ])
            (oneof_list [ Brought.Rules.Own_skills_allowed; Own_skills_not_here ])
            (oneof [ pure Brought.Rules.No_cap; map (fun cap -> Brought.Rules.Capped cap) tokens ]) );
      ])

let guest =
  Gen.map2
    (fun role reach -> { Brought.Rights.role; reach })
    (Gen.oneof_list Team.Role.all)
    (Gen.oneof_list [ Brought.Rights.One_chat; Whole_project ])

let terms =
  Gen.map4
    (fun sight requests skills spend -> { Brought.Terms.sight; requests; skills; spend; joining = Summary })
    (Gen.oneof_list [ Brought.Terms.This_chat; Every_chat_you_see ])
    (Gen.oneof_list [ Brought.Terms.Ask_me; Requests_allowed; Not_taken ])
    (Gen.oneof_list [ Brought.Terms.Used_not_shown; Shared_in_room; Skills_off ])
    tokens

let running_rank = function Brought.Rights.Ask_room_owner -> 0 | Ask_agent_owner -> 1 | Run_in_lane -> 2
let room_running_rank = function Brought.Rules.Asks_me -> 0 | Asks_its_owner -> 1 | Allowed_in_lane -> 2
let role_running_rank = function Team.Role.Guest | Member -> -1 | Builder -> 0 | Approver -> 2
let sight_rank = function Brought.Rights.Its_chat -> 0 | Chats_its_owner_sees -> 1
let reach_rank = function Brought.Rights.One_chat -> 0 | Whole_project -> 1
let terms_sight_rank = function Brought.Terms.This_chat -> 0 | Every_chat_you_see -> 1
let skills_rank = function Brought.Terms.Skills_off -> 0 | Used_not_shown -> 1 | Shared_in_room -> 2
let requests_rank = function Brought.Terms.Not_taken -> 0 | Ask_me -> 1 | Requests_allowed -> 2

let print_case (rules, (guest : Brought.Rights.guest), (terms : Brought.Terms.t)) =
  Printf.sprintf "%s · %s · spend %d"
    (Yojson.Basic.to_string (Protocol.room_agents_to_json (Brought.Rules.to_protocol rules)))
    (Team.Role.to_string guest.role)
    (terms.spend :> int)

let lanes = [ ("asya-codex", "/w/.teaide/lanes/asya-codex"); ("gleb-claude", "/w/.teaide/lanes/gleb-claude") ]

let path =
  Gen.(
    map (String.concat "/")
      (list_size (int_range 0 6) (oneof_list [ "lib"; "src"; ".."; "."; ""; "syntax.ml"; "..."; ".git"; "a b"; "~x"; "\\..\\" ])))

let secret = Gen.(map (fun body -> "sk-" ^ body) (string_size ~gen:(oneof_list [ 'a'; 'b'; 'Z'; '9'; '_'; '-' ]) (int_range 8 24)))

let laced secrets =
  Gen.(
    oneof
      [
        Pbt.utf8;
        map2 (fun text secret -> text ^ secret ^ text) Pbt.utf8 (oneof_list secrets);
        map (fun secret -> String.sub secret 0 (String.length secret / 2)) (oneof_list secrets);
      ])

let up secrets =
  let text = laced secrets in
  let json = Gen.(oneof [ Pbt.json; map (fun text -> `Assoc [ ("command", `String text) ]) text; map (fun text -> `Assoc [ (text, `Int 1) ]) text ]) in
  Gen.(
    oneof
      [
        map3 (fun device author email -> Brought.Wire.Offer { device; author; email; offers = [ { runtime = Runtime_codex; backing = Backing_api_key; skills = [ email ]; instructions = Some [ "AGENTS.md" ] } ] }) text text text;
        map2 (fun tool arguments -> Brought.Wire.Mcp { call = 1; message = Derived.Foreign.taken (`Assoc [ ("method", `String "tools/call"); ("params", `Assoc [ ("name", `String tool); ("arguments", arguments) ]) ]) }) text json;
        map (fun text -> Brought.Wire.Replied { turn = 1; text }) text;
        map (fun why -> Brought.Wire.Turn_failed { turn = 2; why }) text;
        map (fun model -> Brought.Wire.Brought { runtime = Runtime_codex; model; terms = { sight = Sight_this_chat; requests = Requests_ask_me; skills = Skills_off; spend = 5; joining = Some Joining_from_now }; shared = [ model ] }) text;
        pure (Brought.Wire.Spent { tokens = 10; cost = None });
        pure Brought.Wire.Taken_back;
      ])

let contains haystack needle =
  let n = String.length needle in
  let rec at i = i + n <= String.length haystack && (String.sub haystack i n = needle || at (i + 1)) in
  at 0

let () =
  Pbt.run
    [
      Test.make ~name:"a brought agent's rights never exceed the room's, its owner's or her terms" ~count:(Pbt.count 2000) ~print:print_case
        (Gen.triple rules guest terms) (fun (rules, guest, terms) ->
          match (Brought.Rights.effective rules guest terms, rules) with
          | Error Room_agent_only, Room_agent_only -> true
          | Error (Cannot_drive role), Bring_own _ -> role_running_rank role < 0 && role = guest.role
          | Error _, _ -> false
          | Ok _, Room_agent_only -> false
          | Ok rights, Bring_own room ->
              role_running_rank guest.role >= 0
              && running_rank rights.running <= room_running_rank room.running
              && running_rank rights.running <= role_running_rank guest.role
              && sight_rank rights.sight <= reach_rank guest.reach
              && sight_rank rights.sight <= terms_sight_rank terms.sight
              && skills_rank rights.own_skills <= skills_rank terms.skills
              && (room.own_skills = Own_skills_allowed || rights.own_skills = Skills_off)
              && rights.project_skills = room.project_skills
              && requests_rank rights.requests <= requests_rank terms.requests
              && (rights.cap :> int) <= (terms.spend :> int)
              && match room.cap with No_cap -> true | Capped cap -> (rights.cap :> int) <= (cap :> int));
      Test.make ~name:"a relayed call acts only inside the calling agent's own lane" ~count:(Pbt.count 4000)
        ~print:(fun (agent, path) -> agent ^ " → " ^ String.escaped path)
        Gen.(pair (oneof_list [ "asya-codex"; "gleb-claude"; "stranger" ]) path)
        (fun (agent, path) ->
          match Brought.Placement.resolved ~lanes ~agent path with
          | Error (Unknown_agent _) -> not (List.mem_assoc agent lanes)
          | Error (Absolute _ | Outside_lane _ | Empty_path) -> true
          | Ok placed ->
              let lane = List.assoc agent lanes in
              placed.agent = agent && placed.lane = lane
              && String.starts_with ~prefix:(lane ^ "/") (Brought.Placement.absolute placed)
              && not (List.mem ".." (String.split_on_char '/' placed.path)));
      Test.make ~name:"no message up the relay carries a credential of her device" ~count:(Pbt.count 3000) ~print:(fun (_, message) -> Yojson.Basic.to_string (Brought.Wire.up_to_json message))
        Gen.(list_size (int_range 1 3) secret >>= fun secrets -> map (fun message -> (secrets, message)) (up secrets))
        (fun (secrets, message) ->
          match Brought.Wire.Outbound.of_up (Brought.Wire.Secrets.of_list secrets) message with
          | Error (`Wire Carries_credential) -> List.exists (contains (Yojson.Basic.to_string (Brought.Wire.up_to_json message))) secrets
          | Ok sealed -> not (List.exists (contains (sealed :> string)) secrets) && Result.is_ok (Derived.parsed Brought.Wire.up_of_json (sealed :> string)));
    ]
