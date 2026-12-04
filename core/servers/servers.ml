module Meter = struct
  (** One conversation: teagent's server for it, and the host's fault behind its last failed turn. *)
  type conversation = { served : Server.Model.t; fault : Protocol.model_fault option ref }

  type t = {
    model : Model.t;
    job : Job.t;
    charged : Llm.usage -> unit;
    mutable conversations : ((Model.cue * string option) * conversation) list;
  }

  let metered model job ~charged = { model; job; charged; conversations = [] }

  let unmetered ~project model =
    metered model
      (Job.root ~clock:Lwt_unix.sleep ~journal:Job.Journal.unkept (Os.only [ Os.Model ] (Os.granted project ~net:[])) Job.Quota.unlimited)
      ~charged:ignore

  let named meter name = metered (Model.named meter.model name) meter.job ~charged:meter.charged

  let turn meter ~cue ?stable ~system history =
    let opening = Option.fold ~none:"" ~some:(fun stable -> stable ^ "\n\n") stable in
    let conversation =
      match List.assoc_opt (cue, stable) meter.conversations with
      | Some conversation -> conversation
      | None ->
          let fault = ref None in
          let conversation =
            {
              fault;
              served =
                Server.Model.served ~longest:Model.longest (fun ~system ~limit messages ->
                    Lwt.map
                      (Result.map_error (fun (`Model problem) ->
                           fault := Some problem;
                           `Llm (Llm.Transport "model")))
                      (Model.turn meter.model ~cue ?stable ~limit
                         ~system:(String.sub system (String.length opening) (String.length system - String.length opening))
                         messages));
            }
          in
          meter.conversations <- ((cue, stable), conversation) :: meter.conversations;
          conversation
    in
    conversation.fault := None;
    Lwt.map
      (function
        | Ok (reply : Llm.reply) ->
            meter.charged reply.usage;
            Ok reply
        | Error (`Killed reason) -> Error (`Killed reason)
        | Error (`Llm problem) ->
            Error (`Model (Option.value !(conversation.fault) ~default:(Protocol.Request_failed { report = Llm.explained problem }))))
      (Server.Model.turn conversation.served meter.job ~system:(opening ^ system) history)
end

module Turn = struct
  type said = Said of Llm.message [@@unboxed]

  let person text = Said { Llm.role = User; text }
  let model text = Said { Llm.role = Assistant; text }

  type usage = Usage of Llm.usage [@@unboxed]

  let none = Usage Llm.unused
  let plus (Usage one) (Usage other) = Usage (Llm.added one other)

  type reply = { text : string; usage : usage }

  let asked meter ~cue ?stable ~system history =
    Lwt.map
      (Result.map (fun (reply : Llm.reply) -> { text = reply.text; usage = Usage reply.usage }))
      (Meter.turn meter ~cue ?stable ~system (List.map (fun (Said message) -> message) history))

  let authored { text; usage = Usage usage } = { Llm.text; usage }
end

module Root = struct
  let granted folder =
    let rec made folder =
      match Sys.is_directory folder with
      | true -> Ok ()
      | false -> Error (`Root (folder ^ " is not a folder"))
      | exception Sys_error _ ->
          Result.bind (made (Filename.dirname folder)) (fun () ->
              match Sys.mkdir folder 0o755 with
              | () -> Ok ()
              | exception Sys_error report -> (
                  match Sys.is_directory folder with true -> Ok () | false | (exception Sys_error _) -> Error (`Root report)))
    in
    Result.map (fun () -> Os.only [ Os.Read; Write ] (Os.granted folder ~net:[])) (made folder)
end
