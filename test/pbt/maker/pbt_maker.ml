open QCheck2

(** What the replayed model answers at one turn: a whole module under some name, a missing integration, or prose. *)
type answer = Module of { name : string; body : string } | Needing of string | Prose of string

(** What the fake host shows once a widget's sources answered; [Driven] runs the module the maker wrote, to be pressed. *)
type sight = Sighted | Unsighted | Driven | Inert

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

(** Whether a version that built goes on running, or the host tells of a failure of it once a person uses it. *)
type fall = Holds | Falls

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
  falls : fall list;
  stop : stop;
}

(** Something the maker's session told its caller, in order. *)
type told = Progress of Maker.progress | Journal of Driver.event

(** A run of the maker on a plan: how it ended, what it told, where the stop fell in that, the world around it, and the
    system prompts the replayed model received. *)
type observed = {
  ended : Maker.ended;
  ran : (Maker.build * fall) list;  (** How the version on disk stood each time the maker said it was seen running. *)
  last : (Maker.build * fall) option;  (** How the version written last stood. *)
  told : told list;
  stopped_after : int option;
  layer_at_stop : (string * string) list option;
  layer : (string * string) list;
  outside_before : (string * string) list;
  outside_after : (string * string) list;
  status : string;
  commits : string;
  received : string list;
  prompts : string list;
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

let observed ?(asked = wish) ?(instructions = fun () -> []) plan =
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
    (`Assoc [ ("widgets", `List [ `Assoc [ ("widget", `String asked); ("turns", `List (List.map (fun answer -> `Assoc [ ("reply", `String (reply answer)) ]) plan.answers)) ] ]) ]);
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
  let builds = queue plan.builds and sights = queue plan.sights and shots = queue plan.shots and critics = queue plan.critics and falls = queue plan.falls in
  let last = ref None and ran = ref [] in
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
      watched =
        (fun _ ->
          let build = next builds Maker.Runs and fall = next falls Holds in
          last := Some (build, fall);
          {
            built = (fun () -> answered build);
            failure =
              (fun () ->
                match (build, fall) with
                | Breaks failure, _ -> Some failure
                | Runs, Falls -> Some (Protocol.Interpreter_stuck { report = "a kernel with the wrong arguments: Debug.toString" })
                | Runs, Holds -> None);
          });
      sight =
        (fun (Protocol.Widget_id name) ->
          answered
            (match next sights Sighted with
            | Sighted -> Some { Widgets.Host.tree = `Null; sources = [ ("todos", Gave_items) ]; pressed = (fun _ _ -> None) }
            | Unsighted -> None
            | Inert ->
                Some
                  {
                    Widgets.Host.tree = `List [ `String "EmptyState"; `Assoc [ ("title", `String "Unavailable"); ("text", `String "It needs a call first.") ] ];
                    sources = [];
                    pressed = (fun _ _ -> None);
                  }
            | Driven ->
                let main = { Value.module_name = name; name = "main" } in
                Option.bind
                  (Result.to_option
                     (Lang.compile_modules (Lang.Calls.plugging [] Lang.Calls.pure)
                        [
                          ("Action", Widgets.Library.action);
                          ("Bus", Widgets.Library.bus);
                          ("Widget", Widgets.Library.widget);
                          ("Feed", Widgets.Library.feed);
                          ("Auto", Widgets.Library.auto);
                          (name, In_channel.with_open_bin (at ("config/widgets/" ^ name ^ ".elm")) In_channel.input_all);
                        ]
                        ~entries:[ main ]))
                  (fun modules ->
                    Option.bind
                      (Result.to_option (Live.started (Interp.load ~budget:(Each 5_000_000) modules) main))
                      (fun (live, _) -> Widgets.Host.seen live ~sources:[]))));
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
      look = (fun _ -> "");
      declare = (fun _ -> Lwt.return (Maker.Refused Denied));
    }
  in
  let session : Maker.session =
    {
      on =
        (fun progress ->
          (match progress with Seen_running _ -> ran := !ran @ Option.to_list !last | _ -> ());
          told := !told @ [ Progress progress ];
          answered ());
      journal =
        (fun (event : Session.event) ->
          (match event.happened with Logged logged -> told := !told @ [ Journal logged ] | Began _ | Merged _ | Proposed _ | Asking _ -> ());
          ignore (called ());
          Lwt.return_unit);
      cancelled;
      instructions;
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
            let* ended = Maker.made ~skills ~layer ~session ~basis ~bench ~tuning (Servers.Meter.bounded (Servers.Core.started ~widest:(fun _ -> Servers.granted ~project:(at "model") ~apis:[] ~untrusted:[])) ~name:"maker trial" ~project:(at "model") ~journal:Job.Journal.unkept ~tokens:max_int model) asked in
            let+ () = Lwt_unix.sleep 0.05 in
            ended);
           Lwt.map (fun () -> Maker.Cut "the test gave up after 20 s") (Lwt_unix.sleep 20.);
         ])
  in
  let outside_after = outside () in
  let received field =
    match In_channel.with_open_bin (at "model/.teaide/replay/received.jsonl") In_channel.input_all with
    | text ->
        List.filter_map
          (fun line -> match Yojson.Safe.from_string line with json -> Yojson.Safe.Util.(to_string_option (member field json)) | exception Yojson.Json_error _ -> None)
          (String.split_on_char '\n' text)
    | exception Sys_error _ -> []
  in
  let observed =
    {
      ended;
      ran = !ran;
      last = !last;
      told = !told;
      stopped_after = !stopped_after;
      layer_at_stop = !layer_at_stop;
      layer = snapshot (at "config/widgets");
      outside_before;
      outside_after;
      status = output (Printf.sprintf "git -C %s status --porcelain --untracked-files=all" (quoted (at "project")));
      commits = output (Printf.sprintf "git -C %s rev-list --count --all" (quoted (at "project")));
      received = List.filter (fun system -> not (String.starts_with ~prefix:"You check whether a widget" system)) (received "system");
      prompts = received "last";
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
    (fun ((answers, builds, sights, shots), (critics, (attempts, fixes), (start, folder), (falls, stop))) ->
      { answers; builds; sights; shots; critics; attempts; fixes; start; folder; falls; stop })
    (pair
       (quad (list_size (int_range 0 12) answer) (list_size (int_range 0 6) build) (list_size (int_range 0 4) (oneof_list [ Sighted; Unsighted ]))
          (list_size (int_range 0 4) (oneof [ pure No_browser; map (fun found -> Shot found) severities ])))
       (quad
          (list_size (int_range 0 4) (oneof [ pure Critic_fails; map (fun found -> Critic_finds found) severities ]))
          (pair (int_range 1 6) (int_range 0 4))
          (pair (oneof_list [ Fresh; Changing_todo ]) (oneof_list [ Present; Absent ]))
          (pair (list_size (int_range 0 6) (oneof_weighted [ (3, pure Holds); (1, pure Falls) ])) stop)))

let shown plan =
  String.concat "; "
    [
      Printf.sprintf "%d answers: %s" (List.length plan.answers)
        (String.concat ", " (List.map (function Module { name; _ } -> "module " ^ name | Needing what -> "needs " ^ what | Prose text -> "prose " ^ String.escaped text) plan.answers));
      Printf.sprintf "effort %d+%d" plan.attempts plan.fixes;
      (match plan.folder with Present -> "the widgets folder there" | Absent -> "no widgets folder yet");
      (match plan.stop with Not_stopped -> "not stopped" | Stopped_at { call; hang } -> Printf.sprintf "stopped at call %d (%s)" call (match hang with Returns -> "returns" | Hangs -> "hangs"));
    ]

let game ~keyed =
  String.concat "\n"
    [
      "import Live";
      "import Widget";
      "";
      "";
      "type Msg";
      "    = Move Int";
      "";
      "";
      "main : Live.Program (List Int) Msg (Widget.Widget Msg)";
      "main =";
      "    Live.program";
      "        { init = ( [ 2, 0, 0, 2 ], Cmd.none )";
      "        , update = \\(Move by) cells -> ( List.map (\\cell -> cell + by) cells, Cmd.none )";
      "        , view =";
      "            \\cells ->";
      (match keyed with
      | `Keyed -> "                Widget.keys [ ( \"ArrowLeft\", Move 1 ), ( \"ArrowRight\", Move 2 ), ( \"ArrowUp\", Move 3 ), ( \"ArrowDown\", Move 4 ) ]"
      | `Unkeyed -> "                identity");
      "                    (Widget.table [ \"\", \"\", \"\", \"\" ] [ List.map (\\cell -> Widget.text (String.fromInt cell)) cells ])";
      "        , subscriptions = \\_ -> Sub.none";
      "        }";
    ]

let sources plan = List.filter_map (function Module { name; body } -> Some (name, "module " ^ name ^ " exposing (main)\n\n" ^ body) | Needing _ | Prose _ -> None) plan.answers

let trees =
  let open Gen in
  let plain = oneof_list [ "label"; "title"; "text"; "body"; "items"; "on"; "only"; "onward"; "one" ] in
  let handler = oneof_list [ "onPress"; "onInput"; "onTick"; "onKey"; "onSubmit" ] in
  let tag = oneof_list [ "EmptyState"; "Text"; "Stack"; "LiveTile"; "Act"; "Heading" ] in
  sized_size (int_range 0 4)
  @@ fix (fun tree depth ->
         match depth with
         | 0 -> oneof [ map (fun text -> `String text) (string_size ~gen:printable (int_range 0 6)); pure `Null ]
         | _ ->
             oneof
               [
                 map (fun items -> `List items) (list_size (int_range 0 3) (tree (depth - 1)));
                 map2
                   (fun tag fields -> `List [ `String tag; `Assoc fields ])
                   tag
                   (list_size (int_range 0 3) (pair (oneof_weighted [ (5, plain); (1, handler) ]) (tree (depth - 1))));
               ])

let rec stirring (json : Yojson.Safe.t) =
  match json with
  | `List items -> List.exists stirring items
  | `Assoc fields -> List.exists (fun (field, child) -> List.mem field [ "onPress"; "onInput"; "onTick"; "onKey"; "onSubmit" ] || stirring child) fields
  | _ -> false

let () =
  Pbt.run
    [
      Test.make ~name:"maker: a widget stirs exactly when a source feeds it or a handler sits anywhere in its view"
        ~count:(Pbt.count 500) ~print:Yojson.Safe.to_string trees
        (fun tree ->
          match (Maker.Purpose.motion ~sources:[] tree, stirring tree, Maker.Purpose.motion ~sources:[ ("todos", Gave_none) ] tree) with
          | Still, false, Stirs | Stirs, true, Stirs -> true
          | Still, true, _ -> Test.fail_report "still, with a handler in its view"
          | Stirs, false, _ -> Test.fail_report "stirs with no source or handler"
          | _, _, Still -> Test.fail_report "still although a source feeds it");
      Test.make ~name:"maker: only a widget that stirs and the judge found doing the ask serves it; a still one falls short without a judge"
        ~count:(Pbt.count 200)
        Gen.(
          pair
            (oneof_list Maker.Purpose.[ None; Some Still; Some Stirs ])
            (oneof
               [
                 pure (Ok Maker.Purpose.Does);
                 map2 (fun lacks needs -> Ok (Maker.Purpose.Short { lacks; needs })) (string_size (int_range 1 8)) (string_size (int_range 1 8));
                 pure (Error "no answer");
               ]))
        (fun (motion, verdict) ->
          let asked = ref 0 in
          let purpose = Lwt_main.run (Maker.Purpose.judged motion (fun () -> incr asked; Lwt.return verdict)) in
          match (motion, verdict, purpose, !asked) with
          | Some Stirs, Ok Does, Serves _, 1 -> true
          | Some Stirs, Ok (Short { lacks; needs }), Falls_short shown, 1 -> (lacks, needs) = (shown.lacks, shown.needs) || Test.fail_report "the judge's words changed"
          | Some Stirs, Error _, Unjudged _, 1 -> true
          | Some Still, _, Falls_short _, 0 -> true
          | None, _, Unjudged _, 0 -> true
          | _, _, Serves _, _ -> Test.fail_report "it serves without evidence"
          | _ -> Test.fail_reportf "asked the judge %d times for this" !asked);
      Test.make ~name:"maker: the judge's verdict reads back as it was written" ~count:(Pbt.count 200)
        Gen.(oneof [ pure Maker.Purpose.Does; map2 (fun lacks needs -> Maker.Purpose.Short { lacks; needs }) (string_size ~gen:printable (int_range 0 20)) (string_size ~gen:printable (int_range 0 20)) ])
        (fun verdict -> Derived.parsed Maker.Purpose.verdict_of_json (Yojson.Basic.to_string (Maker.Purpose.verdict_to_json verdict)) = Ok verdict);
      Test.make ~name:"maker: a still stub is sent back on each attempt, never seen running, and ends falling short" ~count:(Pbt.count 6)
        Gen.(int_range 1 3)
        (fun attempts ->
          let observed =
            observed
              {
                answers = List.init attempts (fun index -> Module { name = "Todo"; body = "main = " ^ string_of_int index });
                builds = [];
                sights = List.init attempts (fun _ -> Inert);
                shots = [];
                critics = [];
                attempts;
                fixes = 1;
                start = Fresh;
                folder = Absent;
                falls = [];
                stop = Not_stopped;
              }
          in
          let short = List.length (List.filter (function Progress (Maker.Fell_short _) -> true | _ -> false) observed.told) in
          let seen = List.exists (function Progress (Maker.Seen_running _) -> true | _ -> false) observed.told in
          let sent_back = List.length (List.filter (fun prompt -> String.starts_with ~prefix:"A judge apart from you" prompt) observed.prompts) in
          match observed.ended with
          | Ended (Ok (Made { purpose = Falls_short _; _ })) when short = attempts - 1 && sent_back = attempts - 1 && not seen -> true
          | Ended (Ok (Made { purpose = Serves _ | Unjudged _; _ })) -> Test.fail_report "a still stub was made"
          | _ -> Test.fail_reportf "%d sent back, %d short, seen %b" sent_back short seen);
      Test.make ~name:"maker: a render check reports live data only after a source has answered" ~count:1 Gen.unit (fun () ->
          Maker.Trial.judged ~sources:[] ~hands:No_controls `Null = Rendered
          && Maker.Trial.judged ~sources:[ ("source", Gave_items) ] ~hands:No_controls `Null = Fine);
      Test.make
        ~name:"maker: a widget whose lists are all empty never shows live data; with controls it waits for the person, without them it has no data yet"
        ~count:(Pbt.count 300)
        ~print:(fun (sources, hands) ->
          String.concat ", "
            (List.map
               (fun (source, answer) ->
                 source ^ "=" ^ match answer with Widgets.Host.Gave_items -> "items" | Gave_none -> "none" | Gave_state -> "state" | Unanswered -> "silent")
               sources)
          ^ match hands with Maker.Trial.Controls -> " with controls" | No_controls -> " without controls")
        Gen.(
          pair
            (list_size (int_range 0 4)
               (pair (oneof_list [ "audio.clips"; "audio.recorder"; "todos" ]) (oneof_list Widgets.Host.[ Gave_items; Gave_none; Gave_state; Unanswered ])))
            (oneof_list Maker.Trial.[ Controls; No_controls ]))
        (fun (sources, hands) ->
          let has answer = List.exists (fun (_, given) -> given = answer) sources in
          let emptied = has Gave_none && not (has Gave_items) in
          match Maker.Trial.judged ~sources ~hands `Null with
          | Rendered -> sources = [] || Test.fail_reportf "rendered with sources"
          | Fine -> ((has Gave_items || has Gave_state) && (not emptied) && not (has Unanswered)) || Test.fail_reportf "live data with nothing in its lists"
          | Awaits_person -> (hands = Controls && not (has Gave_items)) || Test.fail_reportf "waits for the person with data or no controls"
          | Unfed -> (hands = No_controls && emptied && not (has Unanswered)) || Test.fail_reportf "no data yet, wrongly"
          | Silent silent ->
              (silent <> [] && List.for_all (fun source -> List.mem (source, Widgets.Host.Unanswered) sources) silent)
              || Test.fail_reportf "silent sources that answered"
          | trial -> Test.fail_reportf "judged %s" (Maker.Trial.describe trial));
      Test.make ~name:"maker: the live-data check reaches an end on every run: seen, or overdue once its time is spent, and an end never moves"
        ~count:(Pbt.count 500)
        ~print:(fun signals -> String.concat " " (List.map (function Maker.Check.Saw n -> Printf.sprintf "saw %d" n | Waited d -> Printf.sprintf "waited %.1f" d) signals))
        Gen.(list_size (int_range 0 12) (oneof [ map (fun n -> Maker.Check.Saw n) (int_range 0 9); map (fun d -> Maker.Check.Waited d) (float_range (-1.) 12.) ]))
        (fun signals ->
          let limit = 20. in
          let ran =
            List.fold_left
              (fun check signal ->
                match (check, Maker.Check.next ~limit check signal) with
                | (Maker.Check.Seen _ | Overdue _), moved when moved <> check -> Test.fail_reportf "an ended check moved on"
                | _, next -> next)
              Maker.Check.begun signals
          in
          let spent = List.fold_left (fun spent -> function Maker.Check.Waited d -> spent +. Float.max 0. d | Saw _ -> spent) 0. signals in
          let saw = List.exists (function Maker.Check.Saw _ -> true | Waited _ -> false) signals in
          match (ran, Maker.Check.next ~limit ran (Waited limit), spent >= limit, saw) with
          | Checking _, _, true, _ | Checking _, _, _, true -> Test.fail_reportf "still checking after %.1f s of %.1f" spent limit
          | _, Checking _, _, _ -> Test.fail_reportf "still checking once the whole time is spent"
          | (Seen _ | Overdue _ | Checking _), (Seen _ | Overdue _), _, _ -> true);
      Test.make ~name:"maker: every live-data check it begins ends in a trial before anything else is told" ~count:(Pbt.count 40) ~print:shown plans (fun plan ->
          let observed = observed { plan with stop = Not_stopped } in
          let rec ended = function
            | Progress (Trying _) :: Progress (Tried _) :: rest -> ended rest
            | Progress (Trying _) :: _ -> false
            | _ :: rest -> ended rest
            | [] -> true
          in
          match observed.ended with
          | Ended _ when ended observed.told -> true
          | Ended _ -> Test.fail_reportf "a live-data check began and never ended"
          | Stopped | Cut _ -> true);
      Test.make ~name:"maker: changing a widget cannot write a different module on the final attempt" ~count:1 Gen.unit (fun () ->
          let run =
            observed
              { answers = [ Module { name = "Replacement"; body = "main = 2" } ];
                builds = []; sights = []; shots = []; critics = []; attempts = 1; fixes = 0; start = Changing_todo; folder = Absent; falls = []; stop = Not_stopped }
          in
          match run.ended with
          | Maker.Ended (Error (Model_sent_no_module _)) -> List.assoc_opt "Replacement.elm" run.layer = None
          | _ -> false);
      Test.make
        ~name:"maker: whatever the model answers, only the person's layer changes, the project stays clean, and a new widget never writes over a kept one"
        ~count:(Pbt.count 60) ~print:shown plans
        (fun plan ->
          let observed = observed { plan with stop = Not_stopped } in
          let kept = "module Old exposing (main)\n\nmain = 1\n" in
          let layer_ok =
            List.for_all
              (fun (path, content) ->
                match (path, Filename.chop_suffix_opt ~suffix:".elm" path, plan.start, plan.folder) with
                | "/", _, _, _ -> true
                | "Old.elm", _, Fresh, Present -> content = kept
                | "Old.elm", _, Changing_todo, Present -> content = kept || List.mem ("Old", content) (sources plan)
                | _, Some name, _, _ ->
                    Option.is_some (Widgets.Layer.Name.parsed name)
                    && List.exists
                         (fun (sent, source) ->
                           source = content
                           || sent = "Old"
                              && String.starts_with ~prefix:"module Old " source
                              && content = "module " ^ name ^ String.sub source 10 (String.length source - 10))
                         (sources plan)
                | _, None, _, _ -> false)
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
                falls = [];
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
      Test.make
        ~name:"maker: it says a widget runs, and ends with one made, only when the version on disk built and the host told of no failure of it since"
        ~count:(Pbt.count 80) ~print:shown plans
        (fun plan ->
          let observed = observed { plan with stop = Not_stopped } in
          let failed = List.filter (function Maker.Runs, Holds -> false | Runs, Falls | Breaks _, _ -> true) in
          match (failed observed.ran, observed.ended, failed (Option.to_list observed.last)) with
          | _ :: _, _, _ -> Test.fail_report "it said the widget runs while the version on disk had failed"
          | [], Ended (Ok (Made _)), _ :: _ -> Test.fail_report "it made a widget whose version on disk had failed"
          | [], Ended (Ok (Made _)), [] when observed.last = None -> Test.fail_report "it made a widget it never wrote"
          | [], _, _ -> true);
      Test.make ~name:"maker: a widget that runs and then fails once used is never kept, and with no version that runs it ends as not built, with why" ~count:1
        Gen.unit (fun () ->
          let made falls fixes =
            (observed
               {
                 answers = List.init 3 (fun index -> Module { name = "Recorder"; body = "main = " ^ string_of_int index });
                 builds = [];
                 sights = [];
                 shots = [ Shot [ Should_fix ]; Shot [ Should_fix ] ];
                 critics = [];
                 attempts = 1;
                 fixes;
                 start = Fresh;
                 folder = Absent;
                 falls;
                 stop = Not_stopped;
               })
              .ended
          in
          match (made [ Falls ] 0, made [ Holds; Falls; Falls ] 1, made [ Holds; Falls; Holds ] 1) with
          | ( Ended (Error (Widget_build_failed { failure = Interpreter_stuck _; _ })),
              Ended (Error (Widget_build_failed { failure = Interpreter_stuck _; _ })),
              Ended (Ok (Made { checked = Left _; _ })) ) ->
              true
          | Ended (Ok (Made _)), _, _ -> Test.fail_report "a widget that failed once used was made"
          | _, Ended (Ok (Made _)), _ -> Test.fail_report "the fewest findings chose a version that failed again when it was put back"
          | _, _, Ended (Ok (Made _)) -> Test.fail_report "the version put back ran, but not with its findings"
          | _, _, _ -> Test.fail_report "it did not end as expected");
      Test.make ~name:"maker: the widget check finds every use of Debug, at its line and column, and nothing in comments, strings or other modules' paths"
        ~count:(Pbt.count 300)
        ~print:(fun lines -> String.concat "\n" (List.map (fun (indent, (line, _)) -> String.make indent ' ' ^ line) lines))
        Gen.(
          list_size (int_range 0 12)
            (pair (int_range 0 6)
               (oneof_list
                  [
                    ("x = String.fromInt 1", None);
                    ("-- Debug.toString in a comment", None);
                    ("s = \"Debug.log in a string\"", None);
                    ("y = Foo.Debug.thing", None);
                    ("{- Debug.todo -} t = 1", None);
                    ("v = debug.toString", None);
                    ("z = Debug.toString 1", Some ("Debug.toString", 4));
                    ("w = Debug.log \"a\" 2", Some ("Debug.log", 4));
                    ("import Debug", Some ("Debug", 7));
                    ("import Debug as D", Some ("Debug", 7));
                  ])))
        (fun lines ->
          let source = String.concat "\n" ("module Probe exposing (main)" :: List.map (fun (indent, (line, _)) -> String.make indent ' ' ^ line) lines) in
          let expected =
            List.concat
              (List.mapi (fun index (indent, (_, use)) -> Option.to_list (Option.map (fun (named, column) -> (named, index + 2, indent + column)) use)) lines)
          in
          match (Widgets.Optimised.of_modules [ ("Probe", source) ], expected) with
          | Ok _, [] -> true
          | Ok _, _ :: _ -> Test.fail_reportf "%d uses of Debug went unseen" (List.length expected)
          | Error (first, rest), _ -> (
              let found = List.map (fun (use : Widgets.Optimised.use) -> (use.named, use.line, use.column)) (first :: rest) in
              let report = Widgets.Optimised.report [ ("Probe", source) ] (first, rest) in
              match (found = expected, Option.map Maker.Kernel.plain (Maker.Kernel.missing (Compile_failed { report }))) with
              | true, Some "it uses Debug, which widgets do not have" -> true
              | true, _ -> Test.fail_reportf "the report does not read as Debug's: %s" report
              | false, _ ->
                  Test.fail_reportf "found %s"
                    (String.concat ", " (List.map (fun (named, line, column) -> Printf.sprintf "%s at %d:%d" named line column) found))));
      Test.make ~name:"maker: a 2048 without key handling gets a must-fix for behaviour or falls short, and one played with the arrows passes" ~count:1
        Gen.(pure ())
        (fun () ->
          let played keyed =
            let observed =
              observed ~asked:"Make me a widget with the game 2048"
                {
                  answers = List.init 2 (fun index -> Module { name = "Game"; body = game ~keyed ^ "\n-- " ^ string_of_int index });
                  builds = [];
                  sights = [ Driven; Driven ];
                  shots = [];
                  critics = [];
                  attempts = 2;
                  fixes = 0;
                  start = Fresh;
                  folder = Absent;
                  falls = [];
                  stop = Not_stopped;
                }
            in
            match observed.ended with
            | Maker.Ended (Ok (Made { purpose = Falls_short { lacks; _ }; _ })) -> [ { Design.Critique.check = Behaviour; severity = Must_fix; summary = lacks; places = [] } ]
            | Ended (Ok (Made { checked = Left findings; _ })) -> List.filter (fun (finding : Design.Critique.finding) -> finding.severity = Must_fix && finding.check = Behaviour) findings
            | Ended (Ok (Made { checked = Clean | Unchecked _; _ })) -> []
            | Ended (Ok (Needs what)) -> Test.fail_reportf "it asked for %s" what
            | Ended (Ok (Undeclared _)) -> Test.fail_report "its command was not declared"
            | Ended (Error problem) -> Test.fail_reportf "the making failed: %s" (Yojson.Basic.to_string (Protocol.problem_to_json problem))
            | Stopped | Cut _ -> Test.fail_report "the making was cut"
          in
          match (played `Unkeyed, played `Keyed) with
          | _ :: _, [] -> true
          | [], _ -> Test.fail_report "the 2048 that takes no keys got no must-fix for behaviour"
          | _ :: _, _ :: _ -> Test.fail_report "the 2048 played with the arrows got a must-fix for behaviour");
      Test.make
        ~name:
          "D84, D112: run 2's SQLite words reach a widget; the maker's prompt sends local data through a declared typed \
           command, not a here-document shell script, and refuses only the unreachable"
        ~count:1
        Gen.(pure ())
        (fun () ->
          let observed =
            observed ~asked:"A widget that connects to a local SQLite database and shows its tables. The database is /tmp/run3/shop.db"
              {
                answers = [ Module { name = "SqliteTables"; body = "main = 1" } ];
                builds = [];
                sights = [];
                shots = [];
                critics = [];
                attempts = 1;
                fixes = 0;
                start = Fresh;
                folder = Absent;
                falls = [];
                stop = Not_stopped;
              }
          in
          let holds needle text =
            let n = String.length needle in
            let rec from at = at + n <= String.length text && (String.sub text at n = needle || from (at + 1)) in
            from 0
          in
          (match observed.received with
          | [] -> Test.fail_report "the replayed model received no prompt"
          | prompts ->
              List.for_all
                (fun prompt ->
                  ((not (List.exists (fun refused -> holds refused prompt) [ "Needs: a SQLite"; "SQLite integration"; "integration that lists the tables"; "sqlite3"; "sqlgg" ]))
                  || Test.fail_report "the prompt still gives a local database as the example of a missing integration")
                  && (holds "Prefer a command the project declares" prompt && holds "Commands.<name>Once" prompt && holds "propose one and write no module" prompt && holds "Look: <path>" prompt
                      && holds "TeaIDE writes it to .teaide/commands.json, never you" prompt && holds "\"entry\"" prompt
                      && holds "never build a shell script out of here-documents" prompt
                      && not (List.exists (fun default -> holds default prompt) [ "is read through Terminal's runCommand"; "with the query in a quoted here-document" ])
                     || Test.fail_report "the prompt still makes a here-document shell script through runCommand the way to local data"))
                prompts)
          &&
          match observed.ended with
          | Ended (Ok (Made _)) -> true
          | Ended (Ok (Needs what)) -> Test.fail_reportf "it asked for %s" what
          | Ended (Ok (Undeclared _)) -> Test.fail_report "its command was not declared"
          | Ended (Error _) | Stopped | Cut _ -> Test.fail_report "no widget was made");
      Test.make ~name:"maker: the brief for a game shows Canvas (draw, gl, onPointer) beside the Carbon constructors" ~count:1
        Gen.(pure ())
        (fun () ->
          let observed =
            observed ~asked:"Make a Flappy Bird game"
              {
                answers = [ Module { name = "Flappy"; body = "main = 1" } ];
                builds = [];
                sights = [];
                shots = [];
                critics = [];
                attempts = 1;
                fixes = 0;
                start = Fresh;
                folder = Absent;
                falls = [];
                stop = Not_stopped;
              }
          in
          let holds needle text =
            let n = String.length needle in
            let rec from at = at + n <= String.length text && (String.sub text at n = needle || from (at + 1)) in
            from 0
          in
          match observed.received with
          | [] -> Test.fail_report "the replayed model received no prompt"
          | prompts ->
              List.for_all
                (fun prompt ->
                  List.for_all (fun needle -> holds needle prompt) [ "module Canvas"; "\ndraw : "; "\ngl :"; "\nonPointer : "; "`Widget.drawing` with a `Canvas`"; "module Widget" ]
                  || Test.fail_reportf "the prompt does not show Canvas: %s" prompt)
                prompts);
      Test.make ~name:"maker: instructions arriving during a model call supersede the draft before it is written" ~count:1 Gen.unit (fun () ->
          let checks = ref 0 in
          let instructions () =
            incr checks;
            match !checks with 2 -> [ "Ada says: Keep only today's forecast." ] | _ -> []
          in
          let run =
            observed ~instructions
              { answers = [ Module { name = "Stale"; body = "main = 1" }; Module { name = "Weather"; body = "main = 2" } ];
                builds = []; sights = []; shots = []; critics = []; attempts = 1; fixes = 0; start = Fresh; folder = Absent; falls = []; stop = Not_stopped }
          in
          List.exists (String.ends_with ~suffix:"Ada says: Keep only today's forecast.") run.prompts
          && List.exists (function Progress Maker.Instructed -> true | _ -> false) run.told
          && List.assoc_opt "Stale.elm" run.layer = None
          && Option.is_some (List.assoc_opt "Weather.elm" run.layer));
      Test.make ~name:"maker: a broken build is told by the line of the widget's own file and the compiler's first words"
        ~count:(Pbt.count 200)
        Gen.(pair (int_range 1 2000) (pair (oneof_list [ 'I'; 'T'; 'H' ]) (string_size ~gen:(oneof_list [ 'a'; 'z'; ' '; '`'; '.'; '_' ]) (int_range 0 40))))
        (fun (line, (first, rest)) ->
          let headline = String.make 1 first ^ rest in
          let report = Printf.sprintf "-- NAMING ERROR ---------- Dictaphone.elm\n\n%s:\n\n%d|    , Widget.status Widget.text_ \"\"\n        ^^^^\n\nHint: read the docs." headline line in
          Maker.broken (Compile_failed { report }) = Printf.sprintf "line %d: %s" line headline);
      Test.make ~name:"maker: unsupported Elm task helpers get Dartea's fallible command guidance" ~count:1 Gen.unit (fun () ->
          let missing = Maker.Kernel.missing (Compile_failed { report = "There is no `Elm.Kernel.Task.succeed` kernel value." }) in
          Option.fold ~none:false
            ~some:(fun kernel ->
              Maker.Kernel.plain kernel = "the widget uses unsupported Elm Task helpers"
              && String.ends_with ~suffix:"then handle its Result in update." (Maker.Kernel.hint kernel))
            missing
          && Maker.Kernel.missing (Compile_failed { report = "This call produces Task String Value." }) = None);
      Test.make ~name:"maker: the smallest widget the brief shows builds and runs as it stands" ~count:1
        Gen.(pure ())
        (fun () ->
          let main = { Value.module_name = "Counter"; name = "main" } in
          match
            Lang.compile_modules (Lang.Calls.plugging [] Lang.Calls.pure)
              [
                ("Action", Widgets.Library.action);
                ("Bus", Widgets.Library.bus);
                ("Widget", Widgets.Library.widget);
                ("Feed", Widgets.Library.feed);
                ("Auto", Widgets.Library.auto);
                ("Counter", Maker.skeleton);
              ]
              ~entries:[ main ]
          with
          | Error _ -> Test.fail_report "the brief's widget does not compile"
          | Ok modules -> (
              match Live.started (Interp.load ~budget:(Each 5_000_000) modules) main with
              | Ok _ -> true
              | Error _ -> Test.fail_report "the brief's widget does not start"));
      Test.make ~name:"maker: fix rounds stop after one round that leaves the same findings standing, and the Keep line names no selector" ~count:1
        Gen.(pure ())
        (fun () ->
          let observed =
            observed
              {
                answers = List.init 5 (fun index -> Module { name = "Todo"; body = "main = " ^ string_of_int index });
                builds = [];
                sights = [];
                shots = List.init 4 (fun _ -> Shot [ Should_fix ]);
                critics = List.init 4 (fun _ -> Critic_finds [ Should_fix ]);
                attempts = 1;
                fixes = 3;
                start = Fresh;
                folder = Absent;
                falls = [];
                stop = Not_stopped;
              }
          in
          let fixing = List.filter (function Progress (Maker.Fixing _) -> true | _ -> false) observed.told in
          (List.length fixing = 1 || Test.fail_reportf "%d fix rounds for findings that never moved" (List.length fixing))
          &&
          match observed.ended with
          | Ended (Ok (Made { checked; _ })) ->
              let line = Maker.checked_line (match checked with Left findings -> Left (List.map (fun (finding : Design.Critique.finding) -> { finding with summary = finding.summary ^ ", after div.cds--stack > span.cds--type-heading-01" }) findings) | other -> other) in
              (not (String.contains line '>')) && not (String.contains line '.' && List.exists (fun token -> String.starts_with ~prefix:"span." token || String.starts_with ~prefix:"div." token) (String.split_on_char ' ' line))
              || Test.fail_reportf "the line shows a selector: %s" line
          | _ -> Test.fail_report "no widget was made");
    ]
