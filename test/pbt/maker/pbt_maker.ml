open QCheck2

(** What the replayed model answers at one turn: a whole module under some name, a missing integration, or prose. *)
type answer = Module of { name : string; body : string } | Needing of string | Prose of string

(** What the fake host shows once a widget's sources answered. *)
type sight = Sighted | Unsighted

(** What the fake studio does with a shot: no browser, or shots with findings of these severities. *)
type shooting = No_browser | Shot of Design.Critique.severity list

(** What the fake critic answers. *)
type critic = Critic_finds of Design.Critique.severity list | Critic_fails

(** Whether a call the maker makes of its world goes on or never comes back. *)
type hang = Returns | Hangs

(** Whether the person stops the maker, at the n-th call it makes of its world. *)
type stop = Not_stopped | Stopped_at of { call : int; hang : hang }

(** What the maker starts from. *)
type start = Fresh | Changing_todo

(** Whether the person's widgets folder is there before the maker writes into it. *)
type folder = Present | Absent

type plan = {
  answers : answer list;
  builds : Maker.build list;
  sights : sight list;
  shots : shooting list;
  critics : critic list;
  attempts : int;
  fixes : int;
  start : start;
  folder : folder;
  stop : stop;
}

(** Something the maker's session told its caller, in order. *)
type told = Progress of Maker.progress | Journal of Driver.event

(** A run of the maker on a plan: how it ended, what it told, where the stop fell in that, and the world around it. *)
type observed = {
  ended : Maker.ended;
  told : told list;
  stopped_after : int option;
  layer_at_stop : (string * string) list option;
  layer : (string * string) list;
  outside_before : (string * string) list;
  outside_after : (string * string) list;
  status : string;
  commits : string;
}

let wish = "a todo list"

let snapshot ?(except = []) root =
  let rec walked relative =
    let full = Filename.concat root relative in
    match (List.mem relative except, Sys.is_directory full) with
    | true, _ -> []
    | false, true ->
        (relative ^ "/", "")
        :: List.concat_map (fun name -> walked (if relative = "" then name else Filename.concat relative name)) (List.sort String.compare (Array.to_list (Sys.readdir full)))
    | false, false -> [ (relative, In_channel.with_open_bin full In_channel.input_all) ]
    | exception Sys_error _ -> []
  in
  walked ""

let output command =
  let channel = Unix.open_process_in command in
  let text = In_channel.input_all channel in
  ignore (Unix.close_process_in channel);
  String.trim text

let observed plan =
  let root = Filename.temp_dir "teaide-pbt-maker" "" in
  let at path = Filename.concat root path in
  let quoted = Filename.quote in
  List.iter (fun folder -> Sys.mkdir (at folder) 0o755) [ "project"; "config"; "outside"; "model"; "model/.teaide" ];
  let put path text = Out_channel.with_open_bin (at path) (fun channel -> output_string channel text) in
  put "project/README.md" "# A plain repository\n";
  put "project/main.ml" "let () = print_endline \"hi\"\n";
  put "config/settings.json" "{}\n";
  (match plan.folder with
  | Present ->
      Sys.mkdir (at "config/widgets") 0o755;
      put "config/widgets/Old.elm" "module Old exposing (main)\n\nmain = 1\n"
  | Absent -> ());
  put "outside/Secret.elm" "module Secret exposing (main)\n";
  ignore
    (Sys.command
       (Printf.sprintf "git -C %s init -q -b main && git -C %s add -A && git -C %s -c user.name=T -c user.email=t@example.com commit -qm start" (quoted (at "project"))
          (quoted (at "project")) (quoted (at "project"))));
  let reply = function
    | Module { name; body } -> "Here it is.\n\n```elm\nmodule " ^ name ^ " exposing (main)\n\n" ^ body ^ "\n```"
    | Needing what -> "Needs: " ^ what
    | Prose text -> text
  in
  put "model/.teaide/model.json" {|{"provider": "replay", "script": "replay.json"}|};
  Yojson.Safe.to_file (at "model/replay.json")
    (`Assoc [ ("widgets", `List [ `Assoc [ ("widget", `String wish); ("turns", `List (List.map (fun answer -> `Assoc [ ("reply", `String (reply answer)) ]) plan.answers)) ] ]) ]);
  let model = match Model.read ~project:(at "model") with Ok model -> model | Error _ -> failwith "the replay model did not load" in
  let layer = Widgets.Layer.personal ~config:(at "config") ~project:(at "project") in
  let outside () = snapshot ~except:[ "config/widgets"; "model" ] root in
  let outside_before = outside () in
  let told = ref [] and calls = ref 0 and stopped_after = ref None and layer_at_stop = ref None in
  let cancelled, stop = Lwt.wait () in
  let called () =
    incr calls;
    match plan.stop with
    | Stopped_at { call; hang } when call = !calls ->
        stopped_after := Some (List.length !told);
        layer_at_stop := Some (snapshot (at "config/widgets"));
        Lwt.wakeup_later stop ();
        hang
    | Stopped_at _ | Not_stopped -> Returns
  in
  let answered value = match called () with Returns -> Lwt.return value | Hangs -> fst (Lwt.wait ()) in
  let queue items = ref items in
  let next queue fallback = match !queue with item :: rest -> queue := rest; item | [] -> fallback in
  let builds = queue plan.builds and sights = queue plan.sights and shots = queue plan.shots and critics = queue plan.critics in
  let shot_of severities =
    {
      Studio.id = Option.get (Design.Shot.Id.of_string "sh1-288x720");
      viewport = Option.get (Design.Shot.Viewport.make ~width:288 ~height:720);
      findings = Some (List.map (fun severity -> { Design.Critique.check = States; severity; summary = "a state"; places = [] }) severities);
      blocked = [];
    }
  in
  let bench : Maker.bench =
    {
      watched = (fun _ -> { built = (fun () -> answered (next builds Maker.Runs)); failure = (fun () -> None) });
      sight =
        (fun _ ->
          answered
            (match next sights Sighted with
            | Sighted -> Some { Widgets.Host.tree = `Null; fed = [ "todos" ]; silent = [] }
            | Unsighted -> None));
      outlines = (fun () -> []);
      shoot =
        (fun _ ~label:_ _ ->
          answered (match next shots No_browser with No_browser -> Error (`Browser Design.Browser.No_browser) | Shot severities -> Ok [ shot_of severities ]));
      criticise =
        (fun _ ~subject:_ _ _ ~shots:_ _ ->
          answered
            (match next critics Critic_fails with
            | Critic_fails -> Error (`Critic "no answer")
            | Critic_finds severities ->
                Ok
                  {
                    Studio.standing = List.map (fun severity -> { Design.Critique.check = Gaps; severity; summary = "a gap"; places = [] }) severities;
                    seen = [];
                  }));
      preferred = (fun _ ~subject:_ ~first:_ ~second:_ -> answered Design.Rounds.Neither);
      again = (fun () -> fst (Lwt.wait ()));
    }
  in
  let session : Maker.session =
    {
      on =
        (fun progress ->
          told := !told @ [ Progress progress ];
          answered ());
      journal =
        (fun (event : Session.event) ->
          (match event.happened with Logged logged -> told := !told @ [ Journal logged ] | Began _ | Merged _ | Proposed _ | Asking _ -> ());
          ignore (called ());
          Lwt.return_unit);
      cancelled;
    }
  in
  let basis =
    match plan.start with
    | Fresh -> Maker.New_widget
    | Changing_todo -> Maker.Changing { widget = Protocol.Widget_id "Todo"; source = "module Todo exposing (main)\n\nmain = 1" }
  in
  let tuning = { Tuning.stock with effort = Option.get (Tuning.Effort.make ~attempts:plan.attempts ~fixes:plan.fixes) } in
  let skills = Skills.Catalog.roots ~built_in:(at "no-skills") ~config:(at "config") ~project:(at "project") in
  let ended =
    Lwt_main.run
      (Lwt.pick
         [
           (let open Lwt.Syntax in
            let* ended = Maker.made ~skills ~layer ~session ~basis ~bench ~tuning (Servers.Meter.bounded ~project:(at "model") ~journal:Job.Journal.unkept ~tokens:max_int model) wish in
            let+ () = Lwt_unix.sleep 0.05 in
            ended);
           Lwt.map (fun () -> Maker.Cut "the test gave up after 20 s") (Lwt_unix.sleep 20.);
         ])
  in
  let outside_after = outside () in
  let observed =
    {
      ended;
      told = !told;
      stopped_after = !stopped_after;
      layer_at_stop = !layer_at_stop;
      layer = snapshot (at "config/widgets");
      outside_before;
      outside_after;
      status = output (Printf.sprintf "git -C %s status --porcelain --untracked-files=all" (quoted (at "project")));
      commits = output (Printf.sprintf "git -C %s rev-list --count --all" (quoted (at "project")));
    }
  in
  ignore (Sys.command ("rm -rf " ^ quoted root));
  observed

let plans =
  let open Gen in
  let piece =
    oneof_list
      [
        "main = Widget.text \"a `quoted` thing\"";
        "x```y";
        "-- é 日本 🎉";
        "\t\\\"tab\" and \\n";
        "\001control\002";
        "trailing\r";
        "    , text = \"\"\"triple\"\"\"";
        "module Other exposing (main)";
        "import Live";
      ]
  in
  let body = map (String.concat "\n") (list_size (int_range 0 5) piece) in
  let name =
    oneof
      [
        oneof_list [ "Todo"; "TodoList"; "Todo2"; "Old"; "Widget" ];
        oneof_list
          [
            "../../outside/Evil";
            "../Evil";
            "/tmp/Evil";
            "Foo/Bar";
            "Evil.elm";
            ".git";
            "Évil";
            "lower";
            String.make 70 'A';
            "../../project/Hacked";
            "..";
          ];
      ]
  in
  let answer =
    oneof_weighted
      [
        (6, map2 (fun name body -> Module { name; body }) name body);
        (1, map (fun what -> Needing what) (oneof_list [ "a SQLite integration"; "../../etc" ]));
        (1, map (fun text -> Prose text) (oneof_list [ "I would rather not."; "module ../../x exposing (main)"; "" ]));
      ]
  in
  let severities = list_size (int_range 0 3) (oneof_list Design.Critique.[ Must_fix; Should_fix; Consider; Verify ]) in
  let build = oneof [ pure Maker.Runs; pure (Maker.Breaks (Protocol.Compile_failed { report = "TYPE MISMATCH" })) ] in
  let stop =
    oneof_weighted
      [ (1, pure Not_stopped); (2, map2 (fun call hang -> Stopped_at { call; hang }) (int_range 1 40) (oneof_list [ Returns; Hangs ])) ]
  in
  map
    (fun ((answers, builds, sights, shots), (critics, (attempts, fixes), (start, folder), stop)) ->
      { answers; builds; sights; shots; critics; attempts; fixes; start; folder; stop })
    (pair
       (quad (list_size (int_range 0 12) answer) (list_size (int_range 0 6) build) (list_size (int_range 0 4) (oneof_list [ Sighted; Unsighted ]))
          (list_size (int_range 0 4) (oneof [ pure No_browser; map (fun found -> Shot found) severities ])))
       (quad
          (list_size (int_range 0 4) (oneof [ pure Critic_fails; map (fun found -> Critic_finds found) severities ]))
          (pair (int_range 1 6) (int_range 0 4))
          (pair (oneof_list [ Fresh; Changing_todo ]) (oneof_list [ Present; Absent ]))
          stop))

let shown plan =
  String.concat "; "
    [
      Printf.sprintf "%d answers: %s" (List.length plan.answers)
        (String.concat ", " (List.map (function Module { name; _ } -> "module " ^ name | Needing what -> "needs " ^ what | Prose text -> "prose " ^ String.escaped text) plan.answers));
      Printf.sprintf "effort %d+%d" plan.attempts plan.fixes;
      (match plan.folder with Present -> "the widgets folder there" | Absent -> "no widgets folder yet");
      (match plan.stop with Not_stopped -> "not stopped" | Stopped_at { call; hang } -> Printf.sprintf "stopped at call %d (%s)" call (match hang with Returns -> "returns" | Hangs -> "hangs"));
    ]

let sources plan = List.filter_map (function Module { name; body } -> Some (name, "module " ^ name ^ " exposing (main)\n\n" ^ body) | Needing _ | Prose _ -> None) plan.answers

let () =
  Pbt.run
    [
      Test.make ~name:"maker: whatever the model answers, only the person's layer changes and the project stays clean" ~count:(Pbt.count 60) ~print:shown plans
        (fun plan ->
          let observed = observed { plan with stop = Not_stopped } in
          let layer_ok =
            List.for_all
              (fun (path, content) ->
                match (path, Filename.chop_suffix_opt ~suffix:".elm" path) with
                | "/", _ -> true
                | "Old.elm", _ -> content = "module Old exposing (main)\n\nmain = 1\n" || List.mem ("Old", content) (sources plan)
                | _, Some name -> Option.is_some (Widgets.Layer.Name.parsed name) && List.exists (fun (_, source) -> source = content) (sources plan)
                | _, None -> false)
              observed.layer
          in
          match (observed.ended, observed.outside_before = observed.outside_after, observed.status, observed.commits, layer_ok) with
          | (Maker.Ended _ | Stopped), true, "", "1", true -> true
          | Cut report, _, _, _, _ -> Test.fail_reportf "the session was cut: %s" report
          | _, false, _, _, _ ->
              Test.fail_reportf "something outside the layer changed: %s"
                (String.concat ", "
                   (List.map fst (List.filter (fun entry -> not (List.mem entry observed.outside_before)) observed.outside_after)
                   @ List.map fst (List.filter (fun entry -> not (List.mem entry observed.outside_after)) observed.outside_before)))
          | _, true, status, commits, layer_ok ->
              Test.fail_reportf "git status %S, %s commits, layer %s: %s" status commits
                (match layer_ok with true -> "as written" | false -> "holds what the model did not send")
                (String.concat ", " (List.map (fun (path, content) -> path ^ " = " ^ String.escaped content) observed.layer)));
      Test.make ~name:"maker: past teagent's eight programs a model session has, every attempt is one more program of the session" ~count:(Pbt.count 4)
        ~print:shown
        Gen.(
          map
            (fun attempts ->
              {
                answers = List.init attempts (fun index -> Module { name = "Todo"; body = "main = " ^ string_of_int index });
                builds = List.init attempts (fun _ -> Maker.Breaks (Protocol.Compile_failed { report = "TYPE MISMATCH" }));
                sights = [];
                shots = [];
                critics = [];
                attempts;
                fixes = 0;
                start = Fresh;
                folder = Absent;
                stop = Not_stopped;
              })
            (int_range 9 12))
        (fun plan ->
          let observed = observed plan in
          let programs = List.length (List.filter (function Journal (Driver.Wrote _) -> true | Journal _ | Progress _ -> false) observed.told) in
          match observed.ended with
          | Ended (Error (Protocol.Widget_build_failed { attempts; _ })) when attempts = plan.attempts && programs = plan.attempts -> true
          | Ended _ | Stopped | Cut _ -> Test.fail_reportf "%d programs for %d attempts" programs plan.attempts);
      Test.make ~name:"maker: a stop at any step ends the session, with nothing journaled or written after it" ~count:(Pbt.count 120) ~print:shown plans
        (fun plan ->
          let observed = observed plan in
          let after = Option.map (fun index -> List.filteri (fun at _ -> at >= index) observed.told) observed.stopped_after in
          match (observed.stopped_after, after, observed.ended) with
          | None, _, (Maker.Ended _ | Stopped) -> true
          | None, _, Cut report -> Test.fail_reportf "cut: %s" report
          | Some _, Some later, Stopped -> (
              let progress = List.filter (function Progress _ -> true | Journal _ -> false) later in
              match (progress, List.rev later, observed.layer_at_stop) with
              | [], [], Some layer when layer = observed.layer -> true
              | [], Journal (Ended reason) :: _, Some layer when layer = observed.layer && reason = Driver.explained Cancelled -> true
              | _ :: _, _, _ -> Test.fail_reportf "%d progress events after the stop" (List.length progress)
              | [], _, Some layer when layer <> observed.layer -> Test.fail_reportf "the layer changed after the stop"
              | [], _, _ ->
                  Test.fail_reportf "the session's journal does not end with the stop: %s"
                    (String.concat " | "
                       (List.map (function Progress _ -> "progress" | Journal event -> Yojson.Safe.to_string (Driver.event_to_json event)) later)))
          | Some _, Some later, Maker.Ended _ ->
              Test.fail_reportf "it finished although these came after the stop: %s"
                (String.concat " | " (List.map (function Progress _ -> "progress" | Journal event -> Yojson.Safe.to_string (Driver.event_to_json event)) later))
          | Some _, _, Cut report -> Test.fail_reportf "cut: %s" report
          | Some _, None, _ -> false);
    ]
