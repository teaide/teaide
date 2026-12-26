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
              let up message =
                match Brought.Wire.Outbound.of_up secrets message with
                | Ok text -> Link.send link (text :> string)
                | Error (`Wire Brought.Wire.Outbound.Carries_credential) ->
                    say "A message up to the room carried one of your credentials; it was not sent.";
                    Lwt.return_unit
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
              let next = ref Native_session.Opening in
              let brought = ref None in
              let pending = Hashtbl.create 8 in
              let calls = ref 0 in
              let forwarded message =
                let answer, answered = Lwt.wait () in
                incr calls;
                let call = !calls in
                Hashtbl.replace pending call answered;
                let started = Unix.gettimeofday () in
                let* () = up (Mcp { call; message = Foreign (Json_rpc.to_json Versioned message) }) in
                let+ answer = answer in
                relayed
                  {
                    meth = (match message with Json_rpc.Request { method_; _ } | Notification { method_; _ } -> method_ | Answer _ | Refusal _ -> "?");
                    millis = (Unix.gettimeofday () -. started) *. 1000.;
                  };
                answer
              in
              let thought (_ : Backing.answering) turn text (agent : Model.agent) =
                let chat =
                  {
                    Model.live;
                    conversation = "brought";
                    next = !next;
                    settled = (fun place -> next := Native_session.Continuing place);
                    servers = Kept_off;
                    own = Shut;
                    tools =
                      (fun () ->
                        Lwt.map
                          (Result.map (fun hosted ->
                               let command, args = Integration.Mcp_host.relay hosted in
                               ({ Model.command; args }, fun () -> Integration.Mcp_host.closed hosted)))
                          (Integration.Mcp_host.forwarding forwarded));
                  }
                in
                let* answered =
                  Model.turn (Model.working_in agent.model ~folder:project) ~cue:(Asking { question = text }) ~chat ~limit:16000 ~system:""
                    [ { Llm.role = User; parts = [ Text text ] } ]
                in
                match answered with
                | Ok answer ->
                    let* () = up (Spent { tokens = answer.reply.usage.input + answer.reply.usage.output; cost = answer.cost }) in
                    up (Replied { turn; text = answer.reply.text })
                | Error (`Model fault) -> up (Turn_failed { turn; why = Yojson.Basic.to_string (Protocol.model_fault_to_json fault) })
              in
              let* () =
                up
                  (Offer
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
                     })
              in
              say "Linked to the room. Bring your agent from the room's page; this terminal keeps it running.";
              let rec served () =
                let* frame = Link.receive link in
                match Option.map (Derived.parsed Brought.Wire.down_of_json) frame with
                | None -> Lwt.return_ok ()
                | Some (Error (`Derived _)) -> served ()
                | Some (Ok down) -> (
                    match down with
                    | Welcome { owner; room = _ } ->
                        say ("Linked to " ^ owner ^ "'s room.");
                        served ()
                    | Bring_asked { runtime; terms } ->
                        let* () =
                          match List.assoc_opt runtime offered with
                          | None -> up (Not_brought { why = "That runtime is not set up on her device." })
                          | Some agent -> (
                              let serving =
                                match (Model.backing agent.model, terms.requests) with
                                | Key key, _ -> Ok (Backing.Others key)
                                | Plan plan, Requests_not_taken ->
                                    say (Backing.only_yours plan);
                                    Ok Its_owner
                                | Plan plan, (Requests_ask_me | Requests_allowed) -> Error (Backing.only_yours plan)
                              in
                              match serving with
                              | Error why ->
                                  say why;
                                  up (Not_brought { why })
                              | Ok serving ->
                                  let hers = skills runtime in
                                  let agent =
                                    match terms.skills with
                                    | Skills_off -> { agent with model = Model.without_skills agent.model hers }
                                    | Skills_used_not_shown | Skills_shared -> agent
                                  in
                                  brought := Some (agent, serving, `Working);
                                  say ("Bringing " ^ agent.name ^ " (" ^ agent.label ^ ") to the room.");
                                  up (Brought { runtime; model = agent.label; terms; shared = (match terms.skills with Skills_shared -> hers | Skills_used_not_shown | Skills_off -> []) }))
                        in
                        served ()
                    | Granted { agent; lane } ->
                        say ("Your agent works in " ^ lane ^ " as " ^ agent ^ ".");
                        served ()
                    | Turn { turn; text } ->
                        (match !brought with
                        | Some (agent, serving, `Working) -> Lwt.async (fun () -> thought serving turn text agent)
                        | Some (_, _, `Paused) -> Lwt.async (fun () -> up (Turn_failed { turn; why = "Her agent is paused." }))
                        | None -> Lwt.async (fun () -> up (Turn_failed { turn; why = "No agent of hers is brought." })));
                        served ()
                    | Mcp_answer { call; answer } ->
                        Option.iter (fun waiting -> Lwt.wakeup_later waiting (Option.bind answer Json_rpc.read)) (Hashtbl.find_opt pending call);
                        Hashtbl.remove pending call;
                        served ()
                    | Pause_asked state ->
                        brought := Option.map (fun (agent, serving, _) -> (agent, serving, match state with Protocol.Brought_working -> `Working | Brought_paused -> `Paused)) !brought;
                        say (match state with Brought_working -> "Your agent works again." | Brought_paused -> "Your agent is paused.");
                        served ()
                    | Take_back_asked ->
                        brought := None;
                        say "Your agent left the room.";
                        served ()
                    | Owner_asked { ask; about } ->
                        Lwt.async (fun () ->
                            let* answer = answers about in
                            up (Owner_answered { ask; answer }));
                        served ()
                    | Stopped { why } ->
                        say ("The room stopped the link: " ^ why);
                        Lwt.return_ok ())
              in
              Lwt.finalize served (fun () -> Link.close link)))
