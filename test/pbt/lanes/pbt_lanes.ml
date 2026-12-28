open QCheck2

let agents = [ "claude"; "codex"; "qwen" ]

type step =
  | Write of string
  | Claim of { task : int; agent : string; holds : string list; seen : [ `Current | `Behind | `Ahead | `None ] }
  | Give of { task : int; agent : string; seen : [ `Current | `Behind | `Ahead | `None ] }

let step =
  Gen.(
    let seen = oneof_list [ `Current; `Behind; `Ahead; `None ] and task = int_range 1 4 and agent = oneof_list agents in
    oneof_weighted
      [
        (2, map (fun title -> Write title) (oneof_list [ "CTE schema"; "Tests"; "Docs"; " " ]));
        (3, map4 (fun task agent holds seen -> Claim { task; agent; holds; seen }) task agent (list_size (int_range 0 2) (oneof_list [ "infer_schema"; "parse_cte"; "test/cte.sql" ])) seen);
        (3, map3 (fun task agent seen -> Give { task; agent; seen }) task agent seen);
      ])

let print_step = function
  | Write title -> Printf.sprintf "write %S" title
  | Claim { task; agent; holds; _ } -> Printf.sprintf "%s claims %d holding %s" agent task (String.concat "," holds)
  | Give { task; agent; _ } -> Printf.sprintf "give %d to %s" task agent

let current plan number =
  List.find_map
    (fun (task : Lanes.Tasks.task) -> match task.claim with Held held when task.number = number -> Some held.lease | Held _ | Open -> None)
    (Lanes.Tasks.tasks plan)

let seen plan number = function
  | `None -> None
  | `Current -> current plan number
  | `Ahead -> Option.map Lanes.Lease.next (current plan number)
  | `Behind -> Option.bind (current plan number) (fun (lease : Lanes.Lease.t) -> Lanes.Lease.of_int ((lease :> int) - 1))

let applied plan = function
  | Write title -> Result.map fst (Lanes.Tasks.written ~title plan)
  | Claim { task; agent; holds; seen = which } -> Result.map fst (Lanes.Tasks.claimed task ~agent ~holds ~seen:(seen plan task which) plan)
  | Give { task; agent; seen = which } -> Result.map fst (Lanes.Tasks.given task ~agent ~seen:(seen plan task which) plan)

let replayed steps = List.fold_left (fun plan step -> Result.value ~default:plan (applied plan step)) Lanes.Tasks.empty steps
let leases plan = List.filter_map (fun (task : Lanes.Tasks.task) -> match task.claim with Held held -> Some (held.lease :> int) | Open -> None) (Lanes.Tasks.tasks plan)
let last plan = Option.fold ~none:0 ~some:(fun (lease : Lanes.Lease.t) -> (lease :> int)) (Lanes.Tasks.last plan)
let steps = Gen.(list_size (int_range 0 30) step)
let print_steps steps = String.concat "; " (List.map print_step steps)

let sh cwd command =
  match Sys.command (Printf.sprintf "cd %s && %s >/dev/null 2>&1" (Filename.quote cwd) command) with
  | 0 -> ()
  | code -> Test.fail_reportf "%s exited %d" command code

let out cwd command =
  let channel = Unix.open_process_in (Printf.sprintf "cd %s && %s" (Filename.quote cwd) command) in
  let text = In_channel.input_all channel in
  ignore (Unix.close_process_in channel);
  String.trim text

let ok outcome = match Lwt_main.run outcome with Ok value -> value | Error (`Lanes error) -> Test.fail_reportf "%s" (Lanes.Repo.report error)
let write folder path text = Out_channel.with_open_bin (Filename.concat folder path) (fun channel -> output_string channel text)
let read folder path = In_channel.with_open_bin (Filename.concat folder path) In_channel.input_all
let definitions = [ "alpha"; "beta"; "gamma"; "delta" ]
let source bodies = String.concat "" (List.map (fun (name, body) -> Printf.sprintf "let %s () =\n  %s\n" name body) bodies)

let project () =
  let repo = Filename.temp_dir "teaide-pbt-lanes" "" in
  write repo "lib.ml" (source (List.map (fun name -> (name, "\"" ^ name ^ "\"")) definitions));
  sh repo "git init -q -b main && git -c user.name=T -c user.email=t@example.com add -A && git -c user.name=T -c user.email=t@example.com commit -qm base";
  repo

let signed agent summary = { Lanes.Repo.author = "Person"; email = "person@people.teaide.invalid"; agent; summary; trailers = []; signing = Unsigned }

let edited folder changes =
  let bodies = List.map (fun name -> (name, Option.value ~default:("\"" ^ name ^ "\"") (List.assoc_opt name changes))) definitions in
  write folder "lib.ml" (source bodies)

(** What becomes of one definition in a three-way merge. *)
type fate =
  | Kept  (** Neither side touches it. *)
  | Ours_changed
  | Theirs_changed
  | Ours_dropped
  | Theirs_dropped
  | Both_alike  (** Both sides change it the same way. *)
  | Both_apart  (** Both sides change it, differently. *)
  | Ours_added
  | Theirs_added

(** What happens in a room, as the tests drive it. *)
type happening =
  | Joined of string
  | Left of string
  | Began of string
  | Stepped of string
  | Ended of string
  | Merged of { agent : string; rebased : string list }
  | Conflicted of string
  | Caught_up of { agent : string; current : [ `Current | `Old ] }
  | Wrote of string

let rendered language definitions =
  String.concat ""
    (List.map
       (fun (name, body, commented) ->
         let comment = match (commented, language) with `Commented, Lanes.Definitions.Ocaml -> "(* About " ^ name ^ ". *)\n" | `Commented, Elm -> "-- About " ^ name ^ ".\n" | `Bare, _ -> "" in
         match language with
         | Ocaml -> Printf.sprintf "%slet %s () =\n  %s\n" comment name body
         | Elm -> Printf.sprintf "%s%s : String\n%s =\n    %s\n" comment name name body)
       definitions)

