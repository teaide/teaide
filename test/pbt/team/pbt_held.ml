open QCheck2

type act =
  | Started of string
  | Spawned of { agent : string; goal : string; parent : string option }
  | Stepped of string
  | Ran of string
  | Touched of { agent : string; read : string list; changed : string list }
  | Staged of { diff : string; agent : string; files : string list }
  | Accepted of string
  | Asked of { decision : string; agent : string }
  | Answered of string
  | Consented of { consent : string; agent : string option }
  | Granted of string
  | Commented of { comment : string; file : string }
  | Replied of { comment : string; thread : string }
  | Questioned of { question : string; thread : string }
  | Settled of string
  | Followed of string
  | Desked of string  (** A widget goes live: the desktop she is shown in, or any other. *)
  | Made of { question : string; widget : string }  (** A question keeps the widget it made. *)
  | Ticked of { agent : string; model : string }  (** An agent's model turn is counted, naming its model. *)
  | Noise of Protocol.body

let body = function
  | Started goal -> Protocol.Goal_created { goal = Goal_id goal; text = "Fix " ^ goal }
  | Spawned { agent; goal; parent } ->
      Agent_spawned { agent = Agent_id agent; goal = Goal_id goal; parent = Option.map (fun parent -> Protocol.Agent_id parent) parent; task = "t"; title = None; role = None }
  | Stepped agent -> Agent_step { agent = Agent_id agent; step = 1; description = "reads" }
  | Ran agent -> Agent_ran { agent = Agent_id agent; command = "dune test"; code = 0 }
  | Touched { agent; read; changed } -> Agent_touched { agent = Agent_id agent; read; changed }
  | Staged { diff; agent; files } ->
      Diff_staged { diff = Diff_id diff; author = By_agent (Agent_id agent); claim = "c"; hunks = List.map (fun file -> { Protocol.file; before = "a"; after = "b" }) files; unshown = None }
  | Accepted diff -> Diff_accepted { diff = Diff_id diff }
  | Asked { decision; agent } -> Decision_asked { decision = Decision_id decision; agent = Agent_id agent; question = "q"; options = []; elsewhere = None; command = None }
  | Answered decision -> Decision_answered { decision = Decision_id decision; choice = "yes" }
  | Consented { consent; agent } ->
      Consent_asked
        {
          consent = Consent_id consent;
          asker = Option.fold ~none:(Protocol.For_widget (Widget_id "w1")) ~some:(fun agent -> Protocol.For_agent (Agent_id agent)) agent;
          call = Integration_call { integration = "github"; tool = "push"; arguments = `Null };
          steered = None;
          reach = None;
          said = None;
          control = None;
          binds = None;
          question = None;
        }
  | Granted consent -> Consent_answered { consent = Consent_id consent; grant = Once; by = None }
  | Commented { comment; file } ->
      Comment_added
        { comment = Comment_id comment; thread = None; target = In_file { path = file; room = "file:" ^ file ^ "@x"; anchor = "a"; head = "h"; quote = "" }; author = Person_id "gleb"; text = "look" }
  | Replied { comment; thread } -> Comment_added { comment = Comment_id comment; thread = Some (Comment_id thread); target = On_node { node = "n" }; author = Person_id "gleb"; text = "yes" }
  | Questioned { question; thread } -> Question_asked { question = Question_id question; text = "why"; items = []; conversation = Some (Conversation_id thread); turn = None }
  | Settled question -> Question_answered { question = Question_id question; answer = "because"; sources = []; tokens = 1; cost_usd = None }
  | Followed goal -> Goal_followed { goal = Goal_id goal; turn = 2; text = "more"; target = To_goal; by = None; comment = None }
  | Desked widget -> Widget_live { widget = Widget_id widget; shape = Card_shape; parts = [] }
  | Made { question; widget } -> Question_widget { question = Question_id question; widget = Widget_id widget; source = "main.ml"; previous = None }
  | Ticked { agent; model } ->
      Budget_tick { agent = Agent_id agent; input_tokens = 1; output_tokens = 1; counted = None; cached_tokens = None; written_tokens = None; model = Some model; step = None; over = None }
  | Noise body -> body

let noise =
  [
    Protocol.Widget_live { widget = Widget_id "w1"; shape = Card_shape; parts = [ Holds_terminal ] };
    Device_paired { device = Device_id "d1"; name = "iPhone"; pairing = "p1" };
    Invite_issued { invite = "i1"; person = "asya"; name = "Asya"; role = Role_builder; expires = 9; by = "gleb"; scope = None };
    Schedule_created { schedule = Schedule_id "s1"; text = "nightly"; every_minutes = 60; runs = None };
    Member_signed_in { person = "asya"; name = "Asya"; role = Role_builder; entry = Entered_launch };
    App_installed { app = "tests"; version = "1"; hash = "h"; seal = Seal_none; source = "s"; rights = [] };
    Chat_queue_started { number = 1 };
  ]

let goals = [ "g1"; "g2"; "g3" ]
let models = [ "claude-sonnet-5-5"; "sonnet"; "gpt-5.5-codex"; "qwen3-coder"; "llama3 70b"; "replay replay.json" ]
let threads = [ "t1"; "t2" ]
let files = [ "lib/syntax.ml"; "lib/schema.ml"; "README.md"; "test/cte.ml" ]
let id prefix = Gen.map (fun n -> prefix ^ string_of_int n) (Gen.int_range 1 6)

let act ~goals ~threads ~files ~prefix =
  let agent = id (prefix ^ "a") and file = Gen.oneof_list files in
  Gen.(
    oneof
      [
        map (fun goal -> Started goal) (oneof_list goals);
        map3 (fun agent goal parent -> Spawned { agent; goal; parent }) agent (oneof_list goals) (option agent);
        map (fun agent -> Stepped agent) agent;
        map (fun agent -> Ran agent) agent;
        map3 (fun agent read changed -> Touched { agent; read; changed }) agent (list_size (int_range 0 2) file) (list_size (int_range 0 2) file);
        map3 (fun diff agent files -> Staged { diff; agent; files }) (id (prefix ^ "d")) agent (list_size (int_range 1 2) file);
        map (fun diff -> Accepted diff) (id (prefix ^ "d"));
        map2 (fun decision agent -> Asked { decision; agent }) (id (prefix ^ "q")) agent;
        map (fun decision -> Answered decision) (id (prefix ^ "q"));
        map2 (fun consent agent -> Consented { consent; agent }) (id (prefix ^ "c")) (option agent);
        map (fun consent -> Granted consent) (id (prefix ^ "c"));
        map2 (fun comment file -> Commented { comment; file }) (id (prefix ^ "m")) file;
        map2 (fun comment thread -> Replied { comment; thread }) (id (prefix ^ "m")) (id (prefix ^ "m"));
        map2 (fun question thread -> Questioned { question; thread }) (id (prefix ^ "u")) (oneof_list threads);
        map (fun question -> Settled question) (id (prefix ^ "u"));
        map (fun goal -> Followed goal) (oneof_list goals);
        map (fun widget -> Desked widget) (oneof_list [ "Home"; "HomeWorkspace"; "Devices"; "People"; "Paint" ]);
        map2 (fun question widget -> Made { question; widget }) (id (prefix ^ "u")) (oneof_list [ "Paint"; "People" ]);
        map2 (fun agent model -> Ticked { agent; model }) agent (oneof_list models);
        map (fun body -> Noise body) (oneof_list noise);
      ])

let acts = Gen.list_size (Gen.int_range 0 40) (act ~goals ~threads ~files ~prefix:"")
let key = Gen.oneof_list [ "goal:g1"; "goal:g2@sqlgg"; "thread:t1" ]
let events acts = List.mapi (fun seq act -> { Protocol.seq; ts = float_of_int seq; session = Session_id "s"; body = body act }) acts
let room key = Result.get_ok (Team.Room.of_key key)

let feed key acts =
  snd
    (List.fold_left
       (fun (reader, kept) event ->
         let reader, seen = Team.Sight.shown reader event in
         (reader, kept @ Option.to_list seen))
       (Team.Sight.Held (Team.Sight.hold (room key)), [])
       (events acts))

(** What the model says of a chat after some acts: the ids that belong to it and the files it touched. *)
type model = { ids : string list; touched : string list }

let oracle key acts =
  let chat = List.hd (String.split_on_char '@' key) in
  let mem id model = List.mem id model.ids in
  let take id model = { model with ids = id :: model.ids } in
  let touch paths model = { model with touched = List.fold_left (fun known path -> if List.mem path known then known else known @ [ path ]) model.touched paths } in
  let step model = function
    | Started goal | Followed goal -> (model, "goal:" ^ goal = chat)
    | Spawned { agent; goal; parent } ->
        let ours = "goal:" ^ goal = chat || Option.fold ~none:false ~some:(fun parent -> mem ("agent:" ^ parent) model) parent in
        ((if ours then take ("agent:" ^ agent) model else model), ours)
    | Stepped agent | Ran agent | Ticked { agent; _ } -> (model, mem ("agent:" ^ agent) model)
    | Touched { agent; read; changed } ->
        let ours = mem ("agent:" ^ agent) model in
        ((if ours then touch (read @ changed) model else model), ours)
    | Staged { diff; agent; files } ->
        let ours = mem ("agent:" ^ agent) model in
        ((if ours then touch files (take ("diff:" ^ diff) model) else model), ours)
    | Accepted diff -> (model, mem ("diff:" ^ diff) model)
    | Asked { decision; agent } ->
        let ours = mem ("agent:" ^ agent) model in
        ((if ours then take ("decision:" ^ decision) model else model), ours)
    | Answered decision -> (model, mem ("decision:" ^ decision) model)
    | Consented { consent; agent } ->
        let ours = Option.fold ~none:false ~some:(fun agent -> mem ("agent:" ^ agent) model) agent in
        ((if ours then take ("consent:" ^ consent) model else model), ours)
    | Granted consent -> (model, mem ("consent:" ^ consent) model)
    | Commented { comment; file } ->
        let ours = List.mem file model.touched in
        ((if ours then take ("comment:" ^ comment) model else model), ours)
    | Replied { comment; thread } ->
        let ours = mem ("comment:" ^ thread) model in
        ((if ours then take ("comment:" ^ comment) model else model), ours)
    | Questioned { question; thread } ->
        let ours = "thread:" ^ thread = chat in
        ((if ours then take ("question:" ^ question) model else model), ours)
    | Settled question -> (model, mem ("question:" ^ question) model)
    | Made { question; widget } ->
        let ours = mem ("question:" ^ question) model in
        ((if ours then take ("widget:" ^ widget) model else model), ours)
    | Desked widget -> (model, List.mem widget [ "Home"; "HomeWorkspace" ] || mem ("widget:" ^ widget) model)
    | Noise _ -> (model, false)
  in
  let model, kept =
    List.fold_left
      (fun (model, kept) (event, act) ->
        let model, ours = step model act in
        (model, if ours then kept @ [ event ] else kept))
      ({ ids = []; touched = [] }, [])
      (List.combine (events acts) acts)
  in
  (model, kept)

let only_hers =
  Test.make ~name:"a one-chat guest's feed is exactly the events of her chat (its goal, agents, diffs, asks, consents, questions) and comments on files it touched"
    ~count:(Pbt.count 500) (Gen.pair key acts) (fun (key, acts) ->
      let _, kept = oracle key acts in
      feed key acts = kept)

let touched_only =
  Test.make ~name:"the files she may read are exactly the files her chat's agents read, wrote or staged"
    ~count:(Pbt.count 300) (Gen.pair key acts) (fun (key, acts) ->
      let model, _ = oracle key acts in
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
       (act ~goals:[ "g2"; "g3" ] ~threads:[ "t2" ] ~files:[ "other/a.ml"; "other/b.ml" ] ~prefix:"x"))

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
      Chat_new { text = "new"; place = New_in_general; attachments = None; waiting = None };
      Chat_say { text = "hi"; session = None; delivery = None; attachments = None; addressed = None };
      Chat_say { text = "hi"; session = Some (Goal_session { goal = Goal_id "g3" }); delivery = None; attachments = None; addressed = None };
      File_list { query = "" };
      File_save { path = "lib/syntax.ml"; base = "b"; text = "t" };
      Widget_event { widget = Widget_id "w1"; version = None; path = `Null; text = None };
      Person_invite { name = "Bo"; role = None; hours = None; scope = None };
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
      let model, _ = oracle key acts in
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
  Test.make ~name:"her chat list, file tree and search hold her chat and its touched files alone; widget frames and other chats' answers never reach her"
    ~count:(Pbt.count 200) acts (fun acts ->
      let key = "goal:g1" in
      let model, _ = oracle key acts in
      let held = Team.Sight.seen (room key) (events acts) in
      let row goal : Protocol.chat_row = { session = Goal_session { goal = Goal_id goal }; title = goal; state = Chat_idle; last_model = None; place = None; filing = None; origin = None } in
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
      && kept_paths (Team.Asks.narrowed held Chat_tree (Protocol.chat_tree_to_json tree :> Yojson.Safe.t)) = List.filter (fun path -> List.mem path model.touched) files)

let crew_hers =
  Test.make ~name:"the agents in Here now are the chat's model, then models its own agents ran on, once each; a guest held to it sees the same and no other chat's"
    ~count:(Pbt.count 400)
    Gen.(triple key acts (option (oneof_list models)))
    (fun (key, acts, mark) ->
      let _, kept = oracle key acts in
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
      List.for_all (fun command -> Result.map snd (Team.Admission.command (person Approver) None Owner command) = Ok command) commands)

let held_within_project =
  Test.make ~name:"a guest held to one chat never sends a command a guest of the whole project with the same role could not"
    ~count:(Pbt.count 100) ~print:(fun (key, _, _, commands) -> key ^ "\n" ^ print_commands commands)
    Gen.(quad key acts (oneof_list Team.Role.all) every)
    (fun (key, acts, role, commands) ->
      let held = Team.Sight.seen (room key) (events acts) in
      List.for_all
        (fun command ->
          Result.is_error (Team.Admission.command (person role) (Some held) Guest command)
          || Result.is_ok (Team.Admission.command (person role) None Guest command))
        commands)

(** What a command naming one of a chat's things does for a guest held to that chat. *)
type reach =
  | Hers  (** It passes exactly when the thing it names is her chat's. *)
  | Never  (** It is refused even for her own chat. *)

let reaches =
  [
    ("diff.accept", Hers); ("diff.return", Hers); ("diff.reject", Hers); ("diff.file_rule", Hers); ("merge.resolve", Hers);
    ("decision.answer", Hers); ("run.answer", Hers); ("capability.answer", Hers);
    ("goal.stop", Hers); ("goal.continue", Hers); ("question.stop", Hers);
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
      triple key (list_size (int_range 20 60) (act ~goals ~threads ~files ~prefix:""))
        (oneof_list (List.filter (fun (message : Schema.message) -> List.mem_assoc message.kind reaches) schema) >>= fun message ->
         map (fun payload -> (message.kind, payload)) (Arbitrary.payload ~ids:pooled message)))
    (fun (key, acts, (kind, payload)) ->
      let model, _ = oracle key acts in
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
