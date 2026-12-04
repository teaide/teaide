module Journal = struct
  type t = Goal of Protocol.goal_id | Question of Protocol.question_id | Review of Protocol.shot_id

  let recorded path =
    match In_channel.with_open_bin path In_channel.input_lines with
    | exception Sys_error _ -> []
    | lines ->
        List.filter_map
          (fun line ->
            match Yojson.Safe.from_string line with
            | exception Yojson.Json_error _ -> None
            | json -> Result.to_option (Driver.event_of_json json))
          lines

  let opened ~project subject =
    let folder, key =
      match subject with
      | Goal (Goal_id key) -> ("goals", key)
      | Question (Question_id key) -> ("questions", key)
      | Review (Shot_id key) -> ("reviews", key)
    in
    Option.fold
      ~none:
        (Job.Journal.kept (fun event ->
             let log = List.fold_left Filename.concat project [ ".teaide"; "log" ] in
             List.iter
               (fun directory -> match Sys.mkdir directory 0o755 with () -> () | exception Sys_error _ -> ())
               [ log; Filename.concat log folder ];
             (match
                Out_channel.with_open_gen [ Open_wronly; Open_append; Open_creat; Open_text ] 0o644
                  (List.fold_left Filename.concat log [ folder; key ^ ".jsonl" ])
                  (fun channel -> Out_channel.output_string channel (Yojson.Safe.to_string (Driver.event_to_json event) ^ "\n"))
              with
             | () -> ()
             | exception Sys_error _ -> ());
             Lwt.return_unit))
      ~some:(fun replayed -> Job.Journal.replayed (recorded (Filename.concat replayed (key ^ ".jsonl"))))
      (Option.bind (Sys.getenv_opt "TEAIDE_REPLAY_GOALS") (function "" -> None | replayed -> Some replayed))
end

let confined ~opened os =
  Os.withholding
    [
      {
        Tools.path = Result.get_ok (Tools.Path.of_string ".teaide");
        except = List.filter_map (fun path -> Result.to_option (Tools.Path.of_string path)) ([ "rules"; "threads"; "workspace"; "brief.md" ] @ opened);
      };
    ]
    os

let granted ~project ~apis ~untrusted = Os.untrusting untrusted (confined ~opened:[] (Os.granted project ~net:[] ~apis))

