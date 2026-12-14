open QCheck2

(** A format the core writes by itself: its type, what today's code writes of a value it reads, and values as they were
    written before 2026-12-14, each beside the same value as it is written today. *)
type format = { name : string; ty : Schema.ty; rewritten : Yojson.Safe.t -> (Yojson.Safe.t, string) result; samples : (string * string) list }

let ulid = {|"01JD0000000000000000000000"|}

let formats =
  let line subject author change = Printf.sprintf {|{"id":%s,"%s":%s,"time":1700000000000,"count":2,%s"change":%s}|} ulid subject ulid author change in
  let authored subject changes =
    let person = {|"key":"01JD000000000000000000000A:p1","name":"tag","colour":"purple"|} in
    List.concat_map
      (fun (before, today) ->
        [
          (line subject (Printf.sprintf {|"author":{"tag":"person",%s},|} person) before, line subject (Printf.sprintf {|"author":["person",{%s}],|} person) today);
          (line subject {|"author":{"tag":"assistant","model":"claude-opus-5-5"},|} before, line subject {|"author":["assistant",{"model":"claude-opus-5-5"}],|} today);
        ])
      changes
  in
  let layer scope = Printf.sprintf {|{"scope":%s,"path":"/p/Project.elm","module":"Project","source":"module Project exposing (..)"}|} scope in
  [
    {
      name = "a chat's event";
      ty = Older.chat_event;
      rewritten = (fun json -> Result.map_error (fun (`Event _) -> "refused") (Result.map Chat.Event.to_json (Chat.Event.of_json json)));
      samples =
        authored "conversation"
          [
            ( {|{"tag":"said","text":"{\"tag\":\"x\"}","context":[{"source":{"tag":"lines","path":"a.ml","first":1,"last":2},"fit":{"tag":"clipped","kept":1,"total":2},"bytes":9}],"quoted":|} ^ ulid ^ "}",
              {|["said",{"text":"{\"tag\":\"x\"}","context":[{"source":["lines",{"path":"a.ml","first":1,"last":2}],"fit":["clipped",{"kept":1,"total":2}],"bytes":9}],"quoted":|} ^ ulid ^ "}]" );
            ({|{"tag":"said","text":"hi","context":[]}|}, {|["said",{"text":"hi","context":[]}]|});
            ( {|{"tag":"answered","reply_to":|} ^ ulid ^ {|,"text":"yes","sources":[{"path":"a.ml","line":3},{"path":"b.ml","line":null}],"tokens":40}|},
              {|["answered",{"reply_to":|} ^ ulid ^ {|,"text":"yes","sources":[{"path":"a.ml","line":3},{"path":"b.ml","line":null}],"tokens":40}]|} );
            ( {|{"tag":"unanswered","reply_to":|} ^ ulid ^ {|,"fault":{"tag":"stopped","cause":{"tag":"person_stopped"}}}|},
              {|["unanswered",{"reply_to":|} ^ ulid ^ {|,"fault":["stopped",{"cause":"person_stopped"}]}]|} );
            ( {|{"tag":"moved","into":"/w","kind":{"tag":"folder"},"by":{"tag":"model"}}|}, {|["moved",{"into":"/w","kind":"folder","by":"model"}]|} );
            ( {|{"tag":"acted","action":{"tag":"called","call":"jira.search","outcome":{"tag":"answered"},"output":"{\"tag\":1}"}}|},
              {|["acted",{"action":["called",{"call":"jira.search","outcome":"answered","output":"{\"tag\":1}"}]}]|} );
            ({|{"tag":"forked","source":|} ^ ulid ^ {|,"through":|} ^ ulid ^ "}", {|["forked",{"source":|} ^ ulid ^ {|,"through":|} ^ ulid ^ "}]");
            ({|{"tag":"titled","title":"tag"}|}, {|["titled",{"title":"tag"}]|});
            ({|{"tag":"pinned"}|}, {|"pinned"|});
            ({|{"tag":"unpinned"}|}, {|"unpinned"|});
            ({|{"tag":"archived"}|}, {|"archived"|});
            ({|{"tag":"restored"}|}, {|"restored"|});
            ({|{"tag":"shared"}|}, {|"shared"|});
            ({|{"tag":"unshared"}|}, {|"unshared"|});
            ({|{"tag":"deleted"}|}, {|"deleted"|});
            ({|{"tag":"hidden"}|}, {|"hidden"|});
            ({|{"tag":"placed","project":|} ^ ulid ^ {|,"worktree":".","branch":null}|}, {|["placed",{"project":|} ^ ulid ^ {|,"worktree":".","branch":null}]|});
            ({|{"tag":"linked","worktree":"w","branch":"main"}|}, {|["linked",{"worktree":"w","branch":"main"}]|});
            ( {|{"tag":"bound","reply":|} ^ ulid ^ {|,"runtime":"claude_code","session":"0b7c1d7e-6a3f-4d0e-9a55-0b6f9d3c2a10","mark":"m","kind":"answered"}|},
              {|["bound",{"reply":|} ^ ulid ^ {|,"runtime":"claude_code","session":"0b7c1d7e-6a3f-4d0e-9a55-0b6f9d3c2a10","mark":"m","kind":"answered"}]|} );
            ( {|{"tag":"bound","runtime":"codex","session":"0b7c1d7e-6a3f-4d0e-9a55-0b6f9d3c2a10","mark":"m","kind":"fork"}|},
              {|["bound",{"runtime":"codex","session":"0b7c1d7e-6a3f-4d0e-9a55-0b6f9d3c2a10","mark":"m","kind":"fork"}]|} );
          ];
    };
    {
      name = "a work event";
      ty = Older.work_event;
      rewritten = (fun json -> Result.map_error (fun (`Event _) -> "refused") (Result.map Work.Event.to_json (Work.Event.of_json json)));
      samples =
        (let origin = {|{"source":"jira","key":"TAX-12","url":"https://j.example/TAX-12"}|} in
         authored "subject"
           [
             ({|{"tag":"created","kind":"issue"}|}, {|["created","issue"]|});
             ({|{"tag":"created","kind":"board"}|}, {|["created","board"]|});
             ({|{"tag":"set","field":{"tag":"title","value":"tag"}}|}, {|["set",["title","tag"]]|});
             ({|{"tag":"set","field":{"tag":"body","value":""}}|}, {|["set",["body",""]]|});
             ({|{"tag":"set","field":{"tag":"status","name":"Doing","category":"in_progress"}}|}, {|["set",["status",{"name":"Doing","category":"in_progress"}]]|});
             ({|{"tag":"set","field":{"tag":"assignee","value":null}}|}, {|["set",["assignee",null]]|});
             ({|{"tag":"set","field":{"tag":"assignee","value":"ana"}}|}, {|["set",["assignee","ana"]]|});
             ({|{"tag":"set","field":{"tag":"labels","value":["a","b"]}}|}, {|["set",["labels",["a","b"]]]|});
             ({|{"tag":"set","field":{"tag":"columns","value":[]}}|}, {|["set",["columns",[]]]|});
             ({|{"tag":"set","field":{"tag":"card","issue":|} ^ ulid ^ {|,"column":null}}|}, {|["set",["card",{"issue":|} ^ ulid ^ {|,"column":null}]]|});
             ( {|{"tag":"linked","relation":"child_of","direction":"outward","target":{"tag":"native","id":|} ^ ulid ^ "}}",
               {|["linked",{"relation":"child_of","direction":"outward","target":["native",|} ^ ulid ^ "]}]" );
             ( {|{"tag":"linked","relation":{"tag":"named","name":"causes"},"direction":"inward","target":{"tag":"foreign","origin":|} ^ origin ^ "}}",
               {|["linked",{"relation":["named","causes"],"direction":"inward","target":["foreign",|} ^ origin ^ "]}]" );
             ({|{"tag":"commented","text":"done"}|}, {|["commented","done"]|});
             ({|{"tag":"imported","origin":|} ^ origin ^ "}", {|["imported",|} ^ origin ^ "]");
           ]);
    };
    {
      name = "an access request's event";
      ty = Older.access_event;
      rewritten = (fun json -> Result.map_error (fun (`Access _) -> "refused") (Result.map Onboarding.Access.to_json (Onboarding.Access.of_json json)));
      samples =
        List.map
          (fun (before, today) -> (line "request" "" before, line "request" "" today))
          [
            ({|{"tag":"requested","person":"ana","capability":"deploy","reason":"tag"}|}, {|["requested",{"person":"ana","capability":"deploy","reason":"tag"}]|});
            ({|{"tag":"allowed","by":"gleb"}|}, {|["allowed",{"by":"gleb"}]|});
            ({|{"tag":"denied","by":"gleb","note":""}|}, {|["denied",{"by":"gleb","note":""}]|});
          ];
    };
    {
      name = "an entry of the places";
      ty = Older.place;
      rewritten =
        (fun json ->
          Result.map_error (fun (`Derived _) -> "refused")
            (Result.map (fun entry -> (Projects.Places.entry_to_json entry :> Yojson.Safe.t)) (Derived.read Projects.Places.entry_of_json json)));
      samples =
        (let chat = ({|{"project":"/r/.git","session":{"tag":"thread","conversation":"c1"}}|}, {|{"project":"/r/.git","session":["thread",{"conversation":"c1"}]}|}) in
         [
           ({|{"tag":"checked_out","chat":|} ^ fst chat ^ {|,"path":"/w/a"}|}, {|["checked_out",{"chat":|} ^ snd chat ^ {|,"path":"/w/a"}]|});
           ({|{"tag":"filed","chat":|} ^ fst chat ^ {|,"filing":{"tag":"left","into":"/x"}}|}, {|["filed",{"chat":|} ^ snd chat ^ {|,"filing":["left",{"into":"/x"}]}]|});
           ({|{"tag":"filed","chat":|} ^ fst chat ^ {|,"filing":{"tag":"kept"}}|}, {|["filed",{"chat":|} ^ snd chat ^ {|,"filing":"kept"}]|});
           ( {|{"tag":"made","made":{"path":"/w/b","branch":"b","base":"main","project":"/r/.git","chat":{"tag":"goal","goal":"g1"}}}|},
             {|["made",{"path":"/w/b","branch":"b","base":"main","project":"/r/.git","chat":["goal",{"goal":"g1"}]}]|} );
           ({|{"tag":"retired","path":"/w/b"}|}, {|["retired",{"path":"/w/b"}]|});
           ( {|{"tag":"held","chat":|} ^ fst chat ^ {|,"text":"go on","attachments":[]}|}, {|["held",{"chat":|} ^ snd chat ^ {|,"text":"go on","attachments":[]}]|} );
           ({|{"tag":"released","chat":|} ^ fst chat ^ "}", {|["released",{"chat":|} ^ snd chat ^ "}]");
         ]);
    };
    {
      name = "the last good stack";
      ty = Older.stack;
      rewritten = (fun json -> Result.map_error (fun _ -> "refused") (Result.map Layers.Stack.to_json (Layers.Stack.of_json json)));
      samples =
        [
          ( Printf.sprintf {|{"pack":"home","starter":%s,"layers":[%s,%s],"helpers":[]}|} (layer {|{"tag":"starter"}|}) (layer {|{"tag":"team","name":"tag"}|}) (layer {|{"tag":"project"}|}),
            Printf.sprintf {|{"pack":"home","starter":%s,"layers":[%s,%s],"helpers":[]}|} (layer {|"starter"|}) (layer {|["team",{"name":"tag"}]|}) (layer {|"project"|}) );
        ];
    };
  ]

let sampled { name; ty; rewritten; samples } =
  Test.make ~name:(name ^ " written before 2026-12-14 reads as today's, byte for byte, and can go back") ~count:1 (Gen.pure ())
    (fun () ->
      List.for_all
        (fun (before, today) ->
          let converted = Older.value ty (Yojson.Safe.from_string before) in
          (Result.is_error (rewritten (Yojson.Safe.from_string before)) || Test.fail_reportf "today's reader takes %s" before)
          && (Yojson.Safe.to_string converted = today || Test.fail_reportf "%s became %s" before (Yojson.Safe.to_string converted))
          && (Yojson.Safe.to_string (Older.value ty converted) = today || Test.fail_reportf "today's form changed: %s" today)
          && (Result.map Yojson.Safe.to_string (rewritten converted) = Ok today || Test.fail_reportf "%s is written as %s" today (Result.fold ~ok:Yojson.Safe.to_string ~error:Fun.id (rewritten converted)))
          && (Yojson.Safe.to_string (Older.before ty converted) = before || Test.fail_reportf "%s went back to %s" today (Yojson.Safe.to_string (Older.before ty converted))))
        samples)

(** A store's file as it was before, where it lies, and how the store is opened on it and what it then holds. *)
type store = { file : string list; text : string; opened : string -> string }

let stores =
  let sample name = String.concat "" (List.concat_map (fun format -> if format.name = name then List.map (fun (before, _) -> before ^ "\n") format.samples else []) formats) in
  let session = Protocol.Session_id "s" in
  let events =
    let event seq kind payload = Printf.sprintf {|{"seq":%d,"ts":1.5,"session":"s","kind":"%s","payload":%s}|} seq kind payload ^ "\n" in
    event 1 "goal.created" {|{"goal":"g1","text":"{\"tag\":\"x\"}"}|}
    ^ event 2 "goal.routed" {|{"goal":"g1","target":{"tag":"workspace","place":{"tag":"personal"},"surface":{"tag":"widget"}},"by":{"tag":"hints"}}|}
    ^ event 3 "goal.ended" {|{"goal":"g1","ending":{"tag":"over_budget","spent":5,"budget":4,"over":null}}|}
  in
  let log dir =
    match Log.open_ ~dir with
    | Error (`Log _) -> "unopened"
    | Ok log -> Printf.sprintf "%d events, %s" (Log.last log) (Option.fold ~none:"none set aside" ~some:(fun (mend : Log.mend) -> mend.backup) (Log.mended log))
  in
  [
    { file = [ ".teaide"; "log"; "events.jsonl" ]; text = events; opened = log };
    {
      file = [ "chats"; "places.jsonl" ];
      text = sample "an entry of the places";
      opened =
        (fun home ->
          let places = Projects.Places.read ~home in
          let chat = { Projects.Places.project = "/r/.git"; session = Thread_session { conversation = Conversation_id "c1" } } in
          Printf.sprintf "%s %d" (Option.value ~default:"-" (Projects.Places.checkout places chat)) (List.length (Projects.Places.chats_in places ~at:(fun _ -> true))));
    };
    {
      file = [ ".teaide"; "chat"; "journal.jsonl" ];
      text = sample "a chat's event";
      opened = (fun dir -> match Chat.Store.open_ ~home:dir with Error (`Store _) -> "unopened" | Ok store -> string_of_int (Chat.Store.version store));
    };
    {
      file = [ "chats"; "projects"; "x.json" ];
      text =
        {|{"project":{"key":"/w","name":"w","folder":"/w","kind":{"tag":"folder"},"checkouts":[{"path":"/w","head":{"tag":"unversioned"},"kind":{"tag":"main_folder"},"owner":{"tag":"persons"}}]},"chats":[]}|};
      opened = (fun home -> String.concat " " (List.map (fun ((project : Protocol.chat_project), _) -> project.key) (Projects.Listing.read ~home)));
    };
    {
      file = [ ".teaide"; "layout"; "arrangements.json" ];
      text =
        {|{"seq":0,"forms":[{"person":"p1","form":{"tag":"desktop"},"sheets":[{"name":"home","sizes":[],"shown":[{"pane":"left","fold":{"tag":"shut"}}],"picks":[],"marks":[],"placed":[],"maximized":null,"tiled":null,"start":null,"home":null}]}],"devices":[]}|};
      opened =
        (fun dir ->
          Result.fold ~error:(fun _ -> "no log")
            ~ok:(fun log ->
              let store = Layout.Store.open_ log ~session ~owner:(Person_id "p1") ~dir in
              let sheets = Layout.Store.sheets store { person = Person_id "p1"; device = "d"; form = Desktop_form } in
              Yojson.Basic.to_string (`List (List.map Protocol.layout_sheet_to_json (Layout.Arrangement.sheets_to_protocol sheets))))
            (Log.open_ ~dir));
    };
    {
      file = [ "model"; Digest.to_hex (Digest.string "/no/such/project"); "chats.json" ];
      text = {|{"thread:c1":{"tag":"claude_model","model":"sonnet"}}|};
      opened =
        (fun config ->
          Unix.putenv "TEAIDE_CONFIG" config;
          match Model.settings_command ~project:"/no/such/project" (Model_settings { session = Some (Thread_session { conversation = Conversation_id "c1" }) }) with
          | Some (Model_settings_read { choice = Some choice; _ }) -> Yojson.Basic.to_string (Protocol.configured_model_to_json choice)
          | Some _ | None -> "none");
    };
  ]

let kept_beside { file; text; opened } =
  Test.make ~name:(String.concat "/" file ^ " of before is kept beside the new one, and the next opening converts nothing") ~count:1 (Gen.pure ())
    (fun () ->
      let dir = Filename.temp_dir "older" "" in
      let path = List.fold_left Filename.concat dir file in
      let rec made folder = if not (Sys.file_exists folder) then (made (Filename.dirname folder); Sys.mkdir folder 0o700) in
      let contents path = match In_channel.with_open_bin path In_channel.input_all with text -> text | exception Sys_error report -> report in
      made (Filename.dirname path);
      Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel text);
      let first = opened dir in
      let today = contents path and written = (Unix.stat path).st_ino in
      let kept = path ^ ".before-variants" in
      Out_channel.with_open_gen [ Open_wronly; Open_append ] 0o600 kept (fun channel -> Out_channel.output_string channel " ");
      let second = opened dir in
      (contents kept = text ^ " " || Test.fail_reportf "beside it lies %s" (contents kept))
      && (first = second || Test.fail_reportf "first %s, then %s" first second)
      && ((contents path, (Unix.stat path).st_ino) = (today, written) || Test.fail_report "the second opening wrote the file again")
      && (today <> text || Test.fail_report "nothing was converted")
      && (not (List.mem first [ "unopened"; "none"; ""; "[]"; "no log"; "- 0" ]) || Test.fail_reportf "it holds %s" first))

let () = Pbt.run (List.map sampled formats @ List.map kept_beside stores)