let fates =
  Gen.(
    pair (oneof_list [ Lanes.Definitions.Ocaml; Elm ])
      (flatten_list
         (List.map
            (fun name ->
              map2
                (fun fate commented -> (name, fate, commented))
                (oneof_weighted
                   [ (4, pure Kept); (2, pure Ours_changed); (2, pure Theirs_changed); (1, pure Ours_dropped); (1, pure Theirs_dropped); (1, pure Both_alike); (1, pure Both_apart); (1, pure Ours_added); (1, pure Theirs_added) ])
                (oneof_list [ `Commented; `Bare ]))
            [ "alpha"; "beta"; "gamma"; "delta"; "epsilon"; "zeta" ])))

let print_fates (language, named) =
  (match language with Lanes.Definitions.Ocaml -> "ocaml: " | Elm -> "elm: ")
  ^ String.concat ", "
      (List.map
         (fun (name, fate, _) ->
           name ^ " "
           ^
           match fate with
           | Kept -> "kept" | Ours_changed -> "ours" | Theirs_changed -> "theirs" | Ours_dropped -> "ours drops" | Theirs_dropped -> "theirs drops"
           | Both_alike -> "both alike" | Both_apart -> "both apart" | Ours_added -> "ours adds" | Theirs_added -> "theirs adds")
         named)

let sides (language, named) =
  let side pick = rendered language (List.filter_map (fun (name, fate, commented) -> Option.map (fun body -> (name, body, commented)) (pick fate)) named) in
  let base = side (function Ours_added | Theirs_added -> None | _ -> Some "\"base\"") in
  let ours =
    side (function
      | Kept | Theirs_changed | Theirs_dropped -> Some "\"base\""
      | Ours_changed | Both_alike | Both_apart | Ours_added -> Some "\"ours\""
      | Ours_dropped | Theirs_added -> None)
  in
  let theirs =
    side (function
      | Kept | Ours_changed | Ours_dropped -> Some "\"base\""
      | Theirs_changed | Theirs_added | Both_apart -> Some "\"theirs\""
      | Both_alike -> Some "\"ours\""
      | Theirs_dropped | Ours_added -> None)
  in
  (base, ours, theirs)


let room_events conversation happenings =
  let agent key : Protocol.room_agent =
    { key; name = String.capitalize_ascii key; brand = key; owner = { person = "p1"; name = "Gleb" }; lane = "teaide/lane/" ^ key; model = key; roles = [ Room_builder ]; allowed = None; host = None }
  in
  let opened = Protocol.Room_opened { conversation; branch = "fix"; head = "h0"; owner = { person = "p1"; name = "Gleb" } } in
  let bodies =
    List.mapi
      (fun at happening ->
        match happening with
        | Joined key -> Protocol.Room_joined { conversation; agent = agent key }
        | Left key -> Room_agent_left { conversation; agent = key; by = { person = "p1"; name = "Gleb" } }
        | Began key -> Room_turn_began { conversation; agent = key; answering = Party_person { by = { person = "p1"; name = "Gleb" } }; hops = 0 }
        | Stepped key -> Room_stepped { conversation; agent = key; step = Printf.sprintf "step %d" at }
        | Ended key -> Room_turn_ended { conversation; agent = key; failure = None }
        | Merged { agent; rebased } ->
            Room_checkpoint
              { conversation; agent; number = at; commit = Printf.sprintf "c%d" at; files = 1; turn = 1; outcome = Checkpoint_merged { head = Printf.sprintf "h%d" (at + 1); definitions = []; rebased }; git = [] }
        | Conflicted key -> Room_checkpoint { conversation; agent = key; number = at; commit = ""; files = 1; turn = 1; outcome = Checkpoint_conflicted { files = [ "lib.ml" ] }; git = [] }
        | Caught_up { agent; current } ->
            let head =
              List.fold_left (fun head (index, happening) -> match happening with Merged _ when index < at -> Printf.sprintf "h%d" (index + 1) | _ -> head) "h0" (List.mapi (fun index happening -> (index, happening)) happenings)
            in
            Room_caught_up { conversation; agent; head = (match current with `Current -> head | `Old -> "h-old") }
        | Wrote title -> Room_task_written { conversation; title; by = Party_agent { agent = "claude" } })
      happenings
  in
  opened :: bodies

