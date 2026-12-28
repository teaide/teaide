open QCheck2

let explode text = List.init (String.length text) (String.get text)

let target =
  let open Gen in
  let name =
    map2
      (fun first rest -> String.make 1 first ^ rest)
      (oneof_list (explode "abcxyz0189._"))
      (string_size ~gen:(oneof_list (explode "abcdefxyzABZ0123456789._-")) (int_range 0 9))
  in
  let ipv4 = map (fun parts -> String.concat "." (List.map string_of_int parts)) (list_size (pure 4) (int_range 0 255)) in
  let ipv6 = oneof_list [ "::1"; "fe80::1%en0"; "2001:db8::42"; "::"; "1:2:3:4:5:6:7:8"; "::ffff:127.0.0.1" ] in
  let host = oneof [ map (fun text -> Node.Target.Name text) name; map (fun text -> Node.Target.Ipv4 text) ipv4; map (fun text -> Node.Target.Ipv6 text) ipv6 ] in
  let segment = string_size ~gen:(oneof_list (explode "abz019 ._-:@[]")) (int_range 1 6) in
  let segments = map (String.concat "/") (list_size (int_range 1 3) segment) in
  let path = oneof [ map (fun text -> "/" ^ text) segments; map (fun text -> "~/" ^ text) segments; pure "~"; segments; pure "/" ] in
  let user = option (map2 (fun first rest -> String.make 1 first ^ rest) (oneof_list (explode "agz_.")) (string_size ~gen:(oneof_list (explode "abc019._-")) (int_range 0 6))) in
  map
    (fun (user, host, port, path) -> Node.Target.make ?user ?port ?path host)
    (quad user host (option (oneof [ int_range 1 65535; oneof_list [ 1; 22; 2222; 65535 ] ])) (option path))

