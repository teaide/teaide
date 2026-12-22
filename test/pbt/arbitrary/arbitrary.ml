open QCheck2

let rec drawn ~ids (ty : Schema.ty) : Yojson.Safe.t Gen.t =
  let open Gen in
  let fields (fields : Schema.field list) =
    flatten_list (List.map (fun (field : Schema.field) -> map (fun json -> (field.name, json)) (drawn ~ids field.ty)) fields)
  in
  match ty with
  | String -> map (fun text -> `String text) Pbt.utf8
  | Id kind -> map (fun text -> `String text) (ids kind)
  | Int -> map (fun number -> `Int number) (oneof [ int_small; int ])
  | Float -> map (fun number -> `Float number) (oneof [ float_range (-1e9) 1e9; oneof_list [ 0.; -0.; 0.1; 1e300; 5e-324 ] ])
  | Option inner -> map (Option.value ~default:`Null) (option (drawn ~ids inner))
  | List inner -> map (fun items -> `List items) (list_size (int_range 0 4) (drawn ~ids inner))
  | Json -> Pbt.json
  | Record name ->
      let record = List.find (fun (record : Schema.record) -> record.name = name) Schema.protocol.records in
      map (fun members -> `Assoc members) (fields record.fields)
  | Variant name ->
      let variant = List.find (fun (variant : Schema.variant) -> variant.name = name) Schema.protocol.variants in
      oneof_list variant.cases
      >>= fun case ->
      let carrying payload = `List [ `String case.tag; payload ] in
      (match case.carries with
       | Bare -> pure (`String case.tag)
       | Value carried -> map carrying (drawn ~ids carried)
       | Fields (first, rest) -> map (fun members -> carrying (`Assoc members)) (fields (first :: rest)))

let value ty = drawn ~ids:(fun _ -> Pbt.utf8) ty

let payload ~ids (message : Schema.message) =
  Gen.map
    (fun members -> `Assoc members)
    (Gen.flatten_list (List.map (fun (field : Schema.field) -> Gen.map (fun json -> (field.name, json)) (drawn ~ids field.ty)) message.fields))

let message (messages : Schema.message list) =
  Gen.(oneof_list messages >>= fun message -> map (fun payload -> (message.kind, payload)) (payload ~ids:(fun _ -> Pbt.utf8) message))

let every ~ids (messages : Schema.message list) =
  Gen.flatten_list (List.map (fun (message : Schema.message) -> Gen.map (fun payload -> (message.kind, payload)) (payload ~ids message)) messages)

let rec tagged (ty : Schema.ty) (json : Yojson.Safe.t) : Yojson.Safe.t =
  let members (fields : Schema.field list) json =
    List.map (fun (field : Schema.field) -> (field.name, tagged field.ty (Yojson.Safe.Util.member field.name json))) fields
  in
  match (ty, json) with
  | Option _, `Null | (String | Int | Float | Id _ | Json), _ -> json
  | Option inner, _ -> tagged inner json
  | List inner, _ -> `List (List.map (tagged inner) (Yojson.Safe.Util.to_list json))
  | Record name, _ ->
      `Assoc (members (List.find (fun (record : Schema.record) -> record.name = name) Schema.protocol.records).fields json)
  | Variant name, _ ->
      let tag, payload = match json with `List [ `String tag; payload ] -> (tag, payload) | _ -> (Yojson.Safe.Util.to_string json, `Null) in
      let variant = List.find (fun (variant : Schema.variant) -> variant.name = name) Schema.protocol.variants in
      `Assoc
        (("tag", `String tag)
        ::
        (match (List.find (fun (case : Schema.case) -> case.tag = tag) variant.cases).carries with
        | Bare -> []
        | Value carried -> [ ("value", tagged carried payload) ]
        | Fields (first, rest) -> members (first :: rest) payload))

let body =
  Gen.map
    (fun (kind, payload) ->
      match Protocol.event_parsed (`Assoc [ ("seq", `Int 1); ("ts", `Float 0.); ("session", `String "s"); ("kind", `String kind); ("payload", payload) ]) with
      | Ok event -> event.body
      | Error _ -> failwith ("an undecodable " ^ kind))
    (message Schema.protocol.events)

module Act = struct
  type t =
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
    | Desked of string
    | Made of { question : string; widget : string }
    | Ticked of { agent : string; model : string }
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
    | Answered decision -> Decision_answered { decision = Decision_id decision; choice = "yes"; by = None }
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

  let goals = [ "g1"; "g2"; "g3" ]
  let threads = [ "t1"; "t2" ]
  let files = [ "lib/syntax.ml"; "lib/schema.ml"; "README.md"; "test/cte.ml" ]
  let models = [ "claude-sonnet-5-5"; "sonnet"; "gpt-5.5-codex"; "qwen3-coder"; "llama3 70b"; "replay replay.json" ]
  let desks = [ "Home"; "HomeWorkspace" ]
  let id prefix = Gen.map (fun n -> prefix ^ string_of_int n) (Gen.int_range 1 6)

  let gen ~goals ~threads ~files ~prefix =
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
    in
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
          map (fun widget -> Desked widget) (oneof_list (desks @ [ "Devices"; "People"; "Paint" ]));
          map2 (fun question widget -> Made { question; widget }) (id (prefix ^ "u")) (oneof_list [ "Paint"; "People" ]);
          map2 (fun agent model -> Ticked { agent; model }) agent (oneof_list models);
          map (fun body -> Noise body) (oneof_list noise);
        ])

  let acts = Gen.list_size (Gen.int_range 0 40) (gen ~goals ~threads ~files ~prefix:"")
  let key = Gen.oneof_list [ "goal:g1"; "goal:g2@sqlgg"; "thread:t1" ]
  let events acts = List.mapi (fun seq act -> { Protocol.seq; ts = float_of_int seq; session = Session_id "s"; body = body act }) acts

  type held = { ids : string list; touched : string list }

  let held key acts =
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
      | Desked widget -> (model, List.mem widget desks || mem ("widget:" ^ widget) model)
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
end
