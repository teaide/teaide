open Jsonkit.Primitives

type answer = Ran | Transcript | Typed of Project_command.call
type order = { command : string; seconds : int; answer : answer }
type t = Contained of order | Task of { name : string; seconds : int } | Typed of Project_command.call | Refused of string | Passed

(** What the terminal's tools are given, each read only when it has its type. *)
module Given = struct
  open Derived.Lenient

  type t = { command : string option; [@option] [@drop_default] name : string option; [@option] [@drop_default] timeout : int option [@option] [@drop_default] }
  [@@deriving of_json]
end

(** A command's answer to a widget, as the terminal's tools write it. *)
module Told = struct
  type staged = { diff : string; files : string list } [@@deriving to_json]

  (** What became of the files a command wrote. *)
  type fate = { dropped : string list option; [@option] [@drop_default] staged : staged option [@option] [@drop_default] } [@@deriving to_json]

  type timed = { seconds : int } [@@deriving to_json]
  type truncated = { shown_bytes : int; [@key "shownBytes"] total_bytes : int [@key "totalBytes"] } [@@deriving to_json]

  type ran = {
    exit_code : int; [@key "exitCode"]
    output : string;
    duration_ms : int; [@key "durationMs"]
    timed_out : timed option; [@key "timedOut"] [@option]
    truncated : truncated option; [@option]
  }
  [@@deriving to_json]

  type transcript = { exit_code : int; [@key "exitCode"] transcript : string; duration_ms : int; [@key "durationMs"] timed_out : timed option [@key "timedOut"] [@option] }
  [@@deriving to_json]
end

let of_bound ~project (bound : Integration.Hub.bound) =
  let given = Result.value ~default:{ Given.command = None; name = None; timeout = None } (Derived.read Given.of_json bound.arguments) in
  let text given = Option.bind given (fun text -> if String.trim text <> "" then Some text else None) in
  let seconds = max 1 (min 3600 (Option.value ~default:60 given.timeout)) in
  let ordered answer = Option.fold ~none:(Refused "the command is empty") ~some:(fun command -> Contained { command; seconds; answer }) (text given.command) in
  match (bound.integration, bound.tool) with
  | "terminal", "run_command" -> ordered Ran
  | "terminal", "pty_run" -> ordered Transcript
  | "terminal", "run_task" -> Option.fold ~none:(Refused "no task is named") ~some:(fun name -> Task { name; seconds }) (text given.name)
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
      let fate, note =
        match ((reach : Protocol.call_reach), paths) with
        | _, [] -> (({ dropped = None; staged = None } : Told.fate), "")
        | Call_reads, _ -> ({ dropped = Some paths; staged = None }, "\n[TeaIDE] This command only reads, so what it wrote stayed in its sealed copy: " ^ String.concat ", " paths)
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
            ({ dropped = None; staged = Some { diff = key; files = paths } }, "\n[TeaIDE] Its changes to " ^ String.concat ", " paths ^ " wait for your review as diff " ^ key ^ ".")
      in
      let code, timed_out = match ran.ending with Stopped seconds -> (124, Some ({ seconds } : Told.timed)) | Exited code -> (code, None) in
      let told : Yojson.Basic.t =
        match order.answer with
        | Ran ->
            Told.ran_to_json
              {
                exit_code = code;
                output = ran.output ^ note;
                duration_ms = ran.duration_ms;
                timed_out;
                truncated =
                  (match ran.printed > String.length ran.output with
                  | true -> Some { shown_bytes = String.length ran.output; total_bytes = ran.printed }
                  | false -> None);
              }
        | Transcript -> Told.transcript_to_json { exit_code = code; transcript = ran.output ^ note; duration_ms = ran.duration_ms; timed_out }
        | Typed call -> Project_command.answer_to_json (Project_command.answered call ~output:ran.output ~ending:ran.ending ~duration_ms:ran.duration_ms)
      in
      Ok (Value.V_json (Derived.merged ~own:[ "dropped"; "staged" ] (Told.fate_to_json fate) (told :> Yojson.Safe.t))))
    (Contained.run ~project ~seconds:order.seconds order.command)