let valid = function Ok target -> Some target | Error (`Target _) -> None
let shown target = Node.Target.to_string target

let cli =
  let open Gen in
  let text = Pbt.utf8 in
  let id prefix = map (fun number -> prefix ^ string_of_int number) (int_range 0 9999) in
  let output = oneof_list Node.Cli.[ Text; Json ] in
  let scope = map2 (fun host project -> { Node.Cli.host; project }) (option text) (option text) in
  let item = oneof [ map (fun id -> Node.Cli.Goal id) (id "g"); map (fun id -> Node.Cli.Agent id) (id "a") ] in
  let seconds = option (int_range 1 100000) in
  let targets = map (List.filter_map valid) (list_size (int_range 1 3) target) in
  let name =
    map2 (fun first rest -> String.make 1 first ^ rest) (oneof_list (explode "ABZ_az")) (string_size ~gen:(oneof_list (explode "AZaz_09")) (int_range 0 6))
  in
  let remote =
    map
      (fun ((targets, config, home), (trust, jump, env)) ->
        Option.map
          (fun target ->
            {
              Node.Cli.target;
              config;
              home = Option.bind home (fun home -> Result.to_option (Node.Remote_home.parse home));
              trust;
              jump;
              env = List.filter_map (fun (name, value) -> Result.to_option (Node.Remote_variable.parse ~name ~value)) env;
            })
          (List.nth_opt targets 0))
      (pair
         (triple targets (option text) (option (string_size ~gen:(oneof_list (explode "az09._/-")) (int_range 1 12))))
         (triple (oneof_list Node.Cli.[ Known_hosts; Accept_new ]) targets (list_size (int_range 0 3) (pair name (string_size ~gen:(oneof_list (explode "aZ09._/:@%+=,-")) (int_range 0 8))))))
  in
  oneof
    [
      pure Node.Cli.Help;
      map
        (fun ((project, shell, packs), (mode, page)) -> Node.Cli.Core { project; shell; packs; mode; page })
        (pair (triple (option text) (option text) (option text)) (pair (oneof_list [ Protocol.Full_stack; Safe_stack ]) (oneof_list Node.Cli.[ Printed; In_window ])));
      oneof_list Node.Cli.[ Daemon Start; Daemon (Stop End_cores); Daemon (Stop Keep_cores); Daemon Status; Daemon Run; Daemon Attach ];
      map3 (fun folder host output -> Node.Cli.Open { folder; host; output }) (option text) (option text) output;
      map2 (fun project host -> Node.Cli.Close { project; host }) text (option text);
      map2 (fun scope output -> Node.Cli.Ls { scope; output }) scope output;
      map
        (fun (goal, scope, timeout, (person, output)) -> Node.Cli.Run { goal; scope; timeout; person; output })
        (quad text scope seconds (pair (oneof_list Node.Cli.[ Give_up; Keep_waiting ]) output));
      map3 (fun item scope output -> Node.Cli.Attach { item; scope; output }) item scope output;
      map3 (fun item scope output -> Node.Cli.Logs { item; scope; output }) item scope output;
      map3
        (fun recipient text scope -> Node.Cli.Send { recipient; text; scope })
        (oneof [ map (fun id -> Node.Cli.To_question id) (id "q"); map (fun id -> Node.Cli.To_agent id) (id "a"); map (fun id -> Node.Cli.To_goal id) (id "g") ])
        text scope;
      map (fun (goal, scope, timeout, output) -> Node.Cli.Wait { goal; scope; timeout; output }) (quad (id "g") scope seconds output);
      map2 (fun item scope -> Node.Cli.Stop { item; scope }) item scope;
      map3 (fun consent grant scope -> Node.Cli.Permit { consent; grant; scope }) (id "c") (oneof_list Protocol.[ Once; Always; Deny ]) scope;
      map (fun (worktree, branch, scope, output) -> Node.Cli.Threads { worktree; branch; scope; output }) (quad (option text) (option text) scope output);
      map3 (fun thread scope output -> Node.Cli.Thread { thread; scope; output }) text scope output;
      map2 (fun scope output -> Node.Cli.Usage { scope; output }) scope output;
      map3 (fun query scope output -> Node.Cli.Sessions { query; scope; output }) (option text) scope output;
      map2 (fun goal scope -> Node.Cli.Rewind { goal; scope }) (id "g") scope;
      map2 (fun remote output -> Option.fold ~none:Node.Cli.Help ~some:(fun remote -> Node.Cli.Remote { remote; output }) remote) remote output;
      map (fun output -> Node.Cli.Hosts output) output;
      map (fun host -> Node.Cli.Disconnect { host }) text;
      map (fun output -> Node.Cli.Version output) output;
      map (fun out -> Node.Cli.Bundle { out }) text;
      map3
        (fun core token transport -> Node.Cli.Mcp { core; token; transport })
        (oneof [ map (fun project -> Node.Cli.Of_project project) (option text); map (fun url -> Node.Cli.At url) text ])
        (option text)
        (oneof_list Node.Cli.[ Stdio; Http ]);
      map3
        (fun words starter within -> Node.Cli.New_app { name = Option.get (Apps.App.Name.of_string (String.concat "-" words)); starter; within })
        (list_size (int_range 1 3) (string_size ~gen:(char_range 'a' 'z') (int_range 1 6)))
        (oneof_list Apps.Starter.all) (option text);
      (let cloud_name = map (fun text -> Option.get (Cloud_wire.Name.of_string text)) (map2 (fun first rest -> first ^ rest) name (oneof_list [ ""; " Mac"; "’s iPhone" ])) in
       let server = map (fun port -> Option.get (Cloud_wire.Origin.of_string (Printf.sprintf "http://127.0.0.1:%d" port))) (int_range 1 65535) in
       oneof
         [
           map3 (fun name server device -> Node.Cli.Cloud (Login { login = By_name name; server; device })) cloud_name server (option cloud_name);
           map3
             (fun provider server device -> Node.Cli.Cloud (Login { login = In_browser (With provider); server; device }))
             (oneof_list Cloud_wire.Provider.all) server (option cloud_name);
           map2
             (fun user server -> Node.Cli.Cloud (Login { login = In_browser (At_work (Option.get (Cloud_wire.Email.of_string (user ^ "@acme.com")))); server; device = None }))
             (string_size ~gen:(char_range 'a' 'z') (int_range 1 8)) server;
           map (fun output -> Node.Cli.Cloud (Devices output)) output;
           map (fun device -> Node.Cli.Cloud (Revoke { device })) cloud_name;
           map2 (fun device route -> Node.Cli.Cloud (Connect { device; route })) cloud_name (oneof_list Node.Cli.[ Direct_first; Relay_only ]);
         ]);
    ]

let printed t = String.concat " " (List.map (Printf.sprintf "%S") (Node.Cli.arguments t))
let parsed arguments = match Node.Cli.parse arguments with Ok t -> Some t | Error _ -> None

let shuffled =
  let switches = [ "--json"; "--accept-new"; "--keep-cores"; "--wait-person"; "--safe"; "--window"; "--relay" ] in
  fun seed arguments ->
    let random = Random.State.make [| seed |] in
    let rec groups = function
      | [] -> ([], [])
      | flag :: rest when List.mem flag switches ->
          let flags, positional = groups rest in
          ([ flag ] :: flags, positional)
      | flag :: value :: rest when String.starts_with ~prefix:"--" flag ->
          let flags, positional = groups rest in
          ((if Random.State.bool random then [ flag ^ "=" ^ value ] else [ flag; value ]) :: flags, positional)
      | word :: rest ->
          let flags, positional = groups rest in
          (flags, word :: positional)
    in
    let words, rest =
      match arguments with
      | (("daemon" | "new" | "evidence" | "app" | "cloud") as verb) :: sub :: rest -> ([ verb; sub ], rest)
      | verb :: rest -> ([ verb ], rest)
      | [] -> ([], [])
    in
    match words with
    | _ :: _ ->
        let flags, positional = groups rest in
        let rec mix flags positional =
          match (flags, positional) with
          | [], rest -> rest
          | rest, [] -> List.concat rest
          | flag :: flags, word :: words -> if Random.State.bool random then flag @ mix flags positional else word :: mix (flag :: flags) words
        in
        words @ mix flags positional
    | [] -> []

let registry_property () =
  let ops =
    Gen.(
      list_size (int_range 1 25)
        (oneof_weighted
           [
             (3, map (fun dir -> `Mkdir dir) (int_range 0 3));
             (2, map2 (fun link dir -> `Link (link, dir)) (int_range 0 2) (int_range 0 3));
             (2, map2 (fun from into -> `Rename (from, into)) (int_range 0 3) (int_range 0 3));
             (5, map2 (fun dir through -> `Open (dir, through)) (int_range 0 3) bool);
             (2, map (fun nth -> `Close nth) (int_range 0 5));
           ]))
  in
  let print_op = function
    | `Mkdir dir -> Printf.sprintf "mkdir d%d" dir
    | `Link (link, dir) -> Printf.sprintf "ln -s d%d l%d" dir link
    | `Rename (from, into) -> Printf.sprintf "mv d%d d%d" from into
    | `Open (dir, through) -> Printf.sprintf "open %s%d" (if through then "l" else "d") dir
    | `Close nth -> Printf.sprintf "close #%d" nth
  in
  Test.make ~name:"the project registry: open and close are idempotent, a symlink or a move never makes a second workspace on one folder"
    ~count:(Pbt.count 200)
    ~print:(fun ops -> String.concat "; " (List.map print_op ops))
    ops
    (fun ops ->
      let root = Filename.temp_dir "teaide-registry-" "" in
      let at name = Filename.concat root name in
      let distinct project = List.length (List.sort_uniq compare project) = List.length project in
      let check registry =
        let entries = Node.Registry.entries registry in
        if not (distinct (List.map (fun (entry : Node.Registry.entry) -> entry.id) entries)) then Test.fail_report "two entries share an id";
        if not (distinct (List.map (fun (entry : Node.Registry.entry) -> entry.folder.real) entries)) then Test.fail_report "two workspaces on one path";
        if not (distinct (List.map (fun (entry : Node.Registry.entry) -> (entry.folder.device, entry.folder.inode)) entries)) then
          Test.fail_report "two workspaces on one folder"
      in
      let opened registry path =
        match Node.Registry.Folder.resolve path with
        | Error (`Folder _) -> registry
        | Ok folder ->
            let registry, outcome = Node.Registry.open_ registry folder in
            let entry =
              match outcome with
              | Added entry | Known entry | Moved { entry; _ } | Replaced { entry; _ } -> entry
            in
            (match Node.Registry.open_ registry folder with
            | again, Known known when known.id = entry.id && again = registry -> ()
            | _ -> Test.fail_reportf "opening %s twice changed the registry" path);
            (match Node.Registry.Folder.resolve (Unix.realpath path) with
            | Ok real -> (
                match Node.Registry.open_ registry real with
                | _, Known known when known.id = entry.id -> ()
                | _ -> Test.fail_reportf "%s and its real path are two projects" path)
            | Error (`Folder _) -> Test.fail_report "the real path vanished");
            registry
      in
      let final =
        List.fold_left
          (fun registry op ->
            let registry =
              match op with
              | `Mkdir dir ->
                  (try Unix.mkdir (at (Printf.sprintf "d%d" dir)) 0o755 with Unix.Unix_error _ -> ());
                  registry
              | `Link (link, dir) ->
                  (try Unix.symlink (at (Printf.sprintf "d%d" dir)) (at (Printf.sprintf "l%d" link)) with Unix.Unix_error _ -> ());
                  registry
              | `Rename (from, into) -> (
                  let source = at (Printf.sprintf "d%d" from) and destination = at (Printf.sprintf "d%d" into) in
                  let before = Result.to_option (Node.Registry.Folder.resolve source) in
                  match (Sys.file_exists destination, before) with
                  | false, Some folder ->
                      Unix.rename source destination;
                      let known =
                        List.find_opt
                          (fun (entry : Node.Registry.entry) -> entry.folder.device = folder.device && entry.folder.inode = folder.inode)
                          (Node.Registry.entries registry)
                      in
                      let registry = opened registry destination in
                      Option.iter
                        (fun (known : Node.Registry.entry) ->
                          match Node.Registry.find registry known.id with
                          | Some moved when moved.folder.real = Unix.realpath destination -> ()
                          | _ -> Test.fail_reportf "after mv the project %s did not follow its folder" known.id)
                        known;
                      registry
                  | _ -> registry)
              | `Open (dir, through) -> opened registry (at (Printf.sprintf "%s%d" (if through then "l" else "d") dir))
              | `Close nth -> (
                  match List.nth_opt (Node.Registry.entries registry) nth with
                  | None -> registry
                  | Some (entry : Node.Registry.entry) -> (
                      let closed, _ = Node.Registry.close registry entry.id in
                      match Node.Registry.close closed entry.id with
                      | again, None when again = closed -> closed
                      | _ -> Test.fail_report "closing twice changed the registry"))
            in
            check registry;
            registry)
          Node.Registry.empty ops
      in
      ignore (Sys.command (Printf.sprintf "rm -rf %s" (Filename.quote root)));
      match Node.Registry.of_json (Node.Registry.to_json final) with
      | Ok loaded -> loaded = final
      | Error (`Registry _) -> false)

let link_property () =
  let events =
    Gen.(
      list_size (int_range 0 60)
        (oneof_weighted
           [
             (4, pure `Ask);
             (2, pure `Connect);
             (2, pure `Drop);
             (4, pure `Serve);
             (4, pure `Answer);
             (1, pure `Repeat);
             (1, pure `Fail_dial);
           ]))
  in
  let print = function
    | `Ask -> "ask"
    | `Connect -> "connect"
    | `Drop -> "drop"
    | `Serve -> "serve"
    | `Answer -> "answer"
    | `Repeat -> "repeat"
    | `Fail_dial -> "fail-dial"
  in
  Test.make ~name:"the reconnecting link never loses a pending call, never runs one twice, and answers each once"
    ~count:(Pbt.count 500)
    ~print:(fun events -> String.concat " " (List.map print events))
    events
    (fun events ->
      let link, actions = Node.Link.create ~session:"s" in
      let wire = Queue.create () and back = Queue.create () in
      let executed = Hashtbl.create 16 and answers = Hashtbl.create 16 and delivered = Hashtbl.create 16 in
      let asked = ref [] and last = ref None in
      let rec run link actions =
        List.fold_left
          (fun link action ->
            match action with
            | Node.Link.Transmit { id; request } ->
                if Node.Link.state link = Up then Queue.push (id, request) wire;
                link
            | Deliver { id; response } ->
                Hashtbl.replace delivered id (1 + Option.value ~default:0 (Hashtbl.find_opt delivered id));
                if response <> "done " ^ string_of_int id then Test.fail_reportf "call %d got %S" id response;
                last := Some (id, response);
                link
            | Dial _ -> link)
          link actions
      and step link event =
        let link, actions = Node.Link.step link event in
        run link actions
      in
      let serve () =
        Option.iter
          (fun (id, request) ->
            if not (Hashtbl.mem answers id) then (
              Hashtbl.replace executed request (1 + Option.value ~default:0 (Hashtbl.find_opt executed request));
              Hashtbl.replace answers id ("done " ^ string_of_int id));
            Queue.push (id, Hashtbl.find answers id) back)
          (Queue.take_opt wire)
      in
      let connect link =
        match Node.Link.state link with
        | Down _ -> step (step link Dialed) Opened
        | Dialing _ -> step link Opened
        | Up | Closed _ -> link
      in
      let link = run link actions in
      let link =
        List.fold_left
          (fun link event ->
            match event with
            | `Ask ->
                let request = Printf.sprintf "call-%d" (List.length !asked) in
                let link, id, actions = Node.Link.ask link request in
                asked := (id, request) :: !asked;
                run link actions
            | `Connect -> connect link
            | `Drop ->
                Queue.clear wire;
                Queue.clear back;
                step link Dropped
            | `Fail_dial -> (
                match Node.Link.state link with Down _ -> step (step link Dialed) Dropped | Dialing _ | Up | Closed _ -> link)
            | `Serve ->
                serve ();
                link
            | `Answer -> Option.fold ~none:link ~some:(fun (id, response) -> step link (Answered { id; response })) (Queue.take_opt back)
            | `Repeat -> Option.fold ~none:link ~some:(fun (id, response) -> step link (Answered { id; response })) !last)
          link events
      in
      let rec settle link rounds =
        if rounds = 0 || Node.Link.pending link = [] then link
        else
          let link = connect link in
          while not (Queue.is_empty wire) do
            serve ()
          done;
          let link = Queue.fold (fun link (id, response) -> step link (Answered { id; response })) link back in
          Queue.clear back;
          settle link (rounds - 1)
      in
      let link = settle link 3 in
      Node.Link.pending link = []
      && List.for_all (fun (id, request) -> Hashtbl.find_opt delivered id = Some 1 && Hashtbl.find_opt executed request = Some 1) !asked
      && Hashtbl.length delivered = List.length !asked)

