type t =
  | Command of { command : string; args : string list }  (** A program that reads the prompt on stdin and prints the answer. *)
  | Anthropic of { model : string; key : string }  (** The Claude Messages API. *)

let read ~project =
  let file = List.fold_left Filename.concat project [ ".teaide"; "model.json" ] in
  match Yojson.Safe.from_file file with
  | exception Sys_error _ -> Error (`Model (Protocol.Setup_missing { path = file }))
  | exception Yojson.Json_error report -> Error (`Model (Protocol.Setup_unreadable { report }))
  | json -> (
      let open Yojson.Safe.Util in
      let text key = to_string_option (member key json) in
      match text "provider" with
      | Some "command" ->
          Option.to_result ~none:(`Model Protocol.Command_missing)
            (Option.map
               (fun command -> Command { command; args = List.filter_map to_string_option (Option.value ~default:[] (to_option to_list (member "args" json))) })
               (text "command"))
      | Some "anthropic" ->
          Option.to_result ~none:(`Model (Protocol.Key_missing { variable = "ANTHROPIC_API_KEY" }))
            (Option.map
               (fun key -> Anthropic { model = Option.value ~default:"claude-opus-5-5" (text "model"); key })
               (Option.bind (Sys.getenv_opt "ANTHROPIC_API_KEY") (fun key -> if key = "" then None else Some key)))
      | Some provider -> Error (`Model (Protocol.Provider_unknown { provider }))
      | None -> Error (`Model Protocol.Provider_missing))

let name = function
  | Command { command; args } -> String.concat " " (command :: args)
  | Anthropic { model; _ } -> model

let answer t ~system prompt =
  Telemetry.Span.lwt Entry "model.answer" [ ("teaide.model", `String (name t)) ] @@ fun span ->
  Lwt.map
    (Telemetry.Span.outcome span (function
      | `Model (fault : Protocol.model_fault) -> (
          match fault with
          | Command_exited { command; code } -> Printf.sprintf "command_exited %s %d" command code
          | Command_killed { command; signal } -> Printf.sprintf "command_killed %s %d" command signal
          | Request_failed { report } -> "request_failed " ^ report
          | Answer_garbled { report } -> "answer_garbled " ^ report
          | Api_refused { code; message } -> "api_refused " ^ code ^ " " ^ message)
      | _ -> ""))
  @@
  match t with
  | Command { command; args } ->
      let process = Lwt_process.open_process (command, Array.of_list (command :: args)) in
      Lwt.bind (Lwt_io.write process#stdin (system ^ "\n\n" ^ prompt)) (fun () ->
          Lwt.bind (Lwt_io.close process#stdin) (fun () ->
              Lwt.bind (Lwt_io.read process#stdout) (fun output ->
                  Lwt.map
                    (function
                      | Unix.WEXITED 0 -> Ok output
                      | Unix.WEXITED code -> Error (`Model (Protocol.Command_exited { command; code }))
                      | Unix.WSIGNALED signal | Unix.WSTOPPED signal ->
                          Error (`Model (Protocol.Command_killed { command; signal })))
                    process#close)))
  | Anthropic { model; key } ->
      Lwt_preemptive.detach
        (fun () ->
          let body = Buffer.create 16384 in
          let curl = Curl.init () in
          Fun.protect
            ~finally:(fun () -> Curl.cleanup curl)
            (fun () ->
              Curl.set_url curl "https://api.anthropic.com/v1/messages";
              Curl.set_post curl true;
              Curl.set_timeout curl 600;
              Curl.set_httpheader curl [ "content-type: application/json"; "anthropic-version: 2023-06-01"; "x-api-key: " ^ key ];
              Curl.set_postfields curl
                (Yojson.Safe.to_string
                   (`Assoc
                      [
                        ("model", `String model);
                        ("max_tokens", `Int 16000);
                        ("thinking", `Assoc [ ("type", `String "adaptive") ]);
                        ("system", `String system);
                        ("messages", `List [ `Assoc [ ("role", `String "user"); ("content", `String prompt) ] ]);
                      ]));
              Curl.set_writefunction curl (fun chunk -> Buffer.add_string body chunk; String.length chunk);
              match Curl.perform curl with
              | exception Curl.CurlException (_, _, report) -> Error (`Model (Protocol.Request_failed { report }))
              | () -> (
                  let open Yojson.Safe.Util in
                  match Yojson.Safe.from_string (Buffer.contents body) with
                  | exception Yojson.Json_error report -> Error (`Model (Protocol.Answer_garbled { report }))
                  | json -> (
                      match member "error" json with
                      | `Null ->
                          Ok
                            (String.concat ""
                               (List.filter_map
                                  (fun block -> if member "type" block = `String "text" then to_string_option (member "text" block) else None)
                                  (Option.value ~default:[] (to_option to_list (member "content" json)))))
                      | error ->
                          let text key = Option.value ~default:"" (to_string_option (member key error)) in
                          Error (`Model (Protocol.Api_refused { code = text "type"; message = text "message" }))))))
        ()
