open QCheck2
open Jsonkit.Primitives

(** A capability of the organization's policy, as [policy.json] writes it. *)
type capability = { title : string option; [@option] [@drop_default] approvers : string list; side : string option [@option] [@drop_default] } [@@deriving json]

(** A grant of the policy. *)
type granted = { person : string; capability : string; by : string; access : string } [@@deriving json]

(** The policy's file, with a setting it keeps for the workspace program. *)
type policy = { access : capability Derived.Keyed.t; grants : granted list; locks : string list } [@@deriving json]

(** A member of [people.json]. *)
type member = { handle : string option; [@option] [@drop_default] name : string option; [@option] [@drop_default] team : string option [@option] [@drop_default] } [@@deriving to_json]

type people = { members : member list } [@@deriving to_json]

(** [profile.json] as a person may have left it. *)
type profile = { person : string option; [@option] [@drop_default] role : string option; [@option] [@drop_default] team : string option [@option] [@drop_default] } [@@deriving to_json]

let unit_test name check = Test.make ~name ~count:1 Gen.unit (fun () -> check ())
let written path json = Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel (Yojson.Basic.to_string json))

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

let steps =
  Test.make ~name:"progress: each step is reached at the first thing after joining that shows it: the tour's last step picked, an access this project asked for granted"
    ~count:(Pbt.count 1000)
    ~print:(fun events -> string_of_int (List.length events))
    Gen.(
      let body =
        oneof_list
          [
            Protocol.Member_joined { person = "sam-okafor"; name = "Sam Okafor"; role = "Backend"; team = "web" };
            Member_joined { person = "maya-chen"; name = "Maya Chen"; role = "Lead"; team = "web" };
            Question_answered { question = Question_id "k1"; answer = "a"; sources = []; tokens = 1; cost_usd = None };
            Goal_created { goal = Goal_id "g1"; text = "DREAM-12" };
            Diff_accepted { diff = Diff_id "d1" };
            Diff_merged { diff = Diff_id "d1"; goal = Goal_id "g1"; commit = "abc" };
            Diff_merged { diff = Diff_id "d2"; goal = Goal_id "g1"; commit = "def" };
            Access_requested { access = Access_id "a1"; capability = "sentry"; reason = "r"; approvers = [] };
            Access_granted { access = Access_id "a1"; by = "Maya Chen" };
            Access_granted { access = Access_id "a2"; by = "Maya Chen" };
            Arrangement_committed { person = Person_id "p1"; device = "d"; form = Desktop_form; layout = "Tour"; changes = [ Layout_picked { host = "Tour/step"; item = "done" } ] };
            Arrangement_committed { person = Person_id "p1"; device = "d"; form = Desktop_form; layout = "Tour"; changes = [ Layout_picked { host = "Tour/step"; item = "routes" } ] };
            Arrangement_committed { person = Person_id "p1"; device = "d"; form = Desktop_form; layout = "Board"; changes = [ Layout_picked { host = "Board/step"; item = "done" } ] };
          ]
      in
      map (List.mapi (fun at body : Protocol.event -> { seq = at + 1; ts = float_of_int (100 + (at * 7)); session = Session_id "s"; body })) (list_size (int_range 0 30) body))
    (fun events ->
      let progress = Onboarding.Progress.of_events ~person:"sam-okafor" events in
      let joined = List.find_index (fun (event : Protocol.event) -> match event.body with Member_joined { person = "sam-okafor"; _ } -> true | _ -> false) events in
      let shows (step : Onboarding.Progress.step) earlier (body : Protocol.body) =
        match (step, body) with
        | Toured, Arrangement_committed { changes; _ } -> List.mem (Protocol.Layout_picked { host = fst Onboarding.Progress.tour; item = snd Onboarding.Progress.tour }) changes
        | Asked, Question_answered _ | Started, Goal_created _ | Accepted, Diff_accepted _ | Merged, Diff_merged _ -> true
        | Allowed, Access_granted { access; _ } ->
            List.exists (fun (event : Protocol.event) -> match event.body with Access_requested { access = asked; _ } -> asked = access | _ -> false) earlier
        | (Joined | Toured | Asked | Allowed | Started | Accepted | Merged), _ -> false
      in
      let first step =
        Option.bind joined (fun joined ->
            let after = List.filteri (fun at _ -> at > joined) events in
            List.find_map
              (fun (at, (event : Protocol.event)) -> if shows step (List.filteri (fun before _ -> before < at) after) event.body then Some event.ts else None)
              (List.mapi (fun at event -> (at, event)) after))
      in
      List.for_all
        (fun step ->
          Onboarding.Progress.at progress step
          = match step with Onboarding.Progress.Joined -> Option.map (fun at -> (List.nth events at).ts) joined | step -> first step)
        Onboarding.Progress.steps)

let recorded =
  Test.make ~name:"progress: a member's time to a first merge is recorded once, the first kept, and the team reads each member's time" ~count:(Pbt.count 100)
    ~print:Print.(list (triple string int (option int)))
    Gen.(list_size (int_range 0 8) (triple (oneof_list [ "ann"; "bob"; "cy" ]) (int_range 0 1000) (option (int_range 1 1000))))
    (fun attempts ->
      let folder = Filename.concat (Filename.temp_dir "teaide-pbt-onboarding" "") "onboarding" in
      let held =
        List.for_all
          (fun (person, joined, merged) ->
            let at ts body : Protocol.event = { seq = 1; ts; session = Session_id "s"; body } in
            let events =
              at (float_of_int joined) (Protocol.Member_joined { person; name = String.capitalize_ascii person; role = "Backend"; team = "web" })
              :: Option.fold ~none:[] ~some:(fun later -> [ at (float_of_int (joined + later)) (Protocol.Diff_merged { diff = Diff_id "d1"; goal = Goal_id "g1"; commit = "abc" }) ]) merged
            in
            Result.is_ok (Onboarding.Progress.record ~folder ~name:(String.capitalize_ascii person) (Onboarding.Progress.of_events ~person events)))
          attempts
      in
      let expected =
        List.sort compare
          (List.filter_map
             (fun person ->
               List.find_map (fun (named, _, merged) -> if String.equal named person then Option.map (fun later -> (person, String.capitalize_ascii person, float_of_int later)) merged else None) attempts)
             [ "ann"; "bob"; "cy" ])
      in
      held && Onboarding.Progress.team ~folder = expected)

let granting =
  Test.make ~name:"organization: only a capability's approvers may grant it, and a grant reads back after the grants and settings already there" ~count:(Pbt.count 200)
    ~print:Print.(triple (list (pair string (list string))) (list string) (pair string string))
    Gen.(
      let handle = oneof_list [ "maya-chen"; "lena-fischer"; "sam-okafor" ] in
      triple
        (map (List.sort_uniq (fun (one, _) (other, _) -> String.compare one other)) (list_size (int_range 0 3) (pair (oneof_list [ "sentry"; "jira"; "notion" ]) (list_size (int_range 0 2) handle))))
        (list_size (int_range 0 3) (oneof_list [ "sentry"; "jira" ]))
        (pair handle (oneof_list [ "sentry"; "jira"; "notion"; "github" ])))
    (fun (capabilities, earlier, (by, wanted)) ->
      let folder = Filename.temp_dir "teaide-pbt-org" "" in
      let before = List.map (fun capability -> { person = "sam-okafor"; capability; by = "maya-chen"; access = "x" }) earlier in
      written (Filename.concat folder "policy.json")
        (policy_to_json
           {
             access = Keyed (List.map (fun (name, approvers) -> (name, { title = None; approvers; side = Some "live" })) capabilities);
             grants = before;
             locks = [ "theme" ];
           });
      let org = Onboarding.Org.read ~folder in
      let read (grant : Onboarding.Org.grant) = { person = grant.person; capability = grant.capability; by = grant.by; access = grant.access } in
      let approves = List.exists (fun (name, approvers) -> String.equal name wanted && List.mem by approvers) capabilities in
      List.map (fun (found : Onboarding.Org.capability) -> (found.capability, found.title, found.approvers, found.side)) org.capabilities
      = List.map (fun (name, approvers) -> (name, name, approvers, Onboarding.Org.Live)) capabilities
      && List.map read org.grants = before
      &&
      match (Onboarding.Org.approver org ~person:by ~capability:wanted, approves) with
      | None, false -> true
      | Some approver, true -> (
          String.equal (Onboarding.Org.approving approver) by
          &&
          match Onboarding.Org.grant org approver ~person:"sam-okafor" ~access:"a9" with
          | Ok granted ->
              let again = Onboarding.Org.read ~folder in
              let added = { person = "sam-okafor"; capability = wanted; by; access = "a9" } in
              List.map read granted.grants = before @ [ added ]
              && List.map read again.grants = before @ [ added ]
              && again.capabilities = org.capabilities
              && Option.map read (Onboarding.Org.granted again ~person:"sam-okafor" ~capability:wanted) = List.find_opt (fun (grant : granted) -> String.equal grant.capability wanted) (before @ [ added ])
              && Result.map (fun (kept : policy) -> kept.locks) (Derived.read policy_of_json (Yojson.Safe.from_file (Filename.concat folder "policy.json"))) = Ok [ "theme" ]
          | Error _ -> false)
      | None, true | Some _, false -> false)

let sheets =
  Test.make ~name:"access requests appended to their sheets in any order read back as the requests of those events" ~count:(Pbt.count 100) Gen.(pair access int)
    (fun (events, seed) ->
      let folder = Filename.concat (Filename.temp_dir "teaide-pbt-access" "") "access" in
      List.for_all (fun event -> Result.is_ok (Onboarding.Access.append ~folder event)) (shuffled seed events)
      && Onboarding.Access.read ~folder = Onboarding.Access.requests events)

let units =
  [
    unit_test "profile: a missing file means not joined; a missing field is named; a file that is no object is unreadable" (fun () ->
        let config = Filename.temp_dir "teaide-pbt-profile" "" in
        let path = Filename.concat config "profile.json" in
        let refused () = match Onboarding.Profile.read ~config with Error (`Profile error) -> Some error | Ok _ -> None in
        let missing = refused () in
        written path (profile_to_json { person = Some "sam-okafor"; role = Some "Backend"; team = None });
        let no_team = refused () in
        written path (profile_to_json { person = Some "sam-okafor"; role = Some "  "; team = Some "web" });
        let blank_role = refused () in
        written path (`List []);
        let not_object = refused () in
        written path (profile_to_json { person = Some " sam-okafor "; role = Some "Backend"; team = Some "web" });
        missing = Some No_profile && no_team = Some (Incomplete "team") && blank_role = Some (Incomplete "role")
        && (match not_object with Some (Unreadable _) -> true | Some _ | None -> false)
        && match Onboarding.Profile.read ~config with Ok profile -> String.equal profile.person "sam-okafor" | Error _ -> false);
    unit_test "organization: a member without a handle is left out, one without a name goes by the handle, and no folder is an empty organization" (fun () ->
        let folder = Filename.temp_dir "teaide-pbt-people" "" in
        written (Filename.concat folder "people.json")
          (people_to_json { members = [ { handle = Some "maya-chen"; name = None; team = Some "web" }; { handle = None; name = Some "Nobody"; team = None }; { handle = Some "lena"; name = Some "Lena"; team = None } ] });
        let org = Onboarding.Org.read ~folder in
        let nowhere = Onboarding.Org.read ~folder:(Filename.concat folder "missing") in
        List.map (fun (member : Onboarding.Org.member) -> (member.handle, member.name)) org.members = [ ("maya-chen", "maya-chen"); ("lena", "Lena") ]
        && String.equal (Onboarding.Org.name org "lena") "Lena" && String.equal (Onboarding.Org.name org "stranger") "stranger"
        && nowhere.members = [] && nowhere.capabilities = [] && nowhere.grants = []);
    unit_test "organization: a capability without a side runs on demo data, and its title is its name" (fun () ->
        let folder = Filename.temp_dir "teaide-pbt-policy" "" in
        written (Filename.concat folder "policy.json") (policy_to_json { access = Keyed [ ("sentry", { title = None; approvers = []; side = None }); ("jira", { title = Some "Jira"; approvers = []; side = Some "LIVE" }) ]; grants = []; locks = [] });
        List.map (fun (found : Onboarding.Org.capability) -> (found.title, found.side)) (Onboarding.Org.read ~folder).capabilities = [ ("sentry", Onboarding.Org.Demo); ("Jira", Demo) ]);
    unit_test "progress: someone who never joined has reached nothing, however much happened" (fun () ->
        let progress =
          Onboarding.Progress.of_events ~person:"sam-okafor"
            [ { seq = 1; ts = 1.; session = Session_id "s"; body = Diff_merged { diff = Diff_id "d1"; goal = Goal_id "g1"; commit = "abc" } } ]
        in
        List.for_all (fun step -> Onboarding.Progress.at progress step = None) Onboarding.Progress.steps && Onboarding.Progress.first_merge progress = None);
  ]

let () = Pbt.run ([ converge; earliest; lines; metric; update; steps; recorded; granting; sheets ] @ units)