let link_again () =
  let print = function `Ask -> "ask" | `Connect -> "connect" | `Drop -> "drop" | `Give_up -> "give up" | `Forget -> "forget" | `Serve -> "serve" | `Answer -> "answer" in
  Test.make ~name:"a call is answered once, by its own answer or by why its link closed, whatever links came before it" ~count:(Pbt.count 500)
    ~print:Print.(list print)
    Gen.(list_size (int_range 0 40) (oneof_weighted [ (5, pure `Ask); (4, pure `Connect); (2, pure `Drop); (2, pure `Give_up); (1, pure `Forget); (5, pure `Serve); (5, pure `Answer) ]))
    (fun events ->
      let sessions = ref 0 and calls = ref 0 in
      let session () =
        incr sessions;
        Printf.sprintf "s%d" !sessions
      in
      let held = ref None and remembered = Hashtbl.create 16 and waiting = Hashtbl.create 16 and answered = Hashtbl.create 16 in
      let wire = Queue.create () and back = Queue.create () in
      let perform =
        List.iter (function
          | Node.Link.Transmit { id; request } -> Option.iter (fun link -> Queue.push (Node.Link.session link, id, request) wire) !held
          | Deliver { id; response } ->
              Option.iter
                (fun call ->
                  Hashtbl.remove waiting id;
                  if response <> "closed" && response <> "did " ^ call then Test.fail_reportf "%s was told %S" call response;
                  if Hashtbl.mem answered call then Test.fail_reportf "%s was answered twice" call;
                  Hashtbl.replace answered call response)
                (Hashtbl.find_opt waiting id)
          | Dial _ -> ())
      in
      let step event =
        Option.iter
          (fun link ->
            let link, actions = Node.Link.step link event in
            held := Some link;
            perform actions)
          !held
      in
      let cut () =
        Queue.clear wire;
        Queue.clear back
      in
      let connect () =
        match Option.map Node.Link.state !held with
        | Some (Down _) ->
            step Dialed;
            step Opened
        | Some (Dialing _) -> step Opened
        | Some (Up | Closed _) | None -> ()
      in
      let serve () =
        Option.iter
          (fun (session, id, request) ->
            let key = (session, id) in
            if not (Hashtbl.mem remembered key) then Hashtbl.replace remembered key ("did " ^ request);
            Queue.push (id, Hashtbl.find remembered key) back)
          (Queue.take_opt wire)
      in
      let answer () = Option.iter (fun (id, response) -> step (Node.Link.Answered { id; response })) (Queue.take_opt back) in
      let act = function
        | `Ask ->
            incr calls;
            let call = Printf.sprintf "call-%d" !calls in
            let link, opening = Node.Link.standing !held ~session in
            let link, id, actions = Node.Link.ask link call in
            held := Some link;
            Hashtbl.replace waiting id call;
            perform (opening @ actions)
        | `Connect -> connect ()
        | `Drop ->
            cut ();
            step Dropped
        | `Give_up ->
            cut ();
            step (Abandoned "closed")
        | `Forget ->
            cut ();
            step (Abandoned "closed");
            held := None
        | `Serve -> serve ()
        | `Answer -> answer ()
      in
      List.iter act events;
      connect ();
      while not (Queue.is_empty wire) do serve () done;
      while not (Queue.is_empty back) do answer () done;
      Hashtbl.length answered = !calls)

let link_abandoned () =
  Test.make ~name:"an abandoned link answers every waiting and later call once, with the failure" ~count:(Pbt.count 200)
    Gen.(pair (int_range 0 6) (int_range 0 6))
    (fun (before, after) ->
      let delivered = Hashtbl.create 8 in
      let run link actions =
        List.iter
          (function
            | Node.Link.Deliver { id; response } ->
                if response = "host_key_unknown" then Hashtbl.replace delivered id (1 + Option.value ~default:0 (Hashtbl.find_opt delivered id))
            | Transmit _ | Dial _ -> ())
          actions;
        link
      in
      let link, actions = Node.Link.create ~session:"s" in
      let link = run link actions in
      let ask (link, ids) _ =
        let link, id, actions = Node.Link.ask link "call" in
        (run link actions, id :: ids)
      in
      let link, ids = List.fold_left ask (link, []) (List.init before Fun.id) in
      let link, actions = Node.Link.step link (Abandoned "host_key_unknown") in
      let link = run link actions in
      let link, ids = List.fold_left ask (link, ids) (List.init after Fun.id) in
      let link, actions = Node.Link.step link Opened in
      let _ = run link actions in
      List.for_all (fun id -> Hashtbl.find_opt delivered id = Some 1) ids && Hashtbl.length delivered = before + after)

let link_opened_late () =
  Test.make ~name:"a connection that dropped before it was said to be open leaves its link down, and the next one sends every waiting call" ~count:(Pbt.count 200)
    ~print:Print.(pair int (list int))
    Gen.(pair (int_range 0 4) (list_size (int_range 1 4) (int_range 0 4)))
    (fun (before, rounds) ->
      let ask (link, ids) _ =
        let link, id, _ = Node.Link.ask link "call" in
        (link, ids @ [ id ])
      in
      let asked held calls = List.fold_left ask held (List.init calls Fun.id) in
      let link, _ = Node.Link.create ~session:"s" in
      let link, ids =
        List.fold_left
          (fun (link, ids) calls ->
            let link, _ = Node.Link.step link Dialed in
            let link, dropped = Node.Link.step link Dropped in
            let link, opened = Node.Link.step link Opened in
            (match (Node.Link.state link, dropped, opened) with
            | Down _, [ Dial _ ], [] -> ()
            | (Down _ | Dialing _ | Up | Closed _), _, _ -> Test.fail_report "the late opening was taken for a connection");
            asked (link, ids) calls)
          (asked (link, []) before) rounds
      in
      let link, _ = Node.Link.step link Dialed in
      let link, sent = Node.Link.step link Opened in
      Node.Link.state link = Up && List.filter_map (function Node.Link.Transmit { id; _ } -> Some id | Deliver _ | Dial _ -> None) sent = ids)

(** What may happen to a line; a number picks among the channels there were. *)
type happening = Timer | Dial_fails | Channel_opens | Dial_ends | Process_ends | End_heard | Ask | Serve | Answer | Late of int | Give_up
[@@deriving show { with_path = false }]

let line_property () =
  let happening =
    Gen.(
      oneof_weighted
        [
          (6, pure Timer);
          (2, pure Dial_fails);
          (5, pure Channel_opens);
          (5, pure Dial_ends);
          (2, pure Process_ends);
          (3, pure End_heard);
          (5, pure Ask);
          (5, pure Serve);
          (5, pure Answer);
          (2, map (fun at -> Late at) (int_range 0 5));
          (1, pure Give_up);
        ])
  in
  Test.make ~name:"a line in any order of dials, channels and their ends answers each call once, has one dial due while it is down, and keeps no channel once given up"
    ~count:(Pbt.count 1000) ~print:Print.(list show_happening)
    Gen.(list_size (int_range 0 60) happening)
    (fun happenings ->
      let timers = ref 0 and dial = ref `Idle and live = ref [] and ended = ref [] and given = ref [] in
      let wire = Queue.create () and back = Queue.create () and ran = Hashtbl.create 16 and answered = Hashtbl.create 16 and asked = ref [] in
      let perform =
        List.iter (function
          | Node.Line.Dial { channel } ->
              if List.mem channel !given then Test.fail_reportf "channel %d is given out twice" channel;
              given := channel :: !given;
              dial := `Connecting channel
          | Dial_after _ -> incr timers
          | Transmit { channel; id; request } ->
              if List.mem channel !live then Queue.push (channel, id, request) wire
              else if not (List.mem channel !ended) then Test.fail_reportf "call %d goes to channel %d, which never opened" id channel
          | Deliver { id; response } ->
              if Hashtbl.mem answered id then Test.fail_reportf "call %d is answered twice" id;
              Hashtbl.replace answered id response
          | Close { channel } ->
              if List.mem channel !live then ended := channel :: !ended;
              live := List.filter (( <> ) channel) !live)
      in
      let line, opening = Node.Line.create ~session:"s" in
      let line = ref line in
      let step event =
        let after, actions = Node.Line.step !line event in
        line := after;
        perform actions
      in
      let late old =
        List.iter
          (fun event ->
            let after, actions = Node.Line.step !line event in
            if after <> !line || actions <> [] then Test.fail_reportf "channel %d, an old one, changes the line" old)
          [ Node.Line.Lost { channel = old }; Failed { channel = old }; Finished { channel = old }; Answered { channel = old; id = 1; response = "late" } ]
      in
      let holds () =
        match Node.Line.state !line with
        | Down _ -> if !timers <> 1 then Test.fail_reportf "%d dials are due while it is down" !timers
        | Up { channel } -> if not (List.mem channel (!live @ !ended)) then Test.fail_reportf "it is up over channel %d, whose end was heard" channel
        | Closed _ -> if !live <> [] then Test.fail_reportf "%d channels are left of a line given up" (List.length !live)
        | Dialing _ -> ()
      in
      let happens happening =
        (match (happening, !dial) with
        | Timer, _ ->
            if !timers > 0 then (
              decr timers;
              step Due)
        | Dial_fails, (`Connecting channel | `Joining channel) ->
            dial := `Idle;
            step (Failed { channel })
        | Channel_opens, `Connecting channel ->
            dial := `Joining channel;
            live := channel :: !live;
            step (Ready { channel })
        | Dial_ends, `Joining channel ->
            dial := `Idle;
            step (Finished { channel })
        | (Dial_fails | Channel_opens | Dial_ends), _ -> ()
        | Process_ends, _ ->
            ended := !ended @ !live;
            live := []
        | End_heard, _ -> (
            match !ended with
            | [] -> ()
            | channel :: rest ->
                ended := rest;
                step (Lost { channel }))
        | Ask, _ ->
            let call = Printf.sprintf "call-%d" (List.length !asked) in
            step (Asked call);
            asked := (Node.Line.asked !line, call) :: !asked
        | Serve, _ ->
            Option.iter
              (fun (channel, id, call) ->
                if List.mem channel !live then (
                  if not (Hashtbl.mem ran id) then Hashtbl.replace ran id ("did " ^ call);
                  Queue.push (channel, id, Hashtbl.find ran id) back))
              (Queue.take_opt wire)
        | Answer, _ -> Option.iter (fun (channel, id, response) -> step (Answered { channel; id; response })) (Queue.take_opt back)
        | Late at, dial ->
            let present = match (Node.Line.state !line, dial) with Up { channel }, _ | (Down _ | Dialing _ | Closed _), (`Connecting channel | `Joining channel) -> Some channel | _, `Idle -> None in
            Option.iter late (List.nth_opt (List.filter (fun channel -> Some channel <> present) !given) at)
        | Give_up, _ -> step (Abandoned "given up"));
        holds ()
      in
      perform opening;
      List.iter happens happenings;
      List.iter happens (List.concat (List.init 4 (fun _ -> [ End_heard; End_heard; End_heard; Timer; Channel_opens; Dial_ends ])));
      List.iter (fun _ -> List.iter happens [ Serve; Answer ]) (List.init 200 Fun.id);
      List.for_all (fun (id, call) -> match Hashtbl.find_opt answered id with Some response -> response = "did " ^ call || response = "given up" | None -> false) !asked)

let shell_words =
  Gen.(
    oneof
      [
        Pbt.utf8;
        map2 ( ^ ) (oneof_list [ ".teaide"; "opt/teaide"; "A_B" ]) (oneof_list [ ""; "; rm -rf ~"; "'"; "$(id)"; "`id`"; " x"; "\n"; "&&x"; "|x"; "\"" ]);
      ])

let remote_shell =
  [
    Test.make ~name:"a remote home or variable that parses is one plain word the remote shell cannot run" ~count:(Pbt.count 600) ~print:Print.(pair string string)
      (Gen.pair shell_words shell_words) (fun (home, value) ->
        let plain text = String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '.' | '_' | '/' | ':' | '@' | '%' | '+' | '=' | ',' | '-' -> true | _ -> false) text in
        (match Node.Remote_home.parse home with Ok parsed -> plain (Node.Remote_home.to_string parsed) && home <> "" | Error _ -> true)
        && match Node.Remote_variable.parse ~name:"NAME" ~value with Ok parsed -> plain (Node.Remote_variable.value parsed) | Error _ -> true);
    Test.make ~name:"the daemon's connect request with an unsafe remote home or variable is malformed, never carried out" ~count:(Pbt.count 300)
      ~print:Print.(pair string string) (Gen.pair shell_words shell_words) (fun (home, value) ->
        let request fields = `Assoc ([ ("id", `String "1"); ("op", `String "connect"); ("target", `String "me@example.invalid"); ("trust", `String "known_hosts"); ("jump", `List []) ] @ fields) in
        let accepted fields = Result.is_ok (Node.Control.envelope_of_json (request fields)) in
        accepted [ ("home", `String home); ("env", `Assoc []) ] = Result.is_ok (Node.Remote_home.parse home)
        && accepted [ ("env", `Assoc [ ("NAME", `String value) ]) ] = Result.is_ok (Node.Remote_variable.parse ~name:"NAME" ~value));
    Test.make ~name:"whose sign-in a host's Claude Code holds is read from what it prints, whatever else is there" ~count:(Pbt.count 200)
      Gen.(triple bool (option (string_size ~gen:(char_range 'a' 'z') (int_range 1 9))) (string_size (int_range 0 9)))
      (fun (signed, email, noise) ->
        let printed =
          Yojson.Safe.to_string
            (`Assoc ([ ("loggedIn", `Bool signed); ("authMethod", `String noise) ] @ Option.fold ~none:[] ~some:(fun email -> [ ("email", `String email) ]) email))
        in
        match (Node.Surroundings.claude_of_status printed, Node.Surroundings.claude_of_status ("{" ^ printed)) with
        | Signed_in { account }, Unsure -> signed && Option.equal String.equal account email
        | Signed_out, Unsure -> not signed
        | _ -> false);
    Test.make ~name:"every request of the daemon's protocol, and every answer, reads back as it was written" ~count:(Pbt.count 500)
      ~print:(fun (request, _) -> Yojson.Safe.to_string (Node.Control.envelope_to_json { id = "1"; host = None; request }))
      Gen.(
        pair
          (let word = string_size ~gen:(oneof_list [ 'a'; 'b'; '-'; '.'; '"'; '\\'; ' ' ]) (int_range 1 8) in
           let json = map (fun words -> `Assoc (List.map (fun word -> (word, `String word)) words)) (list_size (int_range 0 3) word) in
           let target = map (fun user -> Result.get_ok (Node.Target.parse (String.map (function 'a' .. 'z' as c -> c | _ -> 'x') user ^ "@example.invalid"))) word in
           oneof
             [
               oneof_list Node.Control.[ Status; Projects; Hosts; Stop End_cores; Stop Keep_cores ];
               map (fun folder -> Node.Control.Open { folder }) word;
               map (fun project -> Node.Control.Close { project }) word;
               map3 (fun project tool arguments -> Node.Control.Call { project; integration = project; tool; arguments }) word word json;
               map2 (fun project command -> Node.Control.Command { project; command }) word json;
               map (fun host -> Node.Control.Disconnect { host }) word;
               map (fun under -> Node.Control.Surroundings { under }) word;
               map3
                 (fun target config jump -> Node.Control.Connect { target; config; home = None; trust = Accept_new; jump; env = [] })
                 target (option word) (list_size (int_range 0 2) target);
             ])
          (oneof [ map (fun json -> Ok json) (pure `Null); map (fun word -> Error (`Assoc [ ("code", `String word) ])) (string_size (int_range 0 5)) ]))
      (fun (request, outcome) ->
        let envelope = { Node.Control.id = "7"; host = Some "h"; request } and answer = { Node.Control.answered = "7"; outcome } in
        Result.map Node.Control.envelope_to_json (Node.Control.envelope_of_json (Node.Control.envelope_to_json envelope)) = Ok (Node.Control.envelope_to_json envelope)
        && Result.map Node.Control.answer_to_json (Node.Control.answer_of_json (Node.Control.answer_to_json answer)) = Ok (Node.Control.answer_to_json answer));
  ]

let takeover =
  let build = Gen.(option (oneof_list [ "a1"; "b2"; "c3" ])) in
  [
    Test.make ~name:"a running TeaIDE is replaced only when this one knows its own build and the other's differs or is unsaid"
      ~count:(Pbt.count 500) Gen.(pair build build)
      (fun (ours, theirs) ->
        match (Node.Takeover.compared ~ours ~theirs, ours, theirs) with
        | Same, Some ours, Some theirs -> ours = theirs
        | Other, Some ours, theirs -> theirs <> Some ours
        | Unknown, None, _ -> true
        | (Same | Other | Unknown), _, _ -> false);
    Test.make ~name:"only this user's own TeaIDE core or daemon, as ps describes it, may be taken over" ~count:(Pbt.count 1000)
      Gen.(
        quad (int_range 500 502)
          (oneof_list [ "/Applications/TeaIDE.app/Contents/MacOS/teaide"; "/u/_build/default/core/bin/main.exe"; "teaide"; "/bin/zsh"; "teaide-mcp"; "/opt/main.exe.bak" ])
          (oneof_list [ [ "core"; "/p" ]; [ "daemon"; "run" ]; [ "daemon"; "status" ]; [ "open"; "/p" ]; [] ])
          (pair (oneof_list [ Node.Takeover.Core; Daemon ]) (int_range 0 3)))
      (fun (uid, executable, words, (role, padding)) ->
        let line = String.make padding ' ' ^ String.concat " " (string_of_int uid :: executable :: words) in
        let teaide = List.mem (Filename.basename executable) [ "teaide"; "main.exe" ] in
        let fits = match (role, words) with Core, "core" :: _ | Daemon, [ "daemon"; "run" ] -> true | (Core | Daemon), _ -> false in
        Option.is_some (Node.Takeover.described ~uid:501 ~pid:7 role line) = (uid = 501 && teaide && fits));
  ]

let () =
  Pbt.run
    @@ remote_shell
    @ takeover
    @ [
      Test.make ~name:"a remote destination prints and parses back to itself" ~count:(Pbt.count 2000)
        ~print:(function Ok target -> shown target | Error (`Target error) -> Yojson.Safe.to_string (Node.Target.json_of_error error))
        target
        (fun made ->
          match made with
          | Error (`Target _) -> QCheck2.assume_fail ()
          | Ok target -> (
              match Node.Target.parse (shown target) with
              | Ok back -> back = target
              | Error (`Target error) -> Test.fail_reportf "%s: %s" (shown target) (Yojson.Safe.to_string (Node.Target.json_of_error error))));
      Test.make ~name:"remote destinations in every written form" ~count:1 Gen.unit (fun () ->
          let expect text user host port path =
            match Node.Target.parse text with
            | Ok (target : Node.Target.t) when target.user = user && target.host = host && target.port = port && target.path = path -> ()
            | Ok target -> Test.fail_reportf "%s read as %s" text (shown target)
            | Error (`Target error) -> Test.fail_reportf "%s: %s" text (Yojson.Safe.to_string (Node.Target.json_of_error error))
          in
          let refuse text =
            match Node.Target.parse text with Ok target -> Test.fail_reportf "%s was read as %s" text (shown target) | Error (`Target _) -> ()
          in
          expect "box" None (Name "box") None None;
          expect "gleb@box" (Some "gleb") (Name "box") None None;
          expect "gleb@box:2222" (Some "gleb") (Name "box") (Some 2222) None;
          expect "gleb@box:2222/srv/app" (Some "gleb") (Name "box") (Some 2222) (Some "/srv/app");
          expect "gleb@box:2222/~/app" (Some "gleb") (Name "box") (Some 2222) (Some "~/app");
          expect "gleb@box:projects/app" (Some "gleb") (Name "box") None (Some "projects/app");
          expect "box:~/app" None (Name "box") None (Some "~/app");
          expect "box:/srv/app" None (Name "box") None (Some "/srv/app");
          expect "box:./2024" None (Name "box") None (Some "2024");
          expect "ssh://gleb@box:22/srv" (Some "gleb") (Name "box") (Some 22) (Some "/srv");
          expect "ssh://box/srv" None (Name "box") None (Some "/srv");
          expect "[::1]" None (Ipv6 "::1") None None;
          expect "gleb@[fe80::1%en0]:2222/x" (Some "gleb") (Ipv6 "fe80::1%en0") (Some 2222) (Some "/x");
          expect "ssh://[2001:db8::42]:22" None (Ipv6 "2001:db8::42") (Some 22) None;
          expect "10.0.0.7:22" None (Ipv4 "10.0.0.7") (Some 22) None;
          expect "prod-bastion.jump_1" None (Name "prod-bastion.jump_1") None None;
          expect "deploy@prod-behind-jump:app" (Some "deploy") (Name "prod-behind-jump") None (Some "app");
          refuse "";
          refuse "::1";
          refuse "fe80::1";
          refuse "-oProxyCommand=evil";
          refuse "gleb@-box";
          refuse "box:0";
          refuse "box:70000";
          refuse "@box";
          refuse "box:";
          refuse "[::1";
          true);
      Test.make ~name:"every command line prints and parses back to itself" ~count:(Pbt.count 3000) ~print:printed cli (fun t ->
          match Node.Cli.parse (Node.Cli.arguments t) with
          | Ok back -> back = t
          | Error (`Cli error) -> Test.fail_reportf "%s: %s" (printed t) (Yojson.Safe.to_string (Node.Cli.json_of_error error))
          | Error (`Target error) -> Test.fail_reportf "%s: %s" (printed t) (Yojson.Safe.to_string (Node.Target.json_of_error error)));
      Test.make ~name:"flags parse the same in any position and as --flag=value" ~count:(Pbt.count 3000)
        ~print:(fun (t, seed) -> printed t ^ " / " ^ String.concat " " (List.map (Printf.sprintf "%S") (shuffled seed (Node.Cli.arguments t))))
        Gen.(pair cli int)
        (fun (t, seed) ->
          let arguments = Node.Cli.arguments t in
          if List.mem "--" arguments then QCheck2.assume_fail () else parsed (shuffled seed arguments) = Some t);
      Test.make ~name:"bad command lines are refused, never guessed" ~count:1 Gen.unit (fun () ->
          List.iter
            (fun arguments ->
              match Node.Cli.parse arguments with
              | Ok t -> Test.fail_reportf "%s was read as %s" (String.concat " " arguments) (printed t)
              | Error _ -> ())
            [
              [ "run" ];
              [ "run"; "goal"; "--timeout"; "0" ];
              [ "run"; "goal"; "--timeout" ];
              [ "stop"; "x7" ];
              [ "permit"; "c1"; "maybe" ];
              [ "wait"; "a3" ];
              [ "ls"; "--bogus" ];
              [ "ls"; "extra" ];
              [ "send"; "x1"; "hi" ];
              [ "rewind"; "a3" ];
              [ "sessions"; "extra" ];
              [ "remote"; "-oProxyCommand=evil" ];
              [ "remote"; "box"; "--env"; "1X=2" ];
              [ "daemon"; "frobnicate" ];
              [ "core"; "a"; "b" ];
            ];
          true);
      registry_property ();
      link_property ();
      link_abandoned ();
      link_opened_late ();
      line_property ();
      link_again ();
      (let project =
         Gen.map3
           (fun path branch activity -> Node.Recent.make ~path ~branch ~activity)
           (Gen.map (fun name -> "/work/" ^ name) (Gen.string_size ~gen:(Gen.oneof_list (explode "abcz09-")) (Gen.int_range 1 4)))
           (Gen.oneof
              [
                Gen.map (fun name -> Node.Recent.On name) (Gen.oneof_list [ "main"; "master"; "teaide/g1" ]);
                Gen.map (fun hash -> Node.Recent.Detached hash) (Gen.oneof_list [ "1a2b3c4"; "deadbee" ]);
                Gen.pure (Node.Recent.Unborn "main");
                Gen.pure Node.Recent.No_repository;
              ])
           (Gen.oneof [ Gen.pure Node.Recent.Never; Gen.map (fun at -> Node.Recent.Last (float_of_int at)) (Gen.int_range 1_700_000_000 1_700_000_005) ])
       in
       let rank (recent : Node.Recent.t) = match recent.activity with Last time -> (0, -.time) | Never -> (1, 0.) in
       Test.make ~name:"recent projects come in one order, most recently active first, whatever order they were read in" ~count:(Pbt.count 2000)
         ~print:(fun (read, _) -> String.concat ", " (List.map (fun (recent : Node.Recent.t) -> recent.path) read))
         Gen.(list_size (int_range 0 12) project >>= fun read -> map (fun again -> (read, again)) (shuffle_list read))
         (fun (read, again) ->
           let ordered = Node.Recent.order read in
           let rec sorted = function
             | (first : Node.Recent.t) :: ((second : Node.Recent.t) :: _ as rest) -> (rank first, first.path) <= (rank second, second.path) && sorted rest
             | [ _ ] | [] -> true
           in
           ordered = Node.Recent.order again
           && Node.Recent.order ordered = ordered
           && List.sort compare ordered = List.sort compare read
           && sorted ordered));
      (let fact =
         Gen.oneof
           [
             Gen.map3
               (fun marker (path, line) text -> Node.Suggestion.Marker { marker; path; line; text })
               (Gen.oneof_list Node.Suggestion.[ Fixme; Todo; Hack; Xxx ])
               (Gen.pair (Gen.oneof_list [ "src/a.ml"; "src/b.ml"; "lib/c.ts"; "README.md" ]) (Gen.int_range 1 40))
               (Gen.oneof_list [ "Move this check to the envelope loop"; "LATER Switch to AEAD"; "Handle an empty address" ]);
             Gen.map3
               (fun test path message -> Node.Suggestion.Failing { test; path; message })
               (Gen.oneof_list [ "posts returns 200"; "health answers ok" ])
               (Gen.option (Gen.oneof_list [ "test/posts.test.ts"; "test/health.ml" ]))
               (Gen.oneof_list [ ""; "expected 200, got 500" ]);
             Gen.map2 (fun number title -> Node.Suggestion.Issue { number; title }) (Gen.int_range 1 30) (Gen.oneof_list [ "Crash on empty posts"; "Add a health route" ]);
           ]
       in
       Test.make ~name:"suggestions come only from the repository's facts: at most three, each fact once, the same whatever their order"
         ~count:(Pbt.count 3000)
         ~print:(fun (facts, _) -> string_of_int (List.length facts) ^ " facts")
         Gen.(list_size (int_range 0 15) fact >>= fun facts -> map (fun again -> (facts, again)) (shuffle_list facts))
         (fun (facts, again) ->
           let suggested = Node.Suggestion.derive facts in
           let sources = List.map (fun (suggestion : Node.Suggestion.t) -> suggestion.fact) suggested in
           let says (suggestion : Node.Suggestion.t) needle =
             let rec from at = at + String.length needle <= String.length suggestion.goal && (String.sub suggestion.goal at (String.length needle) = needle || from (at + 1)) in
             from 0
           in
           suggested = Node.Suggestion.derive again
           && List.length suggested <= 3
           && (facts = [] || suggested <> [])
           && List.for_all (fun source -> List.mem source facts) sources
           && List.length (List.sort_uniq compare sources) = List.length sources
           && List.for_all
                (fun (suggestion : Node.Suggestion.t) ->
                  match suggestion.fact with
                  | Marker { text; path; _ } -> says suggestion text && says suggestion path
                  | Failing { test; _ } -> says suggestion test
                  | Issue { title; _ } -> says suggestion title)
                suggested));
      (let words = Gen.(map (String.concat " ") (list_size (int_range 3 7) (string_size ~gen:(oneof_list (explode "abcdefghijklmnopqrstuvwxyz")) (int_range 2 7)))) in
       Test.make ~name:"a marker comment in git grep's output reads back as its word, place and text, and nothing else does" ~count:(Pbt.count 3000)
         ~print:(fun (line, _, _) -> line)
         Gen.(
           map
             (fun ((path, number), ((opening, closing, continued), marker, text), code) ->
               let word = match marker with Node.Suggestion.Fixme -> "FIXME" | Todo -> "TODO" | Hack -> "HACK" | Xxx -> "XXX" in
               ( Printf.sprintf "%s:%d:%s%s %s%s" path number opening word text closing,
                 (path, number, marker, text, (match continued with `Continued -> text ^ "…" | `Closed -> text)),
                 Printf.sprintf "%s:%d:%s %s %s" path number code word text ))
             (triple
                (pair (oneof_list [ "src/cipher.ml"; "app/api/route.ts"; "lib/x y.py" ]) (int_range 1 9999))
                (triple
                   (oneof_list
                      [
                        ("", "", `Closed); ("", ".", `Closed); ("  (* ", " *)", `Closed); ("(* ", "", `Continued); ("/* ", " */", `Closed); ("// ", "", `Closed);
                        ("# ", "", `Closed); ("<!-- ", " -->", `Closed); ("-- ", "", `Closed); (" * ", "", `Closed);
                      ])
                   (oneof_list Node.Suggestion.[ Fixme; Todo; Hack; Xxx ])
                   words)
                (oneof_list [ "@git grep -n"; "let x ="; "echo"; "call(" ])))
         (fun (line, (path, number, marker, text, read), in_code) ->
           let expected = Node.Suggestion.Marker { marker; path; line = number; text = read } in
           let found = Node.Suggestion.marker_of_grep line in
           let plain = Printf.sprintf "%s:%d:%s" path number text in
           (String.length text < 12 || found = Some expected)
           && Node.Suggestion.marker_of_grep plain = None
           && Node.Suggestion.marker_of_grep in_code = None));
      Test.make ~name:"project discovery finds a checkout by its origin remote's name and by a glob, in any case"
        ~count:(Pbt.count 20) Gen.(pair (int_range 1 9999) (oneof_list [ "https://example.com/owner/"; "git@example.com:owner/"; "/srv/repos/" ]))
        (fun (id, prefix) ->
          let base = Unix.realpath (Filename.temp_dir "teaide-discovery-" "") in
          let name = "wanted-" ^ string_of_int id in
          let fork = Filename.concat base (name ^ "-fork") and plain = Filename.concat base "unrelated" in
          List.iter (fun path -> Unix.mkdir path 0o700; Unix.mkdir (Filename.concat path ".git") 0o700) [ fork; plain ];
          Out_channel.with_open_text (List.fold_left Filename.concat fork [ ".git"; "config" ]) (fun channel ->
              Out_channel.output_string channel
                (Printf.sprintf "[core]\n\turl = elsewhere\n[remote \"upstream\"]\n\turl = %sother.git\n[remote \"origin\"]\n\turl = %s%s.git\n" prefix prefix name));
          Fun.protect
            ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote base)))
            (fun () ->
              Node.Discovery.named ~roots:[ (base, 1) ] (String.uppercase_ascii name) = [ fork ]
              && Node.Discovery.named ~roots:[ (base, 1) ] "WANTED-*" = [ fork ]
              && Node.Discovery.named ~roots:[ (base, 1) ] "other" = []
              && Node.Discovery.remote fork = Some (prefix ^ name ^ ".git")));
      Test.make ~name:"project discovery finds distinct checkouts and skips plain folders, hidden folders and symlink loops"
        ~count:(Pbt.count 20) Gen.(pair (int_range 1 9999) bool)
        (fun (id, reverse) ->
          let base = Unix.realpath (Filename.temp_dir "teaide-discovery-" "") in
          let name = "checkout-" ^ string_of_int id in
          let first = Filename.concat base "one" and second = Filename.concat base "two" and hidden = Filename.concat base ".hidden" in
          let one = Filename.concat first name and two = Filename.concat second name and concealed = Filename.concat hidden name in
          let plain = Filename.concat base name and loop = Filename.concat first "loop" in
          let markers = List.map (fun path -> Filename.concat path ".git") [ one; two; concealed ] in
          let dirs = [ first; second; hidden; one; two; concealed; plain ] @ markers in
          List.iter (fun path -> Unix.mkdir path 0o700) dirs;
          Unix.symlink base loop;
          Fun.protect
            ~finally:(fun () -> Unix.unlink loop; List.iter Unix.rmdir (List.rev (base :: dirs)))
            (fun () ->
              let roots = [ (first, 2); (base, 3) ] in
              Node.Discovery.named ~roots:(if reverse then List.rev roots else roots) (String.uppercase_ascii name) = [ one; two ]));
    ]
