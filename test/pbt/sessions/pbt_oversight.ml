open QCheck2

let sessions = Protocol.[ Goal_session { goal = Goal_id "g1" }; Thread_session { conversation = Conversation_id "01J0000000000000000000000T" } ]

(** One thing the log records: a choice made in one of the chats, or something unrelated. *)
type step = Chose of int * Protocol.edits_choice | Unrelated of int

let print_step = function
  | Chose (at, choice) -> Printf.sprintf "chose %d %s" at (Yojson.Safe.to_string (Protocol.edits_choice_to_json choice))
  | Unrelated n -> Printf.sprintf "unrelated %d" n

let step =
  Gen.(
    oneof
      [
        map2 (fun at choice -> Chose (at, choice)) (int_bound 1) (oneof_list Protocol.[ Edits_review_each; Edits_trust_chat; Edits_trust_all ]);
        map (fun n -> Unrelated n) nat_small;
      ])

let logged steps =
  List.mapi
    (fun seq step ->
      let body : Protocol.body =
        match step with
        | Chose (at, choice) -> Chat_edits_chosen { session = List.nth sessions at; choice }
        | Unrelated n -> Goal_created { goal = Goal_id (Printf.sprintf "g%d" (n + 2)); text = "unrelated" }
      in
      { Protocol.seq = seq + 1; ts = float_of_int seq; session = Protocol.Session_id "s"; body })
    steps

let write path json = Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel json)

(** What the person's [agents.json] holds before Trust all chats: nothing, an object with these keys, or text that is not an object. *)
type before = Missing | Fields of (string * Yojson.Safe.t) list | Broken of string

let () =
  let expected steps at (edits : Sessions.Settings.edits) (person : Sessions.Oversight.person) : Protocol.edits_review =
    let own =
      List.fold_left
        (fun own step ->
          match step with
          | Chose (said, Protocol.Edits_review_each) when said = at -> Some `Review
          | Chose (said, Edits_trust_chat) when said = at -> Some `Trust
          | Chose _ | Unrelated _ -> own)
        None steps
    in
    match (edits, own, person) with
    | Ask_before_changes, _, _ -> Edits_file_by_file
    | Autonomous, Some `Review, _ -> Edits_file_by_file
    | Autonomous, Some `Trust, _ -> Edits_trusted_chat
    | Autonomous, None, Trusts_all -> Edits_trusted_all
    | Autonomous, None, Asks -> Edits_asked
  in
  let before =
    let value = Gen.oneof [ Gen.map (fun s -> `String s) (Gen.oneof_list [ "all_chats"; "ask"; ""; "autonomous"; "ask_before_changes"; "shared" ]); Gen.return `Null ] in
    let field = Gen.pair (Gen.oneof_list [ "edits_trust"; "edits"; "place"; "model"; "note" ]) value in
    Gen.oneof
      [
        Gen.return Missing;
        Gen.map
          (fun fields -> Fields (List.fold_left (fun kept (key, value) -> if List.mem_assoc key kept then kept else kept @ [ (key, value) ]) [] fields))
          (Gen.list_size (Gen.int_range 0 6) field);
        Gen.map (fun text -> Broken text) (Gen.oneof_list [ "[1, 2]"; "\"all_chats\""; "{ not json"; "" ]);
      ]
  in
  Pbt.run
    [
      Test.make ~name:"a chat's own choice wins, then the person's trust in all chats, then the question; edits that wait are always reviewed"
        ~count:(Pbt.count 500)
        ~print:
          Print.(
            quad (list print_step) int
              (function Sessions.Settings.Autonomous -> "autonomous" | Ask_before_changes -> "ask before changes")
              (function Sessions.Oversight.Trusts_all -> "trusts all" | Asks -> "asks"))
        Gen.(quad (list_size (int_range 0 20) step) (int_bound 1) (oneof_list Sessions.Settings.[ Autonomous; Ask_before_changes ]) (oneof_list Sessions.Oversight.[ Asks; Trusts_all ]))
        (fun (steps, at, edits, person) ->
          let events =
            List.map
              (fun event -> Result.get_ok (Protocol.event_of_json (Yojson.Safe.from_string (Yojson.Safe.to_string (Protocol.event_to_json event)))))
              (logged steps)
          in
          Sessions.Oversight.review edits (Sessions.Oversight.of_events (List.nth sessions at) events) person = expected steps at edits person);
      Test.make ~name:"Trust all chats in one chat never changes another chat's own choice, nor its own"
        ~count:(Pbt.count 300) ~print:Print.(list print_step)
        Gen.(list_size (int_range 0 20) step)
        (fun steps ->
          let with_all = steps @ [ Chose (0, Protocol.Edits_trust_all) ] in
          List.for_all
            (fun session -> Sessions.Oversight.of_events session (logged steps) = Sessions.Oversight.of_events session (logged with_all))
            sessions);
      Test.make ~name:"Trust all chats is kept in the person's agents.json: read back after a restart, every other key kept, a file that is not an object left alone"
        ~count:(Pbt.count 200)
        ~print:(function Missing -> "missing" | Fields fields -> Yojson.Safe.to_string (`Assoc fields) | Broken text -> Printf.sprintf "broken %S" text)
        before
        (fun before ->
          let config = Filename.temp_dir "teaide-oversight" "" in
          let path = Filename.concat config "agents.json" in
          (match before with Missing -> () | Fields fields -> write path (Yojson.Safe.to_string (`Assoc fields)) | Broken text -> write path text);
          let settings () = Sessions.Settings.defaults ~project:(Filename.concat config "no-project") ~person:config in
          let earlier = match before with Fields _ -> Some (settings ()) | Missing | Broken _ -> None in
          let first = Sessions.Oversight.person ~config in
          match (before, Sessions.Oversight.trust_all ~config) with
          | Missing, Ok () -> Sessions.Oversight.person ~config = Trusts_all && first = Asks
          | Fields fields, Ok () ->
              let after = match Yojson.Safe.from_file path with `Assoc after -> after | _ -> [] in
              Sessions.Oversight.person ~config = Trusts_all
              && first = (match List.assoc_opt "edits_trust" fields with Some (`String "all_chats") -> Trusts_all | Some _ | None -> Asks)
              && List.for_all (fun (key, value) -> key = "edits_trust" || List.assoc_opt key after = Some value) fields
              && Option.fold ~none:false ~some:(fun (settled : Sessions.Settings.t) -> (settings ()).edits = settled.edits && (settings ()).place = settled.place) earlier
          | Broken text, Error (`Oversight (Sessions.Oversight.Unwritable _)) -> In_channel.with_open_bin path In_channel.input_all = text && Sessions.Oversight.person ~config = Asks
          | Missing, Error _ | Fields _, Error _ | Broken _, Ok () -> false);
    ]
