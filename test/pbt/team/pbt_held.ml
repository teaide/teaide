open QCheck2
open Arbitrary.Act

let room key = Result.get_ok (Team.Room.of_key key)

let feed key acts =
  snd
    (List.fold_left
       (fun (reader, kept) event ->
         let reader, seen = Team.Sight.shown reader event in
         (reader, kept @ Option.to_list seen))
       (Team.Sight.Held (Team.Sight.hold (room key)), [])
       (events acts))

let only_hers =
  Test.make ~name:"a one-chat guest's feed is exactly the events of her chat (its goal, agents, diffs, asks, consents, questions) and comments on files it touched"
    ~count:(Pbt.count 500) (Gen.pair key acts) (fun (key, acts) ->
      let _, kept = held key acts in
      feed key acts = kept)

let touched_only =
  Test.make ~name:"the files she may read are exactly the files her chat's agents read, wrote or staged"
    ~count:(Pbt.count 300) (Gen.pair key acts) (fun (key, acts) ->
      let model, _ = held key acts in
      let held = Team.Sight.seen (room key) (events acts) in
      List.map Team.Sight.Touched.path (Team.Sight.files held) = model.touched
      && List.for_all (fun file -> Option.is_some (Team.Sight.touched held file) = List.mem file model.touched) files)

let elsewhere =
  Gen.list_size (Gen.int_range 0 25)
    (Gen.map
       (function
         | Questioned { question; _ } -> Questioned { question; thread = "t2" }
         | Desked _ -> Desked "Devices"
         | other -> other)
       (gen ~goals:[ "g2"; "g3" ] ~threads:[ "t2" ] ~files:[ "other/a.ml"; "other/b.ml" ] ~prefix:"x"))

let quiet_elsewhere =
  Test.make ~name:"adding chats, agents, files and comments elsewhere, anywhere in the log, never changes what she sees"
    ~count:(Pbt.count 400)
    Gen.(
      pair (oneof_list [ "goal:g1"; "thread:t1" ]) (pair acts elsewhere) >>= fun (key, (base, extra)) ->
      map
        (fun places ->
          let placed = List.combine places extra in
          let before at = List.filter_map (fun (place, act) -> if place = at then Some act else None) placed in
          (key, base, List.concat (List.mapi (fun at act -> before at @ [ act ]) base) @ before (List.length base)))
        (list_size (return (List.length extra)) (int_range 0 (List.length base))))
    (fun (key, base, mixed) ->
      let bodies acts = List.map (fun (event : Protocol.event) -> event.body) (feed key acts) in
      bodies base = bodies mixed)