module Meter = struct
  type heard = Began | Streamed of Streaming.Event.t | Over
  type spent = { usage : Llm.usage; counted : Model.counted; thinking : string; seconds : float; cue : Model.cue; model : string }

  (** One conversation: teagent's server for it, the host's fault behind its last failed turn, and the answer of its
      last turn the model gave. *)
  type conversation = { served : Server.Model.t; fault : Protocol.model_fault option ref; answer : Model.answer option ref }

  type t = {
    model : Model.t;
    job : Job.t;
    charged : spent -> unit;
    heard : heard -> unit;
    mutable conversations : ((Model.cue * string option) * conversation) list;
  }

  let metered model job ~charged ~heard = { model; job; charged; heard; conversations = [] }

  let quota ~tokens =
    Result.value ~default:Job.Quota.unlimited (Job.Quota.of_limits ~steps:max_int ~tokens:(max 0 tokens) ~seconds:max_int ~shells:max_int)

  let bounded ~project ~journal ~tokens model =
    metered model (Job.root ~clock:Lwt_unix.sleep ~journal (Os.only [ Os.Model ] (granted ~project ~apis:[] ~untrusted:[])) (quota ~tokens)) ~charged:ignore ~heard:ignore

  let named meter name = metered (Model.named meter.model name) meter.job ~charged:meter.charged ~heard:meter.heard

  let turn meter ~cue ?stable ~system history =
    let opening = Option.fold ~none:"" ~some:(fun stable -> stable ^ "\n\n") stable in
    let conversation =
      match List.assoc_opt (cue, stable) meter.conversations with
      | Some conversation -> conversation
      | None ->
          let fault = ref None and answer = ref None in
          let conversation =
            {
              fault;
              answer;
              served =
                Server.Model.served ~longest:Model.longest (fun ~system ~limit messages ->
                    Lwt.map
                      (function
                        | Ok (answered : Model.answer) ->
                            answer := Some answered;
                            Ok answered.reply
                        | Error (`Model problem) ->
                            fault := Some problem;
                            Error (`Llm (Llm.Transport "model")))
                      (Model.turn meter.model ~cue ?stable
                         ~heard:(fun event -> meter.heard (Streamed event))
                         ~limit
                         ~system:(String.sub system (String.length opening) (String.length system - String.length opening))
                         messages));
            }
          in
          meter.conversations <- ((cue, stable), conversation) :: meter.conversations;
          conversation
    in
    conversation.fault := None;
    conversation.answer := None;
    let began = Unix.gettimeofday () in
    meter.heard Began;
    Lwt.finalize
      (fun () ->
        Lwt.map
          (function
            | Ok (reply : Llm.reply) ->
                let counted, thinking =
                  Option.fold ~none:(Model.Reported, "") ~some:(fun (answer : Model.answer) -> (answer.counted, answer.thinking)) !(conversation.answer)
                in
                (match Lwt.state (Job.ended meter.job) with
                | Sleep -> meter.charged { usage = reply.usage; counted; thinking; seconds = Unix.gettimeofday () -. began; cue; model = Model.chosen meter.model }
                | Return _ | Fail _ -> ());
                Ok reply
            | Error (`Killed reason) -> Error (`Killed reason)
            | Error (`Exhausted counted) -> Error (`Killed (Job.explained (Exhausted counted)))
            | Error (`Llm problem) ->
                Error (`Model (Option.value !(conversation.fault) ~default:(Protocol.Request_failed { report = Llm.explained problem }))))
          (Server.Model.turn conversation.served meter.job ~system:(opening ^ system) history))
      (fun () ->
        meter.heard Over;
        Lwt.return_unit)
end

module Turn = struct
  type said = Said of Llm.message [@@unboxed]

  let person text = Said { Llm.role = User; parts = [ Text text ] }
  let model text = Said { Llm.role = Assistant; parts = [ Text text ] }

  let asked meter ~cue ?stable ~system history =
    Lwt.map
      (Result.map (fun (reply : Llm.reply) -> reply.text))
      (Meter.turn meter ~cue ?stable ~system (List.map (fun (Said message) -> message) history))
end

module Root = struct
  type t = Inside of string list | Outside of string

  let placed ~project folder =
    let under = Filename.concat project "" in
    match String.starts_with ~prefix:under folder with
    | true ->
        Inside (List.filter (fun name -> name <> "") (String.split_on_char '/' (String.sub folder (String.length under) (String.length folder - String.length under))))
    | false -> Outside folder

  let directory ~project = function Inside names -> List.fold_left Filename.concat project names | Outside folder -> folder

  let granted ~project folder =
    let os =
      confined
        ~opened:(match folder with Inside (".teaide" :: (_ :: _ as names)) -> [ String.concat "/" names ] | Inside _ | Outside _ -> [])
        (Os.granted project ~net:[])
    in
    Result.map_error
      (fun report -> `Root report)
      (Result.bind
         (match folder with
         | Inside names ->
             Result.map
               (fun path -> (os, path))
               (Result.map_error
                  (fun (`Tools (Tools.Not_found report | Denied report | Conflict report)) -> "not a folder of the project: " ^ report)
                  (Tools.Path.of_string (String.concat "/" names)))
         | Outside directory -> Os.binding "layer" directory os)
         (fun (os, path) ->
           Result.map
             (fun os -> (Os.only [ Os.Run ] os, path))
             (Os.granting [ ("layer", Kernel.Handle.granted (Under path) [ Read; Write ]) ] os)))
end
