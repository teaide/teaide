open Lwt.Syntax

type author = { name : string; email : string }
type answers = Brought.Wire.about -> Brought.Wire.answer Lwt.t
type relayed = { meth : string; millis : float }
type error = Unreadable_link of string | Unreachable of string | Refused of string

let describe = function
  | Unreadable_link link -> "not an invite link of TeaIDE: " ^ link
  | Unreachable report -> "the room's TeaIDE is not reachable: " ^ report
  | Refused report -> "the room's TeaIDE refused the link: " ^ report

let run ~project ~author ~answers ~say ~relayed link =
  let parsed =
    match String.index_opt link '?' with
    | None -> None
    | Some at ->
        let base = String.sub link 0 at and query = String.sub link (at + 1) (String.length link - at - 1) in
        let base = if String.ends_with ~suffix:"/" base then String.sub base 0 (String.length base - 1) else base in
        Option.bind (Cloud_wire.Origin.of_string base) (fun origin ->
            Option.bind
              (List.find_map (fun pair -> match String.split_on_char '=' pair with [ "token"; token ] -> Some token | _ -> None) (String.split_on_char '&' query))
              (fun token -> Option.map (fun code -> (origin, code)) (Result.to_option (Team.Invite.Code.of_string token))))
  in
  match parsed with
  | None -> Lwt.return_error (`Guest (Unreadable_link link))
  | Some (origin, code) -> (
      let* socket = Cloud.Socket.connect origin ~path:"/room/link" ~authorization:"TeaIDE-Link" in
      match socket with
      | Error (`Socket (Cloud.Socket.Unreachable report)) -> Lwt.return_error (`Guest (Unreachable report))
      | Error (`Socket (Refused { status; body })) -> Lwt.return_error (`Guest (Refused (Printf.sprintf "%d %s" (Status.code status) body)))
      | Ok socket -> (
          let invite, key = Team.Invite.link_key code in
          let carrier = { Cloud.Tunnel.send = Cloud.Socket.send socket; receive = (fun () -> Cloud.Socket.receive socket); close = (fun () -> Cloud.Socket.close socket) } in
          let* opened = Link.opened ~invite ~key carrier in
          match opened with
          | Error (`Link error) -> Lwt.return_error (`Guest (Refused (Link.describe error)))
          | Ok link ->
              let secrets =
                let home = Option.value ~default:"" (Sys.getenv_opt "HOME") in
                let rec leaves = function
                  | `String text -> [ text ]
                  | `List items -> List.concat_map leaves items
                  | value -> Option.fold ~none:[] ~some:(List.concat_map (fun (_, child) -> leaves child)) (Derived.Object.fields value)
                in
                Brought.Wire.Secrets.of_list
                  (List.filter_map Sys.getenv_opt [ "OPENAI_API_KEY"; "ANTHROPIC_API_KEY"; "CODEX_API_KEY"; "CLAUDE_CODE_OAUTH_TOKEN" ]
                  @ List.concat_map
                      (fun file -> try leaves (Yojson.Safe.from_file file) with Sys_error _ | Yojson.Json_error _ -> [])
                      [
                        Filename.concat (Option.value ~default:(Filename.concat home ".codex") (Sys.getenv_opt "CODEX_HOME")) "auth.json";
                        List.fold_left Filename.concat home [ ".claude"; ".credentials.json" ];
                      ])
              in
              let offered =
                List.filter_map
                  (fun (agent : Model.agent) ->
                    Option.map
                      (fun runtime -> ((match runtime with Native_session.Codex -> Protocol.Runtime_codex | Claude_code -> Runtime_claude_code), agent))
                      (Model.runtime agent.model))
                  (Model.agents ~project)
              in
              let codex_home = Option.value ~default:(Filename.concat (Option.value ~default:"" (Sys.getenv_opt "HOME")) ".codex") (Sys.getenv_opt "CODEX_HOME") in
              let skills runtime =
                let named folder =
                  match Sys.readdir folder with
                  | exception Sys_error _ -> []
                  | entries ->
                      List.filter
                        (fun entry -> (not (String.starts_with ~prefix:"." entry)) && Sys.file_exists (List.fold_left Filename.concat folder [ entry; "SKILL.md" ]))
                        (List.sort compare (Array.to_list entries))
                in
                let home = Option.value ~default:"" (Sys.getenv_opt "HOME") in
                List.sort_uniq compare
                  (List.concat_map named
                     (match runtime with
                     | Protocol.Runtime_codex ->
                         [ Filename.concat codex_home "skills"; List.fold_left Filename.concat project [ ".codex"; "skills" ]; List.fold_left Filename.concat project [ ".agents"; "skills" ] ]
                     | Runtime_claude_code -> [ List.fold_left Filename.concat home [ ".claude"; "skills" ]; List.fold_left Filename.concat project [ ".claude"; "skills" ] ]))
              in
              let instructions =
                List.filter (fun file -> Sys.file_exists (Filename.concat project file) || Sys.file_exists (Filename.concat codex_home file)) [ "AGENTS.md" ]
              in
              let live = Runtimes.Live.create ~idle:600. in
              let relays : (string, Json_rpc.t -> Json_rpc.t option Lwt.t) Hashtbl.t = Hashtbl.create 2 in
              let places : (string, Native_session.place) Hashtbl.t = Hashtbl.create 2 in
              let think (agent : Model.agent) (turn : Serving.turn) =
                let forwarded message =
                  let started = Unix.gettimeofday () in
                  let+ answer = turn.relay message in
                  relayed
                    {
                      meth = (match message with Json_rpc.Request { method_; _ } | Notification { method_; _ } -> method_ | Answer _ | Refusal _ -> "?");
                      millis = (Unix.gettimeofday () -. started) *. 1000.;
                    };
                  answer
                in
                let chat =
                  {
                    Model.live;
                    conversation = "brought/" ^ turn.lane;
                    next = Option.fold ~none:Native_session.Opening ~some:(fun place -> Native_session.Continuing place) (Hashtbl.find_opt places turn.lane);
                    settled = Hashtbl.replace places turn.lane;
                    servers = Kept_off;
                    own = Shut;
                    tools =
                      (fun () ->
                        Lwt.map
                          (Result.map (fun hosted ->
                               let command, args = Integration.Mcp_host.relay hosted in
                               ({ Model.command; args }, fun () -> Integration.Mcp_host.closed hosted)))
                          (Integration.Mcp_host.forwarding (fun message -> Option.fold ~none:Lwt.return_none ~some:(fun relay -> relay message) (Hashtbl.find_opt relays turn.lane))));
                  }
                in
                Hashtbl.replace relays turn.lane forwarded;
                Fun.flip Lwt.finalize (fun () ->
                    Hashtbl.remove relays turn.lane;
                    Lwt.return_unit)
                @@ fun () ->
                Lwt.map
                  (function
                    | Ok (answer : Model.answer) ->
                        Ok { Serving.reply = answer.reply.text; tokens = answer.reply.usage.input + answer.reply.usage.output; cost = answer.cost }
                    | Error (`Model fault) -> Error (Yojson.Basic.to_string (Protocol.model_fault_to_json fault)))
                  (Model.turn (Model.working_in agent.model ~folder:project) ~cue:(Asking { question = turn.text }) ~chat ~limit:16000 ~system:""
                     [ { Llm.role = User; parts = [ Text turn.text ] } ])
              in
              let device =
                {
                  Serving.offer =
                    Offer
                     {
                       device = Unix.gethostname ();
                       author = author.name;
                       email = author.email;
                       offers =
                         List.map
                           (fun (runtime, (agent : Model.agent)) ->
                             {
                               Protocol.runtime;
                               backing =
                                 (match Model.backing agent.model with
                                 | Plan Claude -> Backing_claude_plan
                                 | Plan Chatgpt -> Backing_chatgpt_plan
                                 | Plan Program -> Backing_program_plan
                                 | Key _ -> Backing_api_key);
                               skills = skills runtime;
                               instructions = (match instructions with [] -> None | files -> Some files);
                             })
                           offered;
                     };
                  secrets;
                  agent =
                    (fun runtime (terms : Protocol.brought_terms) ->
                      Option.map
                        (fun (agent : Model.agent) ->
                          let skills = skills runtime in
                          let answering =
                            match terms.skills with
                            | Skills_off -> { agent with model = Model.without_skills agent.model skills }
                            | Skills_used_not_shown | Skills_shared -> agent
                          in
                          { Serving.name = agent.name; label = agent.label; skills; backing = Model.backing agent.model; think = think answering })
                        (List.assoc_opt runtime offered));
                  answers;
                  say;
                }
              in
              Lwt.map Result.ok (Lwt.finalize (fun () -> Serving.served device link) Runtimes.Wire.end_all)))