let refused =
  let never =
    [
      Protocol.Input_submit { text = "new" };
      Chat_new { text = "new"; place = New_in_general; attachments = None; waiting = None; groom_with = None };
      Chat_say { text = "hi"; session = None; delivery = None; attachments = None; addressed = None; groom_with = None };
      Chat_say { text = "hi"; session = Some (Goal_session { goal = Goal_id "g3" }); delivery = None; attachments = None; addressed = None; groom_with = None };
      File_list { query = "" };
      File_save { path = "lib/syntax.ml"; base = "b"; text = "t" };
      Widget_event { widget = Widget_id "w1"; version = None; path = `Null; text = None };
      Person_invite { name = "Bo"; role = None; hours = None; scope = None; audience = None };
      Invite_revoke { invite = "i1" };
      Wifi_set { switch = Wifi_on };
      Device_pair { replaces = None };
      Integration_secret { integration = "github"; variable = "TOKEN"; value = "x" };
      Model_configure { choice = Claude_model { model = "x" }; key = None };
      Tool_call { call = "c1"; integration = "terminal"; tool = "open"; arguments = `Assoc [] };
      Tool_call { call = "c2"; integration = "agents"; tool = "chat"; arguments = `Assoc [ ("goal", `String "g3") ] };
      Tool_call { call = "c3"; integration = "agents"; tool = "start_goal"; arguments = `Assoc [ ("text", `String "x") ] };
      Comment_on_widget { widget = Widget_id "w1"; text = "x" };
      Conversation_ask { question = "q"; context = `Null };
      Layer_accept { proposal = Proposal_id "p1" };
      Trust_grant { runs = [] };
      Evidence_export { scope = Evidence_change { diff = Diff_id "d1" } };
      Chat_relay { project = "other"; command = `Null };
    ]
  in
  Test.make ~name:"a one-chat guest's commands pass only for her chat's own ids and touched files; every other command is refused as beyond the chat"
    ~count:(Pbt.count 300)
    Gen.(pair acts (list_size (int_range 1 6) (pair (oneof_list [ `Diff; `Decision; `Agent; `Consent; `Comment; `Goal; `File; `Room ]) (int_range 1 6))))
    (fun (acts, asked) ->
      let key = "goal:g1" in
      let model, _ = held key acts in
      let held = Team.Sight.seen (room key) (events acts) in
      let file n = List.nth files (n mod List.length files) in
      let tried =
        List.map
          (fun (kind, n) ->
            let n = string_of_int n in
            match kind with
            | `Diff -> (Protocol.Diff_accept { diff = Diff_id ("d" ^ n) }, List.mem ("diff:d" ^ n) model.ids)
            | `Decision -> (Decision_answer { decision = Decision_id ("q" ^ n); choice = "yes" }, List.mem ("decision:q" ^ n) model.ids)
            | `Agent -> (Agent_stop { agent = Agent_id ("a" ^ n) }, List.mem ("agent:a" ^ n) model.ids)
            | `Consent -> (Consent_answer { consent = Consent_id ("c" ^ n); grant = "once" }, List.mem ("consent:c" ^ n) model.ids)
            | `Comment -> (Comment_reply { thread = Comment_id ("m" ^ n); text = "ok" }, List.mem ("comment:m" ^ n) model.ids)
            | `Goal -> (Goal_stop { goal = Goal_id ("g" ^ n) }, "g" ^ n = "g1")
            | `File -> (File_open { path = file (int_of_string n) }, List.mem (file (int_of_string n)) model.touched)
            | `Room -> (Comment_on_file { room = "file:" ^ file (int_of_string n) ^ "@x"; anchor = "a"; head = "h"; quote = ""; text = "t" }, List.mem (file (int_of_string n)) model.touched))
          asked
      in
      List.for_all (fun (command, ours) -> Result.is_ok (Team.Asks.command held command) = ours) tried
      && List.for_all
           (fun command -> match Team.Asks.command held command with Error (Protocol.Outside_chat _) -> true | Ok _ | Error _ -> false)
           never)

