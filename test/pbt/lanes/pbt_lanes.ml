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
                 let word = Yojson.Safe.Util.member "tag" (Protocol.room_role_to_json role) in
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
