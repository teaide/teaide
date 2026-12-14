type answer = Ran | Transcript | Typed of Project_command.call
type order = { command : string; seconds : int; answer : answer }
type t = Contained of order | Task of { name : string; seconds : int } | Typed of Project_command.call | Refused of string | Passed

let of_bound ~project (bound : Integration.Hub.bound) =
  let field key = match bound.arguments with `Assoc fields -> List.assoc_opt key fields | _ -> None in
  let text key = Option.bind (field key) (function `String text when String.trim text <> "" -> Some text | _ -> None) in
  let seconds = max 1 (min 3600 (Option.value ~default:60 (Option.bind (field "timeout") (function `Int seconds -> Some seconds | _ -> None)))) in
  let ordered answer = Option.fold ~none:(Refused "the command is empty") ~some:(fun command -> Contained { command; seconds; answer }) (text "command") in
  match (bound.integration, bound.tool) with
  | "terminal", "run_command" -> ordered Ran
  | "terminal", "pty_run" -> ordered Transcript
  | "terminal", "run_task" -> Option.fold ~none:(Refused "no task is named") ~some:(fun name -> Task { name; seconds }) (text "name")
  | "terminal", ("start_process" | "restart_process" | "pty_open" | "pty_write") ->
      Refused
        "a widget cannot start a long-lived process or type into a terminal: TeaIDE contains one-shot commands only \
         (run_command), so start it from the Terminal yourself"
  | "commands", tool -> (
      match Project_command.declared ~project with
      | Error why -> Refused why
      | Ok declared ->
          Option.fold ~none:(Refused ("the project declares no command " ^ tool))
            ~some:(fun command -> Result.fold ~ok:(fun call -> Typed call) ~error:(fun why -> Refused why) (Project_command.called command bound.arguments))
            (List.find_opt (fun command -> (Project_command.tool command).name = tool) declared))
  | _ -> Passed

let run log ~session ~widget ~project reach order =
  Lwt.map
    (fun (ran : Contained.t) ->
      let paths = List.map (fun (change : Tools.change) -> (change.path :> string)) ran.written in
      let listed = `List (List.map (fun path -> `String path) paths) in
      let fate, note =
        match ((reach : Protocol.call_reach), paths) with
        | _, [] -> ([], "")
        | Call_reads, _ -> ([ ("dropped", listed) ], "\n[TeaIDE] This command only reads, so what it wrote stayed in its sealed copy: " ^ String.concat ", " paths)
        | Call_changes, _ ->
            let (Protocol.Widget_id name) = widget and from = Log.last log in
            let diff = Protocol.Diff_id (Printf.sprintf "w%d" (from + 1)) and staging = Staging.of_changes ran.written in
            let first =
              match order.answer with
              | Typed call -> Project_command.name (Project_command.command call)
              | Ran | Transcript -> List.hd (String.split_on_char '\n' (String.trim order.command))
            in
            ignore
              (Log.append log ~session
                 (Diff_staged
                    {
                      diff;
                      author = By_widget widget;
                      claim = name ^ " ran " ^ (match String.length first > 80 with true -> String.sub first 0 77 ^ "…" | false -> first);
                      hunks = staging.hunks;
                      unshown = (match staging.unshown with [] -> None | unshown -> Some unshown);
                    }));
            Lwt.async (fun () ->
                Lwt.bind
                  (Log.awaited log ~from (function
                    | Diff_accepted { diff = settled } when settled = diff -> Some `Accepted
                    | (Diff_rejected { diff = settled } | Diff_returned { diff = settled; _ }) when settled = diff -> Some `Settled
                    | _ -> None))
                  (function
                    | `Settled -> Lwt.return_unit
                    | `Accepted ->
                        Lwt.map
                          (function
                            | Ok () -> ()
                            | Error _ -> Telemetry.Log.write Error "widget.diff_unapplied" [ ("teaide.widget", `String name); ("teaide.diff", `String (let (Protocol.Diff_id key) = diff in key)) ])
                          (Tools.commit (Contained.workspace ~project) ran.written)));
            let (Protocol.Diff_id key) = diff in
            ([ ("staged", `Assoc [ ("diff", `String key); ("files", listed) ]) ], "\n[TeaIDE] Its changes to " ^ String.concat ", " paths ^ " wait for your review as diff " ^ key ^ ".")
      in
      let code, timed = match ran.ending with Stopped seconds -> (124, `Assoc [ ("seconds", `Int seconds) ]) | Exited code -> (code, `Null) in
      let told =
        match order.answer with
        | Ran ->
            [
              ("exitCode", `Int code);
              ("output", `String (ran.output ^ note));
              ("durationMs", `Int ran.duration_ms);
              ("timedOut", timed);
              ( "truncated",
                match ran.printed > String.length ran.output with
                | true -> `Assoc [ ("shownBytes", `Int (String.length ran.output)); ("totalBytes", `Int ran.printed) ]
                | false -> `Null );
            ]
        | Transcript -> [ ("exitCode", `Int code); ("transcript", `String (ran.output ^ note)); ("durationMs", `Int ran.duration_ms); ("timedOut", timed) ]
        | Typed call ->
            Yojson.Safe.Util.to_assoc
              (Project_command.answer_to_json (Project_command.answered call ~output:ran.output ~ending:ran.ending ~duration_ms:ran.duration_ms) :> Yojson.Safe.t)
      in
      Ok (Value.V_json (`Assoc (told @ fate))))
    (Contained.run ~project ~seconds:order.seconds order.command)