let narrowed =
  Test.make ~name:"her chat list, file tree and search hold her chat and its touched files alone; widget frames, other chats' answers and the owner's uncommitted files never reach her"
    ~count:(Pbt.count 200) acts (fun acts ->
      let key = "goal:g1" in
      let model, _ = held key acts in
      let held = Team.Sight.seen (room key) (events acts) in
      let row goal : Protocol.chat_row = { session = Goal_session { goal = Goal_id goal }; title = goal; state = Chat_idle; last_model = None; place = None; filing = None; origin = None; touched = None } in
      let window = `Assoc [ ("chats", `List (List.map (fun goal -> (Protocol.chat_row_to_json (row goal) :> Yojson.Safe.t)) goals)) ] in
      let source = "mcp:agents/window?{}" in
      let tree : Protocol.chat_tree =
        {
          entries =
            { path = "lib"; name = "lib"; depth = 0; kind = Tree_folder }
            :: List.map (fun path -> { Protocol.path; name = Filename.basename path; depth = 1; kind = Tree_file }) files;
          more = 0;
        }
      in
      let kept_paths json =
        Result.fold ~error:(fun _ -> []) ~ok:(fun (tree : Protocol.chat_tree) -> List.filter_map (fun (entry : Protocol.chat_tree_entry) -> match entry.kind with Tree_file -> Some entry.path | Tree_folder -> None) tree.entries) (Protocol.chat_tree_parsed json)
      in
      (match Team.Asks.reply held ~called:(fun _ -> None) (Source_changed { source; value = window }) with
      | Some (Source_changed { value; _ }) -> (
          match Yojson.Safe.Util.member "chats" value with `List [ only ] -> Protocol.chat_row_parsed only = Ok (row "g1") | _ -> false)
      | Some _ | None -> false)
      && Team.Asks.reply held ~called:(fun _ -> None) (Display_frame { surface = Widget_id "w1"; version = 1; base = 0; edits = `Null }) = None
      && Team.Asks.reply held ~called:(fun _ -> None) (Source_changed { source = "mcp:agents/chat?{\"goal\":\"g2\"}"; value = `Null }) = None
      && Team.Asks.reply held ~called:(fun _ -> None) (Tool_answered { call = "unknown"; result = `Null }) = None
      && (let pinned number session : Protocol.page_pinned =
            let box : Protocol.browser_box = { x = 0.; y = 0.; width = 1.; height = 1. } in
            {
              pin =
                {
                  pin = number; by = { person = "gleb"; name = "Gleb" }; session; url = "http://localhost/"; target = Browser_element { node = 1 }; selector = "b"; tag = "b"; box; words = "w"; parts = [];
                  source = None; crop = "";
                };
              resolved = None;
            }
          in
          let pins = List.mapi (fun at goal -> pinned (at + 1) (Goal_session { goal = Goal_id goal })) goals in
          Team.Asks.reply held ~called:(fun _ -> None) (Browser_pinned_all { project = None; pins })
          = Some (Browser_pinned_all { project = None; pins = List.filter (fun (known : Protocol.page_pinned) -> known.pin.session = Goal_session { goal = Goal_id "g1" }) pins }))
      && kept_paths (Team.Asks.narrowed held Chat_tree (Protocol.chat_tree_to_json tree :> Yojson.Safe.t)) = List.filter (fun path -> List.mem path model.touched) files
      &&
      let change standing : Protocol.chat_change = { diff = Diff_id "d"; file = "f"; status = Change_added; before = ""; after = "mine"; standing } in
      let changes files : Protocol.chat_changes = { session = Goal_session { goal = Goal_id "g1" }; files; review = Edits_asked; pull = None } in
      let agents = List.map change [ Protocol.Change_undecided; Change_accepted; Change_discarded ] in
      Protocol.chat_changes_parsed
        (Team.Asks.narrowed held Chat_changes (Protocol.chat_changes_to_json (changes (agents @ [ change Change_uncommitted ])) :> Yojson.Safe.t))
      = Ok (changes agents))

let crew_hers =
  Test.make ~name:"the agents in Here now are the chat's model, then models its own agents ran on, once each; a guest held to it sees the same and no other chat's"
    ~count:(Pbt.count 400)
    Gen.(triple key acts (option (oneof_list models)))
    (fun (key, acts, mark) ->
      let _, kept = held key acts in
      let crew = Team.Crew.in_chat (room key) ~mark (events acts) in
      let ran = List.filter_map (fun (event : Protocol.event) -> match event.body with Budget_tick { model; _ } -> model | _ -> None) kept in
      let names = List.map (fun (agent : Team.Crew.t) -> agent.name) crew in
      crew = Team.Crew.in_chat (room key) ~mark (feed key acts)
      && List.for_all (fun (agent : Team.Crew.t) -> List.mem agent.model (Option.to_list mark @ ran)) crew
      && List.length (List.sort_uniq compare names) = List.length names
      && Option.fold ~none:true ~some:(fun mark -> Option.map (fun (agent : Team.Crew.t) -> agent.model) (List.nth_opt crew 0) = Some mark) mark)

let crew_quiet_elsewhere =
  Test.make ~name:"agents and their models in other chats, anywhere in the log, never join her chat's agents" ~count:(Pbt.count 300)
    Gen.(pair (pair (oneof_list [ "goal:g1"; "thread:t1" ]) acts) (pair elsewhere (option (oneof_list models))))
    (fun ((key, base), (extra, mark)) -> Team.Crew.in_chat (room key) ~mark (events base) = Team.Crew.in_chat (room key) ~mark (events (extra @ base @ extra)))