let happening =
  Gen.(
    let key = oneof_list agents in
    oneof_weighted
      [
        (3, map (fun key -> Joined key) key);
        (1, map (fun key -> Left key) key);
        (3, map (fun key -> Began key) key);
        (2, map (fun key -> Stepped key) key);
        (3, map (fun key -> Ended key) key);
        (2, map2 (fun agent rebased -> Merged { agent; rebased }) key (list_size (int_range 0 2) key));
        (1, map (fun key -> Conflicted key) key);
        (2, map2 (fun agent current -> Caught_up { agent; current }) key (oneof_list [ `Current; `Old ]));
        (1, map (fun title -> Wrote title) (oneof_list [ "Tests"; " " ]));
      ])

let print_happenings happenings =
  String.concat "; "
    (List.map
       (function
         | Joined key -> key ^ " joins" | Left key -> key ^ " leaves" | Began key -> key ^ " begins" | Stepped key -> key ^ " steps" | Ended key -> key ^ " ends"
         | Merged { agent; rebased } -> Printf.sprintf "%s merges, moving up %s" agent (String.concat "," rebased)
         | Conflicted key -> key ^ " conflicts"
         | Caught_up { agent; current = `Current } -> agent ^ " catches up"
         | Caught_up { agent; current = `Old } -> agent ^ " catches up to an old head"
         | Wrote title -> Printf.sprintf "write %S" title)
       happenings)

let stamped bodies = List.mapi (fun seq body : Protocol.event -> { seq; ts = float_of_int seq; session = Session_id "s"; body }) bodies

