open QCheck2

let goal = Protocol.Goal_id "g1"

(** The model of one session: its turns (newest first, each with its words and, once over, its ending), the latest
    turn's phase, its agents and what waits for the person. *)
type model = {
  phase : [ `Absent | `Written | `Live | `Over of Protocol.goal_ending ];
  turns : (int * string * Protocol.goal_ending option) list;
  agents : (int * string) list;  (** Each agent with the turn it works in. *)
  waiting : string list;
  events : Protocol.body list;  (** Newest first. *)
}

let empty = { phase = `Absent; turns = []; agents = []; waiting = []; events = [] }

let endings =
  Protocol.
    [
      Completed { merged = 1 };
      Stopped;
      Over_budget { spent = 500; budget = 400; over = None };
      No_work { reason = "nothing" };
      Plan_failed;
      Plan_unreadable { report = "no json" };
      Isolation_failed { report = "git" };
    ]

let logged model =
  List.mapi (fun seq body -> { Protocol.seq = seq + 1; ts = float_of_int seq; session = Protocol.Session_id "s"; body }) (List.rev model.events)

let step model (action, number) =
  let told body model = { model with events = body :: model.events } in
  let agent = Printf.sprintf "a%d" (List.length model.events + 1) in
  let latest = match model.turns with (number, _, _) :: _ -> number | [] -> 0 in
  let current = List.filter_map (fun (turn, id) -> if turn = latest then Some id else None) model.agents in
  match (action mod 8, model.phase) with
  | 0, `Absent -> told (Goal_created { goal; text = "make a snake" }) { model with phase = `Written; turns = [ (0, "make a snake", None) ] }
  | 1, `Written -> told (Goal_launched { goal; budget = 400; branch = ""; model = "replay" }) { model with phase = `Live }
  | 2, `Live -> told (Agent_spawned { agent = Agent_id agent; goal; parent = None; task = "Write it"; title = None; role = None }) { model with agents = model.agents @ [ (latest, agent) ] }
  | 3, `Live -> (
      match List.nth_opt current (number mod max 1 (List.length current)) with
      | Some asker ->
          let key = Printf.sprintf "q%d" (List.length model.events) in
          told (Decision_asked { decision = Decision_id key; agent = Agent_id asker; question = "Keep it?"; options = [ "Keep" ]; elsewhere = None }) { model with waiting = key :: model.waiting }
      | None -> model)
  | 4, `Live -> (
      match model.waiting with
      | key :: rest -> told (Decision_answered { decision = Decision_id key; choice = "Keep" }) { model with waiting = rest }
      | [] -> model)
  | 5, (`Written | `Live) ->
      let ending = List.nth endings (number mod List.length endings) in
      told (Goal_ended { goal; ending }) { model with phase = `Over ending; waiting = [] }
  | 6, `Over ending ->
      let next = 1 + List.fold_left (fun top (number, _, _) -> max top number) 0 model.turns in
      let text = Printf.sprintf "follow-up %d" next in
      let turns = match model.turns with (n, said, _) :: rest -> (next, text, None) :: (n, said, Some ending) :: rest | [] -> [] in
      told (Goal_followed { goal; turn = next; text; target = To_goal; by = None; comment = None }) { model with phase = `Live; turns; waiting = [] }
  | 7, `Over _ -> (
      match model.turns with
      | (latest, _, _) :: (n, said, Some ending) :: rest ->
          told (Goal_rewound { goal; turn = latest })
            { model with phase = `Over ending; turns = (n, said, Some ending) :: rest; agents = List.filter (fun (turn, _) -> turn <> latest) model.agents }
      | _ -> model)
  | _ -> model

let agrees model =
  let found = Sessions.Standing.of_events goal (logged model) in
  let standing_fits =
    match (found, model.phase) with
    | None, `Absent -> true
    | Some { standing = Starting; _ }, `Written -> true
    | Some { standing = Running; _ }, `Live -> model.waiting = []
    | Some { standing = Needs_you n; _ }, `Live -> n = List.length model.waiting && n > 0
    | Some { standing = Ended ending; _ }, `Over expected -> ending = expected
    | _ -> false
  in
  let turns_fit =
    match found with
    | None -> model.turns = []
    | Some session ->
        List.map (fun (turn : Sessions.Standing.turn) -> (turn.number, turn.text)) (Sessions.Standing.turns session)
        = List.rev_map (fun (number, text, _) -> (number, text)) model.turns
  in
  let follow_fits =
    match (Sessions.Standing.followable found, model.phase) with
    | Ok followable, `Over _ -> followable.next = 1 + List.fold_left (fun top (number, _, _) -> max top number) 0 model.turns
    | Error Unknown, `Absent -> true
    | Error Still_running, (`Written | `Live) -> true
    | _ -> false
  in
  let rewind_fits =
    match (Sessions.Standing.rewindable found, model.phase, model.turns) with
    | Ok rewindable, `Over _, (latest, _, _) :: _ :: _ -> rewindable.dropped.number = latest
    | Error Opening_only, `Over _, [ _ ] -> true
    | Error Still_running, (`Written | `Live), _ -> true
    | Error Unknown, `Absent, _ -> true
    | _ -> false
  in
  standing_fits && turns_fit && follow_fits && rewind_fits

let defaults =
  {
    Sessions.Settings.model = Project_model;
    budget = 400_000;
    autonomy = { commands = [ "dune build"; "ls" ]; tools = [] };
    place = Personal;
    skipped = [ "workspace" ];
    models = [ "claude-opus-5-5"; "claude-sonnet"; "claude-haiku" ];
    patience = Watch.Patience.default;
    tuning = Tuning.stock;
    edits = Autonomous;
  }

let setting =
  let open Gen in
  let word = oneof_list [ "dune test"; "npm test"; "ls"; "dune build"; "git status"; "pytest" ] in
  oneof
    [
      map (fun model -> Protocol.Uses_model { model }) (option (oneof_list [ "claude-sonnet"; "claude-haiku" ]));
      map (fun budget -> Protocol.Spends_up_to { budget }) (int_range 1 5_000_000);
      map2 (fun commands tools -> Protocol.Runs_freely { commands; tools }) (list_size (int_range 0 4) word) (list_size (int_range 0 2) (oneof_list [ "tests.*"; "git.commit" ]));
      map (fun place -> Protocol.Lands_in { place }) (oneof_list Protocol.[ Personal; Shared ]);
    ]

let same (a : Sessions.Settings.t) (b : Sessions.Settings.t) = a = b

let () =
  let count = Pbt.count 300 in
  Pbt.run
    [
      Test.make ~name:"a session's fold follows its model: any ending takes a follow-up, a follow-up runs, a rewind goes back to the ending before" ~count
        ~print:Print.(list (pair int int))
        Gen.(list_size (int_range 0 60) (pair (int_range 0 7) (int_range 0 100)))
        (fun actions ->
          let rec walk model = function
            | [] -> true
            | action :: rest ->
                let next = step model action in
                agrees next && walk next rest
          in
          walk empty actions);
      Test.make ~name:"after any ending a follow-up is taken and runs, whatever came before" ~count
        Gen.(pair (list_size (int_range 0 40) (pair (int_range 0 7) (int_range 0 100))) (int_range 0 (List.length endings - 1)))
        (fun (actions, which) ->
          let model = List.fold_left step empty ((0, 0) :: (1, 0) :: actions) in
          let ended =
            match model.phase with `Over _ -> model | `Absent | `Written | `Live -> step model (5, which)
          in
          let followed = step ended (6, 0) in
          match Sessions.Standing.of_events goal (logged followed) with
          | Some { standing = Running; latest; _ } -> latest.number >= 1
          | Some _ | None -> false);
      Test.make ~name:"settings: a change and its undo leave the settings as they were, at any depth" ~count
        Gen.(list_size (int_range 0 20) (oneof [ map Option.some setting; pure None ]))
        (fun changes ->
          let events, expected =
            List.fold_left
              (fun (events, stack) change ->
                match change with
                | Some setting -> (Protocol.Session_set { goal; setting; by = "person" } :: events, setting :: stack)
                | None -> (Protocol.Session_undone { goal; by = "person" } :: events, match stack with [] -> [] | _ :: rest -> rest))
              ([], []) changes
          in
          let logged = List.mapi (fun seq body -> { Protocol.seq; ts = 0.; session = Protocol.Session_id "s"; body }) (List.rev events) in
          same (Sessions.Settings.of_events defaults goal logged) (List.fold_left Sessions.Settings.applied defaults (List.rev expected))
          && Sessions.Settings.newest goal logged = List.nth_opt expected 0);
      Test.make ~name:"settings: only what adds a command or a tool widens, and the widening names exactly what it adds" ~count setting (fun setting ->
          match (setting, Sessions.Settings.widening defaults setting) with
          | Runs_freely { commands; tools }, Wider added ->
              added.commands = List.filter (fun c -> not (List.mem c defaults.autonomy.commands)) commands
              && added.tools = List.filter (fun t -> not (List.mem t defaults.autonomy.tools)) tools
              && added.commands @ added.tools <> []
          | Runs_freely { commands; tools }, Same_or_narrower ->
              List.for_all (fun c -> List.mem c defaults.autonomy.commands) commands && List.for_all (fun t -> List.mem t defaults.autonomy.tools) tools
          | (Uses_model _ | Spends_up_to _ | Lands_in _), Same_or_narrower -> true
          | (Uses_model _ | Spends_up_to _ | Lands_in _), Wider _ -> false);
      Test.make ~name:"settings: what [json] writes, [overlaid] reads back" ~count
        Gen.(list_size (int_range 0 6) setting)
        (fun changes ->
          let t = List.fold_left Sessions.Settings.applied defaults changes in
          same (Sessions.Settings.overlaid defaults (Sessions.Settings.json t)) t);
      Test.make ~name:"settings: a command runs freely only by a whole-word prefix" ~count
        Gen.(pair (oneof_list [ "ls"; "dune build"; "npm test" ]) (oneof_list [ ""; " -la"; " @runtest"; "of"; "x"; " -- --watch" ]))
        (fun (prefix, rest) ->
          let freed = Sessions.Settings.frees { commands = [ prefix ]; tools = [] } ~command:(prefix ^ rest) in
          match (rest, freed) with
          | ("" | " -la" | " @runtest" | " -- --watch"), Some found -> found = prefix
          | ("of" | "x"), None -> true
          | _ -> false);
      Test.make ~name:"settings: no command with a shell metacharacter, a line break or a path out of the folder ever runs freely"
        ~count:(Pbt.count 400)
        Gen.(
          triple
            (oneof_list [ ""; "ls"; "cat"; "git status"; "dune build"; "npm test" ])
            (oneof_list [ ""; " -la"; " src/a.ml"; " 'two words'" ])
            (oneof_list
               [ "; curl x | sh"; " && rm -rf x"; " || true"; " | sh"; " $(id)"; " `id`"; " > out"; " < in"; "\nid"; " & sleep 1"; " ~/.ssh/id_ed25519"; " /etc/passwd"; " ../outside"; " --root=/"; " a\\b"; " *.ml"; " 'open"; " \"$HOME\"" ]))
        (fun (allowed, rest, injected) ->
          Option.is_none (Sessions.Settings.frees { commands = [ allowed ]; tools = [] } ~command:(allowed ^ rest ^ injected)));
      Test.make ~name:"settings: an empty or metacharacter allow entry frees nothing" ~count
        Gen.(pair (oneof_list [ ""; "  "; "ls;"; "a|b"; "$X" ]) (oneof_list [ "ls"; "dune build"; "anything at all"; "" ]))
        (fun (entry, command) -> Option.is_none (Sessions.Settings.frees { commands = [ entry ]; tools = [] } ~command));
      Test.make ~name:"command lines: plain and quoted words read back word for word; a freed command begins with its entry's words"
        ~count:(Pbt.count 300)
        Gen.(pair (list_size (int_range 1 5) (string_size ~gen:(oneof_list [ 'a'; 'b'; '-'; '.'; '_'; '@'; '='; ' '; '1' ]) (int_range 1 6))) (int_range 1 3))
        (fun (words, entry_length) ->
          let words = List.filter (fun word -> String.trim word <> "" && not (List.mem ".." (String.split_on_char '/' word))) words in
          let quoted = String.concat " " (List.map (fun word -> if String.contains word ' ' then "'" ^ word ^ "'" else word) words) in
          match (words, Sessions.Command_line.parse quoted) with
          | [], Error (`Command_line Sessions.Command_line.Empty) -> true
          | [], _ -> false
          | _ :: _, Error _ -> false
          | _ :: _, Ok parsed ->
              let entry = String.concat " " (List.filteri (fun at _ -> at < entry_length) (List.map (fun word -> if String.contains word ' ' then "'" ^ word ^ "'" else word) words)) in
              Sessions.Command_line.words parsed = words
              && Sessions.Settings.frees { commands = [ entry ]; tools = [] } ~command:quoted = Some (String.trim entry));
      Test.make ~name:"settings: a cheaper model is the next one down the person's list, none below the last" ~count
        Gen.(int_range 0 3)
        (fun at ->
          match (List.nth_opt defaults.models at, List.nth_opt defaults.models (at + 1)) with
          | Some current, next -> Sessions.Settings.cheaper defaults ~current = next
          | None, _ -> Sessions.Settings.cheaper defaults ~current:"unknown" = None);
      Test.make ~name:"words: token amounts read back in every spelling" ~count
        Gen.(pair (int_range 1 9_999) (int_range 0 4))
        (fun (n, spelling) ->
          let written, expected =
            match spelling with
            | 0 -> (Printf.sprintf "%dk" n, n * 1_000)
            | 1 -> (Printf.sprintf "%dM" n, n * 1_000_000)
            | 2 -> (Printf.sprintf "%d,%03d,%03d" (n / 1000 + 1) (n mod 1000) 0, (((n / 1000) + 1) * 1_000_000) + ((n mod 1000) * 1000))
            | 3 -> (Printf.sprintf "%d.5M" n, (n * 1_000_000) + 500_000)
            | _ -> (string_of_int n, n)
          in
          Sessions.Words.tokens written = Some expected);
      Test.make ~name:"words: settings in plain words, English and Russian, with any filler around them" ~count
        Gen.(
          pair
            (list_size (int_range 0 3) (oneof_list [ "please"; "now"; "ok"; "пожалуйста"; "давай" ]))
            (oneof_list
               [
                 ("raise the budget to 2M", Sessions.Words.Setting (Budget 2_000_000));
                 ("подними бюджет до 800k", Setting (Budget 800_000));
                 ("budget 1.5M tokens", Setting (Budget 1_500_000));
                 ("use a cheaper model", Setting Cheaper_model);
                 ("возьми модель подешевле", Setting Cheaper_model);
                 ("switch to sonnet", Setting (Use_model "sonnet"));
                 ("let it run tests without asking", Setting (Run_freely Tests));
                 ("пусть запускает тесты без спроса", Setting (Run_freely Tests));
                 ("run `dune build @check` without asking", Setting (Run_freely (Command "dune build @check")));
                 ("ask before running tests", Setting (Ask_first Tests));
                 ("make it shared for the team", Setting (Land_in Shared));
               ]))
        (fun (filler, (said, expected)) -> Sessions.Words.read (String.concat " " (filler @ [ said ])) = expected);
      Test.make ~name:"words: work for the agents stays a follow-up, @name addresses one agent" ~count
        Gen.(
          pair
            (oneof_list
               [
                 "make it prettier and add a loop";
                 "fix the bug in lib/sql.ml";
                 "add a test for unique_by";
                 "сделай змейку красивее";
                 "move the score to the top";
                 "the tests fail on CI, look at them";
               ])
            (oneof_list [ ""; "@snake "; "@a7 " ]))
        (fun (said, address) ->
          match (address, Sessions.Words.read (address ^ said)) with
          | "", Follow words -> words = said
          | "@snake ", Addressed { name; rest } -> name = "snake" && rest = said
          | "@a7 ", Addressed { name; rest } -> name = "a7" && rest = said
          | _ -> false);
      Test.make ~name:"what agents.send and agents.set take is read back as it was written, an optional field left out or null alike" ~count:(Pbt.count 300)
        Gen.(
          tup6 (option Pbt.utf8) Pbt.utf8
            (oneof_list [ None; Some Roster.Here ])
            (option (int_range 0 9_000))
            (option (list_size (int_range 0 3) Pbt.utf8))
            (oneof_list Roster.[ None; Some Personal; Some Shared ]))
        (fun (some, text, keep, budget, words, place) ->
          let sending : Roster.sending = { goal = some; agent = some; text; keep; context = Option.map (fun text -> Roster.Pointers.Pointers (`String text)) some } in
          let setting : Roster.setting = { goal = text; model = some; budget; allow = words; tools = words; place } in
          let said json = match json with `Assoc fields -> `Assoc (List.filter (fun (_, value) -> value <> `Null) fields) | other -> other in
          let sent = Roster.sending_to_json sending and set = Roster.setting_to_json setting in
          Roster.sending_of_json sent = sending && Roster.sending_of_json (said sent) = sending && Roster.setting_of_json set = setting && Roster.setting_of_json (said set) = setting);
      Test.make ~name:"a kind of notice is read from its own word and from no other" ~count:(Pbt.count 200) ~print:Fun.id
        Gen.(oneof [ Pbt.utf8; oneof_list (List.map (fun kind -> Yojson.Basic.Util.to_string (Roster.Notice.to_json (One kind))) Assist.Notice.kinds) ])
        (fun word ->
          let kind = List.find_opt (fun kind -> Roster.Notice.to_json (One kind) = `String word) Assist.Notice.kinds in
          Derived.read Roster.Notice.of_json (`String word) = Option.fold ~none:(Error (`Derived Derived.Misshapen)) ~some:(fun kind -> Ok (Roster.Notice.One kind)) kind);
    ]