let made_here =
  Test.make ~name:"a widget made in her chat reaches her, its frames and her clicks too; one made in another chat never does"
    ~count:(Pbt.count 300)
    Gen.(pair acts (oneof_list [ "t1"; "t2" ]))
    (fun (acts, thread) ->
      let key = "thread:t1" in
      let made = acts @ [ Questioned { question = "uq"; thread }; Made { question = "uq"; widget = "Sketch" }; Settled "uq" ] in
      let held = Team.Sight.seen (room key) (events made) in
      let ours = thread = "t1" and sketch = Protocol.Widget_id "Sketch" in
      let reached = function Some _ -> true | None -> false in
      let passed = function Ok _ -> true | Error _ -> false in
      reached (Team.Sight.shows held sketch) = ours
      && reached (Team.Asks.reply held ~called:(fun _ -> None) (Display_frame { surface = sketch; version = 1; base = 0; edits = `Null })) = ours
      && passed (Team.Asks.command held (Widget_event { widget = sketch; version = None; path = `Null; text = None })) = ours
      && List.length (feed key (made @ [ Desked "Sketch" ])) - List.length (feed key made) = if ours then 1 else 0)

let pooled = function
  | "goal" -> Gen.oneof_list goals
  | "conversation" -> Gen.oneof_list threads
  | "diff" -> id "d"
  | "decision" -> id "q"
  | "agent" -> id "a"
  | "consent" -> id "c"
  | "comment" -> id "m"
  | "question" -> id "u"
  | _ -> Pbt.utf8

let schema = List.map Schema.message_of_command Schema.protocol.commands

