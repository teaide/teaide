(* A chat with a live Claude Code over a real project folder, for the properties of its turns. *)
let program =
  {|#!/bin/sh
case "$1" in --version) echo '1.0.0 (Claude Code)'; exit 0;; esac
session=fresh model=default
while [ $# -gt 0 ]; do case "$1" in --session-id|--resume) session=$2;; --model) model=$2;; esac; shift; done
say() { printf '%s\n' "$1"; }
while IFS= read -r given; do
  case "$given" in
  *mcp_status*) id=${given#*\"request_id\":\"}; say '{"type":"control_response","response":{"subtype":"success","request_id":"'"${id%%\"*}"'","response":{"mcpServers":[]}}}'; continue ;;
  *initialize*) id=${given#*\"request_id\":\"}; say '{"type":"control_response","response":{"subtype":"success","request_id":"'"${id%%\"*}"'","response":{"models":[{"value":"m-one","displayName":"One"},{"value":"m-two","displayName":"Two"},{"value":"m-three","displayName":"Three"}]}}}'; continue ;;
  *does=*) ;;
  *) continue ;;
  esac
  word=${given##*word=}; word=${word%%;*}
  does=${given##*does=}; does=${does%%;*}
  after=${given##*after=}; after=${after%%;*}
  printf '%s\n' "$word" >> heard
  printf '%s %s\n' "$word" "$model" >> heard_on
  say '{"type":"user","isReplay":true,"session_id":"'"$session"'","uuid":"u'"$word"'"}'
  sleep "$after"
  case "$does" in
  dies) exit 3 ;;
  never) cat > /dev/null; exit 0 ;;
  esac
  say '{"type":"assistant","uuid":"a'"$word"'","session_id":"'"$session"'","message":{"model":"m","content":[{"type":"text","text":"Did '"$word"'."}]}}'
  say '{"type":"result","subtype":"success","is_error":false,"session_id":"'"$session"'","total_cost_usd":0,"result":"Did '"$word"'.","usage":{"input_tokens":1,"output_tokens":1}}'
done
|}


let session = Protocol.Session_id "s"
let by : Protocol.steerer = { person = "p1"; name = "Ada" }

(** One run of TeaIDE's core over a project's folder: its log, its chats and what sends their queue. *)
type t = { log : Log.t; hub : Integration.Hub.t; agents : Agents.t; converse : Converse.t; author : Chat.Author.t; deliveries : Converse.Deliveries.t }

let settled =
  lazy
    (let home = Filename.temp_dir "tt" "" in
     let place name =
       let folder = Filename.concat home name in
       Unix.mkdir folder 0o755;
       folder
     in
     let bin = place "bin" in
     List.iter
       (fun (name, program) -> Out_channel.with_open_gen [ Open_wronly; Open_creat ] 0o755 (Filename.concat bin name) (fun channel -> Out_channel.output_string channel program))
       [ ("claude", program); ("codex", "#!/bin/sh\nexit 1\n") ];
     List.iter
       (fun (name, value) -> Unix.putenv name value)
       [ ("HOME", home); ("TEAIDE_HOME", place "t"); ("TEAIDE_CONFIG", place "c"); ("PATH", Printf.sprintf "%s:%s" bin (Sys.getenv "PATH")) ])

let project () =
  Lazy.force settled;
  let dir = Pbt.temp_dir "teaide-pbt-turns" in
  List.iter (fun folder -> Unix.mkdir (Filename.concat dir folder) 0o755) [ ".teaide"; "data"; "config"; "general" ];
  Out_channel.with_open_bin (List.fold_left Filename.concat dir [ ".teaide"; "model.json" ]) (fun channel -> Out_channel.output_string channel {|{"provider": "claude"}|});
  if Sys.command (Printf.sprintf "cd %s && git init -q && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m start" (Filename.quote dir)) <> 0 then failwith "git";
  Result.iter_error (fun _ -> failwith "trust") (Trust.grant ~project:dir);
  Out_channel.with_open_bin (Filename.concat dir "heard") ignore;
  dir

let started dir =
  let log = Result.get_ok (Log.open_ ~dir) in
  let hub = Integration.Hub.start ~project:dir ~path:[] in
  let skills = Skills.Catalog.roots ~built_in:dir ~config:dir ~project:dir in
  let core = Servers.Core.started ~widest:(Agents.widest ~project:dir hub) in
  let studio = Studio.create log ~session ~project:dir ~core ~data:dir ~shell:(fst (Lwt.wait ())) in
  let agents =
    Agents.create log ~session ~project:dir ~toolchain:(Toolchain.inherited ()) ~hub ~skills ~studio ~core
      ~sight:(fun _ -> Lwt.return_none)
      ~outlines:(fun () -> [])
      ~thoughts:(Widgets.Thoughts.create ()) ~person:dir ~arranged:(fst (Lwt.wait ()))
      ~machines:(Machines.Registry.create log ~session ~project:"." ~socket:None (Servers.Core.mounts core))
  in
  let within = Filename.concat dir in
  let converse =
    Result.get_ok
      (Converse.create log ~session ~project:dir ~machine:{ data = within "data"; config = within "config"; general = within "general"; registered = (fun () -> []) } ~agents ~hub)
  in
  let author = Converse.person converse (Person_id "p1") ~name:"Ada" ~colour:"purple" in
  let deliveries =
    Converse.Deliveries.create log ~session ~state:(Converse.chat_state converse) ~send:(fun item delivery ->
        match item.chat with
        | Goal_session _ -> Lwt.return (Protocol.Problem { problem = Correction_refused { report = "no thread" } })
        | Thread_session { conversation } ->
            Lwt.map
              (Result.fold ~ok:(fun (_ : Converse.sent) -> Protocol.Chat_opened { session = item.chat }) ~error:(fun problem -> Protocol.Problem { problem }))
              (Converse.sent converse ~author ~by ~attachments:[] ~context:`Null ~delivery:(Some delivery) conversation item.text))
  in
  { log; hub; agents; converse; author; deliveries }
