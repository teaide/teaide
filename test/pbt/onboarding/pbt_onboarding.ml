open QCheck2

let request at = Chat.Ulid.make ~time:1_700_000_000_000 ~entropy:(Printf.sprintf "request%03d" at)
let shuffled seed list = List.map snd (List.sort compare (List.mapi (fun at item -> (Hashtbl.hash (seed, at), item)) list))

let access =
  Gen.(
    list_size (int_range 1 30)
      (map4
         (fun which wall entropy change ->
           ({
              id = Chat.Ulid.make ~time:wall ~entropy;
              request = request which;
              stamp = Option.get (Chat.Stamp.make ~time:wall ~count:0);
              change =
                (match change with
                | 0 -> Requested { person = "sam-okafor"; capability = "sentry"; reason = "errors" }
                | 1 -> Allowed { by = "maya-chen" }
                | _ -> Denied { by = "lena-fischer"; note = "not yet" });
            }
             : Onboarding.Access.event))
         (int_range 0 3) (int_range 1_700_000_000_000 1_700_000_000_050) (string_size (pure 10)) (int_range 0 2)))

let converge =
  Test.make ~name:"access requests read the same whatever order their lines arrive in, duplicates included" ~count:(Pbt.count 500) Gen.(pair access int)
    (fun (events, seed) -> Onboarding.Access.requests events = Onboarding.Access.requests (shuffled seed (events @ events)))

let earliest =
  Test.make ~name:"a request is settled by its earliest answer, and only a request that was made is listed" ~count:(Pbt.count 500) access (fun events ->
      List.for_all
        (fun (found : Onboarding.Access.request) ->
          let answers =
            List.filter_map
              (fun (event : Onboarding.Access.event) ->
                match event.change with
                | Allowed { by } when event.request = found.id -> Some (event, Onboarding.Access.Granted { by })
                | Denied { by; note } when event.request = found.id -> Some (event, Onboarding.Access.Refused { by; note })
                | Requested _ | Allowed _ | Denied _ -> None)
              events
          in
          found.state
          = Option.fold ~none:Onboarding.Access.Waiting ~some:snd
              (List.fold_left (fun first (event, state) -> match first with Some (known, _) when Onboarding.Access.compare known event <= 0 -> first | _ -> Some (event, state)) None answers))
        (Onboarding.Access.requests events)
      && List.for_all
           (fun (found : Onboarding.Access.request) -> List.exists (fun (event : Onboarding.Access.event) -> event.request = found.id && match event.change with Requested _ -> true | _ -> false) events)
           (Onboarding.Access.requests events))

let lines =
  Test.make ~name:"an access event reads back from its JSON" ~count:(Pbt.count 300) access (fun events ->
      List.for_all (fun event -> Onboarding.Access.of_json (Onboarding.Access.to_json event) = Ok event) events)

let journal =
  Gen.(
    let body =
      oneof_list
        [
          Protocol.Question_answered { question = Question_id "k1"; answer = "a"; sources = []; tokens = 1; cost_usd = None };
          Goal_created { goal = Goal_id "g1"; text = "DREAM-12" };
          Diff_accepted { diff = Diff_id "d1" };
          Diff_merged { diff = Diff_id "d1"; goal = Goal_id "g1"; commit = "abc" };
          Diff_merged { diff = Diff_id "d2"; goal = Goal_id "g1"; commit = "def" };
          Member_joined { person = "sam-okafor"; name = "Sam Okafor"; role = "Backend"; team = "web" };
          Member_joined { person = "maya-chen"; name = "Maya Chen"; role = "Lead"; team = "web" };
          Access_requested { access = Access_id "a1"; capability = "sentry"; reason = "r"; approvers = [] };
          Access_granted { access = Access_id "a1"; by = "Maya Chen" };
          Access_granted { access = Access_id "a2"; by = "Maya Chen" };
          Arrangement_committed { person = Person_id "p1"; device = "d"; form = Desktop_form; layout = "Tour"; changes = [ Layout_picked { host = "Tour/step"; item = "done" } ] };
          Arrangement_committed { person = Person_id "p1"; device = "d"; form = Desktop_form; layout = "Tour"; changes = [ Layout_picked { host = "Tour/step"; item = "routes" } ] };
        ]
    in
    map (List.mapi (fun at body : Protocol.event -> { seq = at + 1; ts = float_of_int (100 + (at * 7)); session = Session_id "s"; body })) (list_size (int_range 0 30) body))

let metric =
  Test.make ~name:"the time to a first merged change is the first merge after joining, minus joining; nothing counts before joining" ~count:(Pbt.count 1000) journal
    (fun events ->
      let progress = Onboarding.Progress.of_events ~person:"sam-okafor" events in
      let joined = List.find_map (fun (event : Protocol.event) -> match event.body with Member_joined { person = "sam-okafor"; _ } -> Some event.ts | _ -> None) events in
      let merged =
        Option.bind joined (fun joined ->
            List.find_map (fun (event : Protocol.event) -> match event.body with Diff_merged { commit; _ } when event.ts >= joined -> Some (event.ts, commit) | _ -> None) events)
      in
      Onboarding.Progress.first_merge progress = Option.bind joined (fun joined -> Option.map (fun (at, commit) -> (at -. joined, commit)) merged)
      && List.for_all
           (fun step -> Option.fold ~none:true ~some:(fun at -> Option.fold ~none:false ~some:(fun joined -> at >= joined) joined) (Onboarding.Progress.at progress step))
           Onboarding.Progress.steps
      && (Onboarding.Progress.at progress Allowed = None
         || List.exists (fun (event : Protocol.event) -> match event.body with Access_requested _ -> true | _ -> false) events))

let update =
  Test.make ~name:"a change to an issue written from its type reads back the same, with null as a field left out" ~count:(Pbt.count 300)
    Gen.(tup4 (option Pbt.utf8) (option Pbt.utf8) (option (oneof_list Onboarding.Host.[ To_do; In_progress; Done ])) (option Pbt.utf8))
    (fun (title, status, category, assignee) ->
      let asked = { Onboarding.Host.id = Option.get (Derived.Words.of_string "DREAM-12"); title; status; category; assignee } in
      let nulls = List.map (fun key -> (key, `Null)) [ "title"; "status"; "category"; "assignee" ] in
      let given = Yojson.Basic.Util.to_assoc (Onboarding.Host.updated_to_json asked) in
      Onboarding.Host.updated_of_json (`Assoc given) = asked
      && Onboarding.Host.updated_of_json (`Assoc (given @ List.filter (fun (key, _) -> not (List.mem_assoc key given)) nulls)) = asked)

let () = Pbt.run [ converge; earliest; lines; metric; update ]