let read (kind, payload) =
  Result.fold ~ok:Fun.id ~error:(fun (`Protocol _) -> Test.fail_reportf "%s %s does not read" kind (Yojson.Safe.to_string payload)) (Protocol.command_of_kind ~kind payload)

let every = Gen.map (List.map read) (Arbitrary.every ~ids:pooled schema)
let print_commands commands = String.concat "\n" (List.map (fun command -> Yojson.Safe.to_string (Protocol.command_to_json command)) commands)

let person role = Team.Member.seated { handle = Team.Handle.of_name "Gleb"; name = "Gleb"; email = "gleb@example.invalid"; team = ""; title = ""; layer = None; github = None } role

let classified =
  Test.make ~name:"every kind of command is classified for a guest held to one chat: it passes as itself, its surfaces and sources narrowed at most, or is refused as beyond the chat"
    ~count:(Pbt.count 100) ~print:(fun (key, _, commands) -> key ^ "\n" ^ print_commands commands)
    Gen.(triple key acts every)
    (fun (key, acts, commands) ->
      let held = Team.Sight.seen (room key) (events acts) in
      let within asked kept = List.for_all (fun item -> List.mem item asked) kept in
      List.for_all
        (fun (command : Protocol.command) ->
          List.mem (Team.Right.needed command) Team.Right.all
          &&
          match (command, Team.Asks.command held command) with
          | Display_attach { surfaces = asked }, Ok (Display_attach { surfaces = kept }) -> within asked kept
          | Source_watch { sources = asked }, Ok (Source_watch { sources = kept }) -> within asked kept
          | _, Ok passed -> passed = command
          | _, Error (Outside_chat _) -> true
          | _, Error _ -> false)
        commands)

let owner_all =
  Test.make ~name:"the owner sends every kind of command, as it is" ~count:(Pbt.count 100) ~print:print_commands every (fun commands ->
      List.for_all (fun command -> Result.map snd (Team.Admission.command (person Approver) None Owner ~owners:(fun _ -> None) command) = Ok command) commands)

let held_within_project =
  Test.make ~name:"a guest held to one chat never sends a command a guest of the whole project with the same role could not"
    ~count:(Pbt.count 100) ~print:(fun (key, _, _, commands) -> key ^ "\n" ^ print_commands commands)
    Gen.(quad key acts (oneof_list Team.Role.all) every)
    (fun (key, acts, role, commands) ->
      let held = Team.Sight.seen (room key) (events acts) in
      List.for_all
        (fun command ->
          Result.is_error (Team.Admission.command (person role) (Some held) Guest ~owners:(fun _ -> None) command)
          || Result.is_ok (Team.Admission.command (person role) None Guest ~owners:(fun _ -> None) command))
        commands)

(** What a command naming one of a chat's things does for a guest held to that chat. *)
type reach =
  | Hers  (** It passes exactly when the thing it names is her chat's. *)
  | Never  (** It is refused even for her own chat. *)

let reaches =
  [
    ("diff.accept", Hers); ("diff.return", Hers); ("diff.reject", Hers); ("diff.file_rule", Hers); ("merge.resolve", Hers);
    ("decision.answer", Hers); ("run.answer", Hers); ("capability.answer", Hers);
    ("goal.stop", Hers); ("goal.continue", Hers); ("question.stop", Hers); ("question.look", Hers); ("question.skip", Hers); ("groom.step", Hers);
    ("agent.stop", Hers); ("agent.retry", Hers); ("consent.answer", Hers); ("consent.revoke", Hers);
    ("comment.reply", Hers); ("thread.resolve", Hers);
    ("room.agent_pause", Hers); ("room.agent_remove", Hers); ("room.bring", Hers); ("room.offers", Hers); ("room.owner_answer", Hers);
    ("conversation.reply", Hers); ("spend.read", Hers); ("plan.read", Hers); ("plan.write", Hers); ("plan.retitle", Hers); ("plan.give", Hers);
    ("room.agents_rule", Never); ("conversation.fork", Never); ("chat.start", Never); ("conversation.set", Never); ("widget.undo", Never);
  ]

let named (message : Schema.message) =
  let things = [ "diff"; "decision"; "agent"; "consent"; "comment"; "question"; "goal"; "conversation" ] in
  List.find_map (fun (field : Schema.field) -> match field.ty with Id kind when List.mem kind things -> Some (kind, field.name) | _ -> None) message.fields

let reaches_every =
  Test.make ~name:"every command that names one of a chat's things has its reach for a held guest spelled out here" ~count:1 (Gen.pure ())
    (fun () ->
      let naming = List.filter_map (fun (message : Schema.message) -> Option.map (fun _ -> message.kind) (named message)) schema in
      List.sort compare naming = List.sort compare (List.map fst reaches) || Test.fail_reportf "named: %s" (String.concat " " naming))

let hers_only =
  Test.make ~name:"a held guest's command that names one of a chat's things passes exactly when the log made that thing her chat's"
    ~count:(Pbt.count 1000)
    ~print:(fun (key, _, (kind, payload)) -> key ^ " " ^ kind ^ " " ^ Yojson.Safe.to_string payload)
    Gen.(
      triple key (list_size (int_range 20 60) (gen ~goals ~threads ~files ~prefix:""))
        (oneof_list (List.filter (fun (message : Schema.message) -> List.mem_assoc message.kind reaches) schema) >>= fun message ->
         map (fun payload -> (message.kind, payload)) (Arbitrary.payload ~ids:pooled message)))
    (fun (key, acts, (kind, payload)) ->
      let model, _ = held key acts in
      let held = Team.Sight.seen (room key) (events acts) in
      let chat = List.hd (String.split_on_char '@' key) in
      let message = List.find (fun (message : Schema.message) -> message.kind = kind) schema in
      let thing, field = Option.get (named message) in
      let id = Yojson.Safe.Util.to_string (Yojson.Safe.Util.member field payload) in
      let theirs = List.mem (thing ^ ":" ^ id) model.ids || (thing = "goal" && "goal:" ^ id = chat) || (thing = "conversation" && "thread:" ^ id = chat) in
      let expected =
        match (List.assoc kind reaches, kind, Yojson.Safe.Util.member "keep" payload) with
        | Never, _, _ -> false
        | Hers, "question.stop", `Null -> theirs
        | Hers, "question.stop", _ -> false
        | Hers, _, _ -> theirs
      in
      Result.is_ok (Team.Asks.command held (read (kind, payload))) = expected)

let () =
  Pbt.run
    [ made_here; only_hers; touched_only; quiet_elsewhere; refused; narrowed; crew_hers; crew_quiet_elsewhere; classified; owner_all; held_within_project; reaches_every; hers_only ]