let () =
  let count = Pbt.count 200 in
  let repos = Pbt.count 6 in
  Pbt.run
    [
      Test.make ~name:"leases only grow: every claim change takes a lease above all before it" ~count ~print:print_steps steps (fun steps ->
          snd
            (List.fold_left
               (fun (plan, holds) step ->
                 match applied plan step with
                 | Error _ -> (plan, holds)
                 | Ok next ->
                     let grew = last next > last plan || leases next = leases plan in
                     let bounded = List.for_all (fun lease -> lease <= last next) (leases next) in
                     (next, holds && grew && bounded && last next >= last plan))
               (Lanes.Tasks.empty, true) steps));
      Test.make ~name:"a room's call is read from what an agent writes, optional fields left out or null alike" ~count:(Pbt.count 300)
        Gen.(tup5 (int_range 0 9) Pbt.utf8 (option (int_range 0 9)) (option (list_size (int_range 0 3) Pbt.utf8)) (oneof_list [ `Null; `Absent ]))
        (fun (task, agent, lease, holds, none) ->
          let field key json = Option.fold ~none:(match none with `Null -> [ (key, `Null) ] | `Absent -> []) ~some:(fun value -> [ (key, json value) ]) in
          let read tool fields = Integration.Offer.read Lanes.Room_call.offers ~tool (`Assoc fields) in
          let number n = `Int n and words texts = `List (List.map (fun text -> `String text) texts) in
          read "claim" ((("task", `Int task) :: field "holds" words holds) @ field "lease" number lease) = Ok (Claim { thread = None; task; holds; lease })
          && read "give" ([ ("task", `Int task); ("agent", `String agent) ] @ field "lease" number lease) = Ok (Give { thread = None; task; agent; lease })
          && read "say" [ ("thread", `String agent); ("to", `String agent); ("text", `String agent) ] = Ok (Say { thread = Some agent; receiver = agent; text = agent })
          && List.for_all
               (fun role ->
                 let word = `String (Protocol.room_role_name role) in
                 read "roles" [ ("agent", `String agent); ("roles", `List [ word ]) ] = Ok (Roles { thread = None; agent; roles = [ Lanes.Room_call.role role ] })
                 && Lanes.Room_call.as_room (Lanes.Room_call.role role) = role)
               [ Protocol.Room_builder; Room_answerer; Room_reviewer; Room_tester ]);
      Test.make ~name:"a stale lease is always refused, whoever acts on it" ~count
        ~print:(fun (steps, agent) -> print_steps steps ^ " then " ^ agent)
        Gen.(pair steps (oneof_list agents))
        (fun (steps, agent) ->
          let plan = replayed steps in
          List.for_all
            (fun (task : Lanes.Tasks.task) ->
              match task.claim with
              | Open -> true
              | Held held -> (
                  match Lanes.Lease.of_int ((held.lease :> int) - 1) with
                  | None -> true
                  | Some stale ->
                      let refused = function Error (Lanes.Tasks.Stale { seen; current; _ }) -> seen = stale && current = held.lease | Ok _ | Error _ -> false in
                      refused (Result.map ignore (Lanes.Tasks.given task.number ~agent ~seen:(Some stale) plan))
                      && refused (Result.map ignore (Lanes.Tasks.claimed task.number ~agent ~holds:[] ~seen:(Some stale) plan))
                      && refused (Result.map ignore (Lanes.Tasks.acting task.number ~agent ~lease:stale plan))))
            (Lanes.Tasks.tasks plan));
      Test.make ~name:"reassign moves exactly one claim, with what it holds, to the next lease" ~count
        ~print:(fun (steps, agent) -> print_steps steps ^ " then to " ^ agent)
        Gen.(pair steps (oneof_list agents))
        (fun (steps, agent) ->
          let plan = replayed steps in
          List.for_all
            (fun (task : Lanes.Tasks.task) ->
              match (task.claim, Lanes.Tasks.given task.number ~agent ~seen:(current plan task.number) plan) with
              | Held held, Ok (next, moved) when held.agent <> agent ->
                  let differ =
                    List.filter (fun ((a : Lanes.Tasks.task), (b : Lanes.Tasks.task)) -> a.claim <> b.claim) (List.combine (Lanes.Tasks.tasks plan) (Lanes.Tasks.tasks next))
                  in
                  (match differ with
                  | [ (_, { claim = Held after; _ }) ] -> after.agent = agent && after.holds = held.holds && (after.lease :> int) = last plan + 1
                  | _ -> false)
                  && moved.from = Some held.agent && moved.before = Some held.lease
              | Held held, Error (Lanes.Tasks.Held_by _) -> held.agent = agent
              | Open, Ok (next, _) -> List.length (List.filter (fun (t : Lanes.Tasks.task) -> t.claim <> Open) (Lanes.Tasks.tasks next)) = List.length (leases plan) + 1
              | (Held _ | Open), (Ok _ | Error _) -> false)
            (Lanes.Tasks.tasks plan));
      Test.make ~name:"merging by definition: what one side changed, added or dropped takes that side, what both changed alike is kept once, the rest stays"
        ~count:(Pbt.count 500) ~print:print_fates fates
        (fun ((language, named) as given) ->
          let base, ours, theirs = sides given in
          let expected =
            rendered language
              (List.filter_map
                 (fun (name, fate, commented) ->
                   Option.map
                     (fun body -> (name, body, commented))
                     (match fate with
                     | Kept -> Some "\"base\""
                     | Ours_changed | Both_alike | Ours_added -> Some "\"ours\""
                     | Theirs_changed | Theirs_added -> Some "\"theirs\""
                     | Ours_dropped | Theirs_dropped -> None
                     | Both_apart -> Some "\"apart\""))
                 named)
          in
          let brought fates = List.sort String.compare (List.filter_map (fun (name, fate, _) -> if List.mem fate fates then Some name else None) named) in
          match (Lanes.Definitions.merged language ~base ~ours ~theirs, brought [ Both_apart ]) with
          | Merged { text; ours = mine; theirs = yours }, [] ->
              (Lanes.Definitions.changed ~before:(Lanes.Definitions.of_text language expected) ~after:(Lanes.Definitions.of_text language text) = [] || Test.fail_reportf "merged:\n%s" text)
              && mine = brought [ Ours_changed; Ours_dropped; Ours_added; Both_alike ]
              && yours = brought [ Theirs_changed; Theirs_dropped; Theirs_added; Both_alike ]
          | Conflicted names, (_ :: _ as apart) -> names = apart
          | Merged _, _ :: _ | Conflicted _, [] -> false);
      Test.make ~name:"merging by definition comes out the same whichever lane is ours" ~count:(Pbt.count 300) ~print:print_fates fates (fun ((language, _) as given) ->
          let base, ours, theirs = sides given in
          match (Lanes.Definitions.merged language ~base ~ours ~theirs, Lanes.Definitions.merged language ~base ~ours:theirs ~theirs:ours) with
          | Merged one, Merged other ->
              Lanes.Definitions.changed ~before:(Lanes.Definitions.of_text language one.text) ~after:(Lanes.Definitions.of_text language other.text) = []
              && one.ours = other.theirs && one.theirs = other.ours
          | Conflicted one, Conflicted other -> one = other
          | Merged _, Conflicted _ | Conflicted _, Merged _ -> false);
      Test.make ~name:"the definitions a change touches are exactly those whose text it changed, added or dropped" ~count:(Pbt.count 300) ~print:print_fates fates
        (fun ((language, named) as given) ->
          let base, ours, _ = sides given in
          Lanes.Definitions.changed ~before:(Lanes.Definitions.of_text language base) ~after:(Lanes.Definitions.of_text language ours)
          = List.sort String.compare (List.filter_map (fun (name, fate, _) -> match fate with Ours_changed | Ours_dropped | Ours_added | Both_alike | Both_apart -> Some name | _ -> None) named));
      Test.make ~name:"a file cut at its definitions reads back to the very same text" ~count:(Pbt.count 500) ~print:Print.(pair (fun _ -> "") string)
        Gen.(
          pair (oneof_list [ Lanes.Definitions.Ocaml; Elm ])
            (map (String.concat "")
               (list_size (int_range 0 12)
                  (oneof_list [ "let f () =\n"; "  1\n"; "(* note *)\n"; "-- note\n"; "type t = int\n"; "\n"; "f : Int\n"; "f =\n"; "    2\n"; "open Foo\n"; "end\n"; "x"; "\r\n"; "é" ]))))
        (fun (language, text) -> String.equal (Lanes.Definitions.to_text (Lanes.Definitions.of_text language text)) text);
      Test.make ~name:"plan: a name held by a task is held by that task's agent at its lease, a name no task holds has no holder" ~count ~print:print_steps steps
        (fun steps ->
          let plan = replayed steps in
          List.for_all
            (fun name ->
              Lanes.Tasks.holder plan name
              = List.find_map
                  (fun (task : Lanes.Tasks.task) -> match task.claim with Held held when List.mem name held.holds -> Some (held.agent, held.lease) | Held _ | Open -> None)
                  (Lanes.Tasks.tasks plan))
            [ "infer_schema"; "parse_cte"; "test/cte.sql"; "unheld" ]
          && Lanes.Tasks.holder plan "unheld" = None);
      Test.make ~name:"plan: only the agent that holds a task, by its current lease, may act on it" ~count
        ~print:(fun (steps, agent) -> print_steps steps ^ " then " ^ agent)
        Gen.(pair steps (oneof_list agents))
        (fun (steps, agent) ->
          let plan = replayed steps in
          List.for_all
            (fun (task : Lanes.Tasks.task) ->
              match task.claim with
              | Open -> Result.is_error (Lanes.Tasks.acting task.number ~agent ~lease:Lanes.Lease.first plan)
              | Held held -> (
                  match Lanes.Tasks.acting task.number ~agent ~lease:held.lease plan with
                  | Ok evidence -> String.equal held.agent agent && Lanes.Tasks.held_lease evidence = held.lease
                  | Error (Held_by { agent = holder; _ }) -> (not (String.equal held.agent agent)) && String.equal holder held.agent
                  | Error _ -> false))
            (Lanes.Tasks.tasks plan)
          && Result.is_error (Lanes.Tasks.acting 99 ~agent ~lease:Lanes.Lease.first plan));
      Test.make ~name:"plan: a new task is numbered one above the highest, a blank title is refused, and retitling moves no claim" ~count
        ~print:(fun (steps, title) -> print_steps steps ^ " then " ^ title)
        Gen.(pair steps (oneof_list [ "Docs"; "  "; ""; " Review "; "\n" ]))
        (fun (steps, title) ->
          let plan = replayed steps in
          let highest = List.fold_left (fun top (task : Lanes.Tasks.task) -> max top task.number) 0 (Lanes.Tasks.tasks plan) in
          (match (Lanes.Tasks.written ~title plan, String.trim title) with
          | Error Untitled, "" -> true
          | Ok (next, number), trimmed ->
              number = highest + 1
              && List.exists (fun (task : Lanes.Tasks.task) -> task.number = number && String.equal task.title trimmed && task.claim = Open) (Lanes.Tasks.tasks next)
              && Lanes.Tasks.last next = Lanes.Tasks.last plan
          | Error _, _ -> false)
          && List.for_all
               (fun (task : Lanes.Tasks.task) ->
                 match Lanes.Tasks.retitled task.number ~title:"Renamed" plan with
                 | Ok next ->
                     List.map (fun (task : Lanes.Tasks.task) -> (task.number, task.claim)) (Lanes.Tasks.tasks next) = List.map (fun (task : Lanes.Tasks.task) -> (task.number, task.claim)) (Lanes.Tasks.tasks plan)
                     && Lanes.Tasks.last next = Lanes.Tasks.last plan
                 | Error _ -> false)
               (Lanes.Tasks.tasks plan));
      Test.make ~name:"rooms: a room folds the same whatever another room's events are interleaved with its own" ~count:(Pbt.count 300)
        ~print:(fun (mine, others, _) -> print_happenings mine ^ " | " ^ print_happenings others)
        Gen.(triple (list_size (int_range 0 25) happening) (list_size (int_range 0 25) happening) (list_size (int_range 0 50) bool))
        (fun (mine, others, coin) ->
          let room = Protocol.Conversation_id "room" and other = Protocol.Conversation_id "other" in
          let rec mixed coin mine others =
            match (coin, mine, others) with
            | _, [], rest | _, rest, [] -> rest
            | `Mine :: coin, first :: mine, others -> first :: mixed coin mine others
            | (`Others :: coin | ([] as coin)), mine, first :: others -> first :: mixed coin mine others
          in
          let alone = Lanes.Room.find (Lanes.Room.of_events (stamped (room_events room mine))) room in
          let together = Lanes.Room.of_events (stamped (mixed (List.map (function true -> `Mine | false -> `Others) coin) (room_events room mine) (room_events other others))) in
          Option.map Lanes.Room.shown alone = Option.map Lanes.Room.shown (Lanes.Room.find together room)
          && Option.map (fun (found : Lanes.Room.t) -> List.map snd found.lines) alone = Option.map (fun (found : Lanes.Room.t) -> List.map snd found.lines) (Lanes.Room.find together room));
      Test.make ~name:"rooms: an agent is listed once however often it joins, works from its turn's start to its end, and is behind after another's merge until it catches up to that head"
        ~count:(Pbt.count 500) ~print:print_happenings
        Gen.(list_size (int_range 0 40) happening)
        (fun happenings ->
          let room = Protocol.Conversation_id "room" in
          let joined, working, behind, head, turns =
            List.fold_left
              (fun (joined, working, behind, head, turns) (at, happening) ->
                let without key = List.filter (fun known -> not (String.equal known key)) in
                match happening with
                | Joined key -> (without key joined @ [ key ], working, behind, head, turns)
                | Left key -> (without key joined, working, behind, head, turns)
                | Began key -> (joined, without key working @ [ key ], behind, head, turns + 1)
                | Ended key -> (joined, without key working, behind, head, turns)
                | Merged { agent; rebased } -> (joined, working, List.filter (fun key -> not (List.mem key (agent :: rebased))) joined, Printf.sprintf "h%d" (at + 1), turns)
                | Caught_up { agent; current = `Current } -> (joined, working, without agent behind, head, turns)
                | Stepped _ | Conflicted _ | Caught_up { current = `Old; _ } | Wrote _ -> (joined, working, behind, head, turns))
              ([], [], [], "h0", 0)
              (List.mapi (fun at happening -> (at, happening)) happenings)
          in
          match Lanes.Room.find (Lanes.Room.of_events (stamped (room_events room happenings))) room with
          | Some found ->
              List.map (fun (agent : Protocol.room_agent) -> agent.key) found.agents = joined
              && List.map (fun (work : Protocol.room_work) -> work.agent) found.working = working
              && found.behind = behind && String.equal found.head head && found.turns = turns
          | None -> false);
      Test.make ~name:"definitions: OCaml and Elm sources merge by definition, nothing else does" ~count:1 Gen.unit (fun () ->
          List.map Lanes.Definitions.language [ "lib/a.ml"; "lib/a.mli"; "src/Main.elm"; "README.md"; "a.ml.orig"; "Makefile" ]
          = [ Some Lanes.Definitions.Ocaml; Some Ocaml; Some Elm; None; None; None ]);
      Test.make ~name:"definitions: an Elm signature and its equation are one definition, and a comment goes with what follows it" ~count:1 Gen.unit (fun () ->
          let before = Lanes.Definitions.of_text Elm "-- The view.\nview : Model -> Html Msg\nview model =\n    text \"a\"\n\nupdate : Msg -> Model -> Model\nupdate msg model =\n    model\n" in
          let retyped = Lanes.Definitions.of_text Elm "-- The view.\nview : Model -> Html msg\nview model =\n    text \"a\"\n\nupdate : Msg -> Model -> Model\nupdate msg model =\n    model\n" in
          let recommented = Lanes.Definitions.of_text Elm "-- The page.\nview : Model -> Html Msg\nview model =\n    text \"a\"\n\nupdate : Msg -> Model -> Model\nupdate msg model =\n    model\n" in
          let base = Lanes.Definitions.to_text before in
          let retyping = Lanes.Definitions.to_text retyped in
          let rewritten = "-- The view.\nview : Model -> Html Msg\nview model =\n    text \"b\"\n\nupdate : Msg -> Model -> Model\nupdate msg model =\n    model\n" in
          Lanes.Definitions.changed ~before ~after:retyped = [ "view" ]
          && Lanes.Definitions.changed ~before ~after:recommented = [ "view" ]
          && Lanes.Definitions.merged Elm ~base ~ours:retyping ~theirs:rewritten = Conflicted [ "view" ]);
      Test.make ~name:"definitions: two same-named OCaml definitions are told apart by their order" ~count:1 Gen.unit (fun () ->
          let before = Lanes.Definitions.of_text Ocaml "let x = 1\nlet x = x + 1\n" and after = Lanes.Definitions.of_text Ocaml "let x = 1\nlet x = x + 2\n" in
          Lanes.Definitions.changed ~before ~after = [ "x" ]
          &&
          match Lanes.Definitions.merged Ocaml ~base:"let x = 1\nlet x = x + 1\n" ~ours:"let x = 2\nlet x = x + 1\n" ~theirs:"let x = 1\nlet x = x + 2\n" with
          | Merged { text; _ } -> String.equal text "let x = 2\nlet x = x + 2\n"
          | Conflicted _ -> false);
      Test.make ~name:"rooms: two agents share a key only when they are one person's agent of one name, kept when it leaves and comes back, and a person who calls a name gets their own" ~count:(Pbt.count 500)
        ~print:Print.(list (fun (person, owner, name, stays) -> Printf.sprintf "%d (%s) brings %s%s" person owner name (match stays with `Stays -> "" | `Leaves -> ", which leaves")))
        Gen.(
          let owners = [| "Gleb"; "Глеб"; "Иван"; "Anna"; "anna"; ""; "Gleb Codex" |] in
          list_size (int_range 1 12)
            (map4
               (fun person renamed name stays -> (person, owners.(match renamed with `Same -> person mod Array.length owners | `Renamed -> 0), name, stays))
               (int_range 0 8) (oneof_weighted [ (5, pure `Same); (1, pure `Renamed) ])
               (oneof_list [ "Codex"; "codex"; "Claude"; "Клод"; "Codex 2"; "2" ])
               (oneof_weighted [ (3, pure `Stays); (1, pure `Leaves) ])))
        (fun brings ->
          let room = Protocol.Conversation_id "room" in
          let owner person name : Protocol.steerer = { person = string_of_int person; name } in
          let found bodies = Option.get (Lanes.Room.find (Lanes.Room.of_events (stamped bodies)) room) in
          let bodies, keys =
            List.fold_left
              (fun (bodies, keys) (person, called, name, stays) ->
                let by = owner person called in
                let key = Lanes.Room.key (found bodies) ~owner:by ~name in
                let agent : Protocol.room_agent = { key; name; brand = "b"; owner = by; lane = key; model = "m"; roles = [ Room_builder ]; allowed = None; host = None } in
                let left = match stays with `Stays -> [] | `Leaves -> [ Protocol.Room_agent_left { conversation = room; agent = key; by } ] in
                (bodies @ (Protocol.Room_joined { conversation = room; agent } :: left), ((person, String.lowercase_ascii name), key) :: keys))
              ([ Protocol.Room_opened { conversation = room; branch = "fix"; head = "h"; owner = owner 0 "Gleb" } ], [])
              brings
          in
          List.for_all (fun (who, key) -> List.for_all (fun (other, taken) -> who = other = String.equal key taken) keys && String.length key > 0) keys
          && List.for_all
               (fun (person, called, name, _) ->
                 let here = found bodies in
                 let own = List.find_opt (fun (agent : Protocol.room_agent) -> agent.owner.person = string_of_int person && String.lowercase_ascii agent.name = String.lowercase_ascii name) here.agents in
                 Option.is_none own || Lanes.Room.called here ~by:(owner person called) name = own
                 || Test.fail_reportf "%s's %s is not the one %s calls" called name called)
               brings);
      Test.make ~name:"rooms: a room opens on a branch of its own and moves no branch the repository had" ~count:repos ~print:Print.(pair (list string) (list string))
        Gen.(
          let names = [ "main"; "fix-parser"; "fix"; "fix/parser"; "Fix-Parser"; "fix-parser-2"; "room" ] in
          pair (map (List.sort_uniq String.compare) (list_size (int_range 0 4) (oneof_list names))) (list_size (int_range 1 4) (oneof_list [ "main"; "fix-parser"; "fix"; "room" ])))
        (fun (had, wanted) ->
          let repo = project () in
          Fun.protect ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote repo))) @@ fun () ->
          List.iter (fun branch -> ignore (Sys.command (Printf.sprintf "cd %s && git branch %s >/dev/null 2>&1" (Filename.quote repo) (Filename.quote branch)))) had;
          sh repo "git -c user.name=t -c user.email=t@t commit -q --allow-empty -m later";
          let refs () = String.split_on_char '\n' (out repo "git for-each-ref --format='%(refname:lstrip=2) %(objectname)' refs/heads") in
          let before = refs () in
          let rooms = List.map (fun wanted -> ok (Lanes.Repo.opened ~project:repo ~wanted)) wanted in
          let named = List.map (fun room -> String.lowercase_ascii (Lanes.Repo.branch room)) rooms in
          let known = List.map (fun line -> String.lowercase_ascii (List.hd (String.split_on_char ' ' line))) before in
          List.iter (fun room -> ignore (ok (Lanes.Repo.lane room ~name:"gleb-codex"))) rooms;
          List.for_all (fun line -> List.mem line (refs ())) before
          && List.length (List.sort_uniq String.compare named) = List.length named
          && not (List.exists (fun name -> List.mem name known) named));
      Test.make ~name:"leases: a lease from the wire is a positive number" ~count:1 Gen.unit (fun () ->
          List.map (fun n -> Option.map (fun (lease : Lanes.Lease.t) -> (lease :> int)) (Lanes.Lease.of_int n)) [ -1; 0; 1; 7 ] = [ None; None; Some 1; Some 7 ]
          && (Lanes.Lease.next Lanes.Lease.first :> int) = 2);
      Test.make ~name:"merging two lanes by definition never loses either lane's commit" ~count:repos
        ~print:(fun (ours, theirs) -> Printf.sprintf "claude changes %s; codex changes %s" (String.concat "," ours) (String.concat "," theirs))
        Gen.(
          let pick = map (fun picked -> List.sort_uniq compare picked) (list_size (int_range 1 2) (oneof_list definitions)) in
          pair pick pick |> map (fun (ours, theirs) -> (ours, List.filter (fun name -> not (List.mem name ours)) theirs)))
        (fun (ours, theirs) ->
          let repo = project () in
          Fun.protect ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote repo))) @@ fun () ->
          let room = ok (Lanes.Repo.room ~project:repo ~branch:"fix-cte") in
          let claude = ok (Lanes.Repo.lane room ~name:"gleb-claude") and codex = ok (Lanes.Repo.lane room ~name:"anna-codex") in
          edited (Lanes.Repo.folder claude) (List.map (fun name -> (name, "\"claude " ^ name ^ "\"")) ours);
          edited (Lanes.Repo.folder codex) (List.map (fun name -> (name, "\"codex " ^ name ^ "\"")) theirs);
          let commit lane author = match ok (Lanes.Repo.committed lane (signed author "turn")) with Committed commit -> Some commit | Unchanged -> None in
          let first = commit claude "Claude" and second = commit codex "Codex" in
          let merge lane others author = ok (Lanes.Repo.merged room lane ~others (signed author "Checkpoint")) in
          let outcomes = [ merge claude [ codex ] "Claude"; merge codex [ claude ] "Codex" ] in
          let head = ok (Lanes.Repo.head room) in
          let text = out repo ("git show " ^ head ^ ":lib.ml") in
          let contains needle = List.exists (fun line -> String.trim line = needle) (String.split_on_char '\n' text) in
          (List.for_all (function Lanes.Repo.Merged _ | Current -> true | Conflicted _ -> false) outcomes || Test.fail_reportf "conflicted: %s" text)
          && (List.for_all (fun name -> contains ("\"claude " ^ name ^ "\"")) ours || Test.fail_reportf "room lost claude: %s" text)
          && (List.for_all (fun name -> contains ("\"codex " ^ name ^ "\"")) theirs || Test.fail_reportf "room lost codex: %s" text)
          && List.for_all (fun commit -> Sys.command (Printf.sprintf "cd %s && git merge-base --is-ancestor %s %s" (Filename.quote repo) commit head) = 0) (List.filter_map Fun.id [ first; second ])
          && List.for_all (fun name -> contains ("\"claude " ^ name ^ "\"")) ours
          && List.for_all (fun name -> contains ("\"codex " ^ name ^ "\"")) theirs
          && read repo "lib.ml" = source (List.map (fun name -> (name, "\"" ^ name ^ "\"")) definitions));
      Test.make ~name:"a conflict stops the merge and keeps both lanes and the room as they were" ~count:repos
        ~print:(fun name -> "both change " ^ name)
        Gen.(oneof_list definitions)
        (fun name ->
          let repo = project () in
          Fun.protect ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote repo))) @@ fun () ->
          let room = ok (Lanes.Repo.room ~project:repo ~branch:"fix-cte") in
          let claude = ok (Lanes.Repo.lane room ~name:"gleb-claude") and codex = ok (Lanes.Repo.lane room ~name:"anna-codex") in
          edited (Lanes.Repo.folder claude) [ (name, "\"claude\"") ];
          edited (Lanes.Repo.folder codex) [ (name, "\"codex\"") ];
          ignore (ok (Lanes.Repo.committed claude (signed "Claude" "turn")));
          ignore (ok (Lanes.Repo.committed codex (signed "Codex" "turn")));
          ignore (ok (Lanes.Repo.merged room claude ~others:[] (signed "Claude" "Checkpoint")));
          let head = ok (Lanes.Repo.head room) in
          let lanes () = List.map (fun lane -> (out repo ("git rev-parse " ^ Lanes.Repo.lane_branch lane), read (Lanes.Repo.folder lane) "lib.ml")) [ claude; codex ] in
          let before = lanes () in
          match ok (Lanes.Repo.merged room codex ~others:[ claude ] (signed "Codex" "Checkpoint")) with
          | Conflicted [ "lib.ml" ] -> ok (Lanes.Repo.head room) = head && lanes () = before
          | Conflicted files -> Test.fail_reportf "conflicted on %s" (String.concat ", " files)
          | Merged _ | Current -> Test.fail_report "merged over a conflict");
    ]
