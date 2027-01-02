open QCheck2

let quiet command = Sys.command (command ^ " >/dev/null 2>&1")
let run command = if quiet command <> 0 then Test.fail_reportf "failed: %s" command
let q = Filename.quote
let tool = "git -c user.name=T -c user.email=t@example.com -c init.defaultBranch=main -c advice.detachedHead=false"
let real path = Unix.realpath path

let scratch prefix body =
  let dir = real (Filename.temp_dir prefix "") in
  Fun.protect ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ q dir))) (fun () -> body dir)

let repository dir =
  let repo = Filename.concat dir "repo" in
  Sys.mkdir repo 0o755;
  run (Printf.sprintf "cd %s && %s init -q && echo base > a.txt && %s add -A && %s commit -qm base" (q repo) tool tool tool);
  repo

let project ~general folder = match Projects.Project.of_folder ~general folder with Ok project -> project | Error (`Project path) -> Test.fail_reportf "no folder %s" path

let ok outcome = match Lwt_main.run outcome with Ok value -> value | Error (`Git report) -> Test.fail_reportf "git: %s" report

let session = Gen.(map (fun n -> Protocol.Thread_session { conversation = Conversation_id (Printf.sprintf "01JD00000000000000000000%02d" n) }) (int_range 0 3))

(** A block of [git worktree list --porcelain] as the test writes it. *)
type block = { path : string; head : [ `Branch of string | `Detached of string ]; locked : string option; fate : [ `Kept | `Bare | `Prunable ] }

let block =
  let open Gen in
  let segment = map (String.concat "") (list_size (int_range 1 6) (oneof_list [ "a"; "b"; "c"; " "; "é"; "-"; "." ])) in
  let path = map (fun parts -> "/" ^ String.concat "/" parts) (list_size (int_range 1 3) segment) in
  let commit = map (String.concat "") (list_size (pure 40) (oneof_list [ "0"; "7"; "a"; "f" ])) in
  let head = oneof [ map (fun name -> `Branch name) (oneof_list [ "main"; "fix-cte"; "feature/x"; "teaide/g1" ]); map (fun commit -> `Detached commit) commit ] in
  map
    (fun (path, head, locked, fate) -> { path; head; locked; fate })
    (tup4 path head (option (oneof_list [ ""; "being moved" ])) (oneof_weighted [ (6, pure `Kept); (1, pure `Bare); (1, pure `Prunable) ]))

let written blocks =
  String.concat ""
    (List.map
       (fun b ->
         match b.fate with
         | `Bare -> "worktree " ^ b.path ^ "\nbare\n\n"
         | `Kept | `Prunable ->
             let commit = match b.head with `Detached commit -> commit | `Branch _ -> String.make 40 '1' in
             String.concat ""
               [
                 "worktree " ^ b.path ^ "\n";
                 "HEAD " ^ commit ^ "\n";
                 (match b.head with `Branch name -> "branch refs/heads/" ^ name ^ "\n" | `Detached _ -> "detached\n");
                 Option.fold ~none:"" ~some:(function "" -> "locked\n" | reason -> "locked " ^ reason ^ "\n") b.locked;
                 (match b.fate with `Prunable -> "prunable gitdir file points to non-existent location\n" | `Kept | `Bare -> "");
                 "\n";
               ])
       blocks)

let porcelain =
  Test.make ~name:"every checkout git lists is read back with its path, head and kind; bare and prunable ones are left out" ~count:(Pbt.count 500)
    ~print:written
    Gen.(list_size (int_range 1 6) block)
    (fun blocks ->
      let expected =
        List.filter_map
          (fun (position, b) ->
            match b.fate with
            | `Kept ->
                Some
                  ( b.path,
                    (match b.head with `Branch name -> Projects.Checkout.Branch name | `Detached commit -> Detached commit),
                    if position = 0 then Projects.Checkout.Main_folder else Worktree )
            | `Bare | `Prunable -> None)
          (List.mapi (fun position b -> (position, b)) blocks)
      in
      match Projects.Checkout.of_porcelain (written blocks) with
      | Error (`Checkout (Projects.Checkout.Malformed text)) -> Test.fail_reportf "refused at %S" text
      | Ok read -> List.map (fun (c : Projects.Checkout.t) -> (c.path, c.head, c.kind)) read = expected)

let malformed =
  Test.make ~name:"a listing whose block does not start with its worktree line is refused" ~count:(Pbt.count 200)
    Gen.(pair (list_size (int_range 0 3) block) (oneof_list [ "HEAD 1111\nbranch refs/heads/x\n"; "branch refs/heads/x\n"; "worktree\nHEAD 1\n" ]))
    (fun (blocks, broken) ->
      match Projects.Checkout.of_porcelain (written blocks ^ broken) with Error (`Checkout (Malformed _)) -> true | Ok _ -> false)

let listed =
  Test.make ~name:"a repository's main folder and worktrees are one project, listed with their branches or commits" ~count:(Pbt.count 8)
    Gen.(list_size (int_range 0 4) (oneof_list [ `Branch; `Detached ]))
    (fun made ->
      scratch "teaide-pbt-projects" @@ fun dir ->
      let repo = repository dir in
      let trees =
        List.mapi
          (fun index kind ->
            let path = Filename.concat dir (Printf.sprintf "tree %d" index) in
            (match kind with
            | `Branch -> run (Printf.sprintf "cd %s && %s worktree add -q -b w%d %s" (q repo) tool index (q path))
            | `Detached -> run (Printf.sprintf "cd %s && %s worktree add -q --detach %s" (q repo) tool (q path)));
            (real path, kind, index))
          made
      in
      let repository = project ~general:(Filename.concat dir "general") repo in
      let same = List.for_all (fun (path, _, _) -> Projects.Project.key (project ~general:(Filename.concat dir "general") path) = Projects.Project.key repository) trees in
      let checkouts = match Lwt_main.run (Projects.Project.checkouts repository) with Ok listed -> listed | Error (`Checkout _ | `Git _) -> Test.fail_report "not listed" in
      let shown = List.map (fun (c : Projects.Checkout.t) -> (real c.path, c.head, c.kind)) checkouts in
      same
      && Projects.Project.name repository = "repo"
      && (match shown with (path, Branch "main", Main_folder) :: _ -> path = repo | _ -> false)
      && List.for_all
           (fun (path, kind, index) ->
             List.exists
               (fun (shown_path, head, shown_kind) ->
                 shown_path = path && shown_kind = Projects.Checkout.Worktree
                 && match (kind, head) with `Branch, Projects.Checkout.Branch name -> name = Printf.sprintf "w%d" index | `Detached, Detached _ -> true | _ -> false)
               shown)
           trees
      && List.length shown = List.length trees + 1)

let plain_folder =
  Test.make ~name:"a folder without git is a project of its own, and General is a project by its folder" ~count:(Pbt.count 3) Gen.unit (fun () ->
      scratch "teaide-pbt-folder" @@ fun dir ->
      let general = Filename.concat dir "general" and plain = Filename.concat dir "notes" in
      Sys.mkdir general 0o755;
      Sys.mkdir plain 0o755;
      (match project ~general plain with Folder { name = "notes"; _ } -> true | _ -> false)
      && (match project ~general general with General _ as found -> Projects.Project.name found = "General" | _ -> false)
      && match Projects.Project.of_folder ~general (Filename.concat dir "gone") with Error (`Project _) -> true | Ok _ -> false)

let owner =
  Gen.oneof
    [
      Gen.pure `Persons;
      Gen.map (fun chat -> `Made chat) session;
    ]

let verdict =
  Test.make ~name:"the removal rule removes only a worktree TeaIDE made, merged or discarded, with no uncommitted change" ~count:(Pbt.count 500)
    Gen.(triple owner (oneof_list Projects.Ownership.[ Open; Merged; Discarded ]) (oneof [ pure Projects.Ownership.Clean; map (fun n -> Projects.Ownership.Uncommitted n) (int_range 1 9) ]))
    (fun (who, work, changes) ->
      let made chat =
        Projects.Ownership.made_of_json
             (`Assoc [ ("path", `String "/w"); ("branch", `String "b"); ("base", `String "main"); ("project", `String "/r/.git"); ("chat", Protocol.session_ref_to_json chat) ])
      in
      let owner = match who with `Persons -> Projects.Ownership.Persons | `Made chat -> Made_for (made chat) in
      match (Projects.Ownership.verdict owner work changes, owner, work, changes) with
      | Remove removable, Made_for made, (Merged | Discarded), Clean -> Projects.Ownership.removing removable = made
      | Remove _, _, _, _ -> false
      | Keep Persons_worktree, Persons, _, _ -> true
      | Keep Work_open, Made_for _, Open, _ -> true
      | Keep (Has_changes n), Made_for _, (Merged | Discarded), Uncommitted m -> n = m
      | Keep _, _, _, _ -> false)

let journalled =
  let text = Gen.(oneof [ string; string_printable; oneof_list [ ""; "\xd0\xb2\xd0\xb5\xd1\x82\xd0\xba\xd0\xb0"; "a\"b\\c\n" ] ]) in
  Test.make ~name:"a worktree's record is written key for key, and what was written reads the same" ~count:(Pbt.count 1000)
    Gen.(pair (quad text text text text) session)
    (fun ((path, branch, base, project), chat) ->
      let before : Yojson.Safe.t =
        `Assoc
          [ ("path", `String path); ("branch", `String branch); ("base", `String base); ("project", `String project); ("chat", (Protocol.session_ref_to_json chat :> Yojson.Safe.t)) ]
      in
      match Derived.read Projects.Ownership.made_of_json before with
      | Error (`Derived _) -> Test.fail_report "a record written before does not read"
      | Ok made ->
          (made.path, made.branch, made.base, made.project, made.chat) = (path, branch, base, project, chat)
          && Yojson.Safe.to_string (Projects.Ownership.made_to_json made :> Yojson.Safe.t) = Yojson.Safe.to_string before)

let damaged =
  let rec json depth =
    let open Gen in
    let plain = oneof [ pure `Null; map (fun n -> `Int n) int; map (fun text -> `String text) string_printable; pure (`Intlit "99999999999999999999999"); pure (`Float 1.5) ] in
    let key = oneof_list [ "path"; "branch"; "base"; "project"; "chat"; "tag"; "goal"; "other" ] in
    if depth = 0 then plain
    else
      oneof
        [ plain; map (fun items -> `List items) (list_size (int_range 0 4) (json (depth - 1))); map (fun fields -> `Assoc fields) (list_size (int_range 0 7) (pair key (json (depth - 1)))) ]
  in
  Test.make ~name:"a damaged record of any shape is an error, never an exception" ~count:(Pbt.count 2000) (json 3) (fun given ->
      match Derived.read Projects.Ownership.made_of_json given with
      | Error (`Derived _) -> true
      | Ok made ->
          let text key = Option.bind (match given with `Assoc fields -> List.assoc_opt key fields | _ -> None) (function `String text -> Some text | _ -> None) in
          List.exists (fun written -> written = Some made.path) [ text "path" ] || Test.fail_reportf "read a path that was not there: %s" made.path)

let retired =
  Test.make
    ~name:"retiring never removes the person's worktree nor one with changes, and removes TeaIDE's own once its work is merged or discarded"
    ~count:(Pbt.count 10)
    Gen.(quad bool bool (oneof_list [ Protocol.Work_merged; Work_discarded ]) session)
    (fun (dirty, committed, claim, chat) ->
      scratch "teaide-pbt-retire" @@ fun dir ->
      let repo = repository dir and home = Filename.concat dir "teaide" in
      let mine = Filename.concat dir "mine" in
      run (Printf.sprintf "cd %s && %s worktree add -q -b mine %s" (q repo) tool (q mine));
      let project = project ~general:(Filename.concat home "launcher") repo in
      let branch = match Projects.Ownership.Branch.of_string "fix-cte" with Ok branch -> branch | Error (`Branch _) -> Test.fail_report "branch" in
      let made = ok (Projects.Ownership.make ~home project ~chat ~base:"main" branch) in
      (match Projects.Places.append ~home (Made made) with Ok () -> () | Error (`Places _) -> Test.fail_report "places");
      if committed then run (Printf.sprintf "cd %s && echo work > b.txt && %s add -A && %s commit -qm work" (q made.path) tool tool);
      if dirty then (
        Out_channel.with_open_bin (Filename.concat made.path "loose.txt") (fun channel -> output_string channel "loose\n");
        Out_channel.with_open_bin (Filename.concat mine "loose.txt") (fun channel -> output_string channel "loose\n"));
      let retire path =
        Lwt_main.run
          (let places = Projects.Places.read ~home in
           let owner = Projects.Places.owner places (real path) in
           Lwt.bind (Projects.Ownership.changes path) (fun changes ->
               Lwt.bind
                 (match owner with
                 | Persons -> Lwt.return Projects.Ownership.Open
                 | Made_for made -> Projects.Ownership.work made (match claim with Work_discarded -> `Discarded | Work_merged -> `Claimed_merged))
                 (fun work ->
                   match Projects.Ownership.verdict owner work (Result.value ~default:Projects.Ownership.Clean changes) with
                   | Keep _ -> Lwt.return_unit
                   | Remove removable ->
                       Lwt.map
                         (function Ok (gone : Projects.Ownership.made) -> ignore (Projects.Places.append ~home (Retired { path = gone.path })) | Error (`Git _) -> ())
                         (Projects.Ownership.remove removable))))
      in
      retire mine;
      retire made.path;
      let gone = not (Sys.file_exists made.path) in
      let expected = (not dirty) && (claim = Protocol.Work_discarded || not committed) in
      (Sys.file_exists mine || Test.fail_report "the person's worktree was removed")
      && (String.starts_with ~prefix:(real home) made.path || Test.fail_reportf "made outside TeaIDE's folder: %s" made.path)
      && (gone = expected || Test.fail_reportf "removed: %b, expected %b" gone expected)
      && (Projects.Places.owner (Projects.Places.read ~home) made.path = if gone then Persons else Made_for made))

let attachments =
  let open Gen in
  list_size (int_range 0 3)
    (map3
       (fun digest name media -> ({ file = String.make 64 digest ^ ".png"; name; media; item = None } : Protocol.chat_attachment))
       (oneof_list [ 'a'; '0'; 'f' ])
       (oneof_list [ "terminal.png"; "notes é.txt"; "a b.json" ])
       (oneof_list [ "image/png"; "text/plain"; "application/json" ]))

let entry =
  let open Gen in
  let chat = map2 (fun project session -> { Projects.Places.project; session }) (oneof_list [ "/r/.git"; "/home/t/launcher" ]) session in
  let filing =
    oneof
      [
        pure Protocol.Filing_kept;
        map3
          (fun from from_kind by -> Protocol.Filing_arrived { from; from_kind; by })
          (oneof_list [ "/home/t/launcher"; "/r/.git" ])
          (oneof_list Protocol.[ General_project; Folder_project; Repository_project { common = "/r/.git" } ])
          (oneof_list Protocol.[ Moved_by_model; Moved_by_person ]);
        map (fun into -> Protocol.Filing_left { into }) (oneof_list [ "/r/.git"; "/home/t/launcher" ]);
      ]
  in
  oneof
    [
      map2 (fun chat path -> Projects.Places.Checked_out { chat; path }) chat (oneof_list [ "/w/a"; "/w/b c" ]);
      map2 (fun chat filing -> Projects.Places.Filed { chat; filing }) chat filing;
      map3
        (fun chat (text, said, groom_with) attachments -> Projects.Places.Held { chat; text; attachments; said; groom_with })
        chat
        (triple Pbt.utf8
           (option (oneof_list [ "01MA9R9TVHJ2VXHKHSBV2BFSJP"; "01JD0000000000000000000002" ]))
           (option (oneof_list [ Protocol.Claude_model { model = "opus" }; Codex_model { model = "gpt"; effort = "low" } ])))
        attachments;
      map (fun chat -> Projects.Places.Released { chat }) chat;
      map3
        (fun chat text attachments -> Projects.Places.Queued { chat; by = { person = "p"; name = "P" }; text; attachments })
        chat Pbt.utf8 attachments;
      map (fun chat -> Projects.Places.Unqueued { chat }) chat;
      map (fun path -> Projects.Places.Retired { path }) (oneof_list [ "/w/a"; "/w/b c" ]);
    ]

let places =
  Test.make ~name:"the places journal reads back what was written, and the latest line about a chat holds" ~count:(Pbt.count 300)
    Gen.(list_size (int_range 0 25) entry)
    (fun entries ->
      let back = List.map (fun entry -> Projects.Places.entry_of_json (Yojson.Basic.from_string (Yojson.Basic.to_string (Projects.Places.entry_to_json entry)))) entries in
      let t = List.fold_left Projects.Places.add Projects.Places.empty back in
      let chats =
        List.sort_uniq compare
          (List.filter_map
             (function
               | Projects.Places.Checked_out { chat; _ } | Filed { chat; _ } | Held { chat; _ } | Released { chat } | Queued { chat; _ } | Unqueued { chat; _ } | Deleted { chat } -> Some chat
               | Made _ | Retired _ -> None)
             entries)
      in
      let last pick = List.fold_left (fun found entry -> Option.fold ~none:found ~some:Option.some (pick entry)) None entries in
      back = entries
      && List.for_all
           (fun chat ->
             let filing = last (function Projects.Places.Filed found when found.chat = chat -> Some found.filing | _ -> None) in
             let held =
               Option.join
                 (last (function
                   | Projects.Places.Held { chat = waits; text; attachments; said; groom_with } when waits = chat -> Some (Some { Projects.Places.message = { text; attachments }; said; groom_with })
                   | Released sent when sent.chat = chat -> Some None
                   | _ -> None))
             in
             Projects.Places.checkout t chat = last (function Projects.Places.Checked_out found when found.chat = chat -> Some found.path | _ -> None)
             && Projects.Places.filing t chat = filing
             && List.mem chat (Projects.Places.chats_in t ~at:(fun path -> path = "/w/a")) = (Projects.Places.checkout t chat = Some "/w/a")
             && Projects.Places.held t chat = held
             && Projects.Places.returnable t chat
                = (match filing with Some (Filing_arrived { from; from_kind = General_project; by = Moved_by_model }) -> Some from | _ -> None)
             && List.mem_assoc chat (Projects.Places.waiting t ~project:chat.project)
                = (match (filing, held) with Some (Filing_kept | Filing_arrived _), Some _ -> true | _ -> false))
           chats)

let clones =
  Test.make ~name:"a clone never lands outside the projects folder, however its link is written" ~count:(Pbt.count 300)
    Gen.(oneof_list [ "https://github.com/ygrek/sqlgg"; "git@github.com:ygrek/sqlgg.git"; "file:///tmp/x/repo.git/"; "https://h/"; ".."; "a/../.."; "" ])
    (fun url ->
      let folder = Projects.Lookup.clone_folder ~projects:"/p" url in
      Filename.dirname folder = "/p" && not (List.mem (Filename.basename folder) [ ""; "."; ".." ]))

let placement =
  Test.make ~name:"New chat at the top starts in General, never in the window's project; a project's own New chat starts in it" ~count:(Pbt.count 30)
    Gen.(pair (oneof_list [ `General; `Folder; `Repository ]) (oneof_list [ `Top; `In `General; `In `Folder; `In `Repository ]))
    (fun (this, place) ->
      scratch "teaide-placement-" (fun dir ->
          let general = Filename.concat dir "launcher" and folder = Filename.concat dir "notes" and repo = repository dir in
          List.iter (fun path -> Sys.mkdir path 0o755) [ general; folder ];
          let at = function `General -> general | `Folder -> folder | `Repository -> repo in
          let place : Protocol.new_chat_place = match place with `Top -> New_in_general | `In where -> New_in_project { folder = at where } in
          let wanted = match place with New_in_general -> general | New_in_project { folder } -> folder in
          match Projects.Placement.of_new ~general ~this:(project ~general (at this)) place with
          | Here -> wanted = at this
          | There folder -> folder = wanted && wanted <> at this))

let moves =
  let keys = [ "/home/t/launcher"; "/a/.git"; "/b/.git" ] in
  Test.make
    ~name:"a chat the model moves from project to project ends in exactly one, the last, and its next turns go there; the words queued behind its turn reach only the last, in order, after its held words"
    ~count:(Pbt.count 500)
    ~print:(fun hops ->
      String.concat " → "
        (List.map (fun (key, held, waited) -> key ^ Option.fold ~none:"" ~some:(fun _ -> " (with words)") held ^ Printf.sprintf " (%d queued)" (List.length waited)) hops))
    Gen.(
      list_size (int_range 1 6)
        (triple (oneof_list keys)
           (option (map (fun text -> ({ message = { text; attachments = [] }; said = None; groom_with = None } : Projects.Places.held)) Pbt.utf8))
           (map
              (List.map (fun text -> ({ by = { person = "p"; name = "P" }; message = { text; attachments = [] } } : Projects.Places.queued)))
              (list_size (int_range 0 3) Pbt.utf8))))
    (fun hops ->
      let session = Protocol.Thread_session { conversation = Conversation_id "01JD0000000000000000000001" } in
      let described key : Protocol.chat_project =
        { key; name = key; folder = Filename.dirname key; kind = General_project; checkouts = [ { path = Filename.dirname key; head = Head_unversioned; kind = Main_folder; owner = Persons_checkout } ] }
      in
      let row key : Protocol.chat_row =
        let project = described key in
        { session; title = key; state = Chat_idle; last_model = None; place = Some { project = key; name = key; kind = project.kind; checkout = List.hd project.checkouts }; filing = None; origin = None; touched = None }
      in
      let start = List.hd keys in
      let last, visited, journal, handed, carried =
        List.fold_left
          (fun (current, visited, journal, handed, carried) (into, held, waited) ->
            match into = current with
            | true -> (current, visited, journal, handed, carried)
            | false ->
                ( into,
                  into :: visited,
                  journal
                  @ Option.fold ~none:[] ~some:(fun _ -> [ Projects.Places.Released { chat = { project = current; session } } ]) handed
                  @ Projects.Places.moved (List.fold_left Projects.Places.add Projects.Places.empty journal) { project = current; session } ~into (Filing_arrived { from = current; from_kind = General_project; by = Moved_by_model }) held waited,
                  held,
                  carried @ waited ))
          (start, [ start ], [ Projects.Places.Filed { chat = { project = start; session }; filing = Filing_kept } ], None, [])
          hops
      in
      let places = List.fold_left Projects.Places.add Projects.Places.empty journal in
      let window this places =
        Projects.Window.merged ~this:(described this) ~own:[ row this ]
          (List.map (fun key -> (described key, [ row key ])) (List.sort_uniq compare visited))
          ~known:(List.map described keys) places
      in
      let merged = window start places in
      let shown = List.filter (fun (row : Protocol.chat_row) -> row.session = session) merged in
      let deleted = Projects.Places.add places (Deleted { chat = { project = last; session } }) in
      List.for_all (fun this -> List.for_all (fun (row : Protocol.chat_row) -> row.session <> session) (window this deleted)) visited
      && Projects.Places.waiting deleted ~project:last = []
      && Projects.Places.queued deleted ~project:last = []
      && List.length shown = 1
      && List.for_all (fun (row : Protocol.chat_row) -> Option.map (fun (place : Protocol.chat_location) -> place.project) row.place = Some last) shown
      && List.for_all (fun key -> (key = last) = (match Projects.Places.filing places { project = key; session } with Some (Filing_left _) -> false | Some _ | None -> key = last)) visited
      && List.mem_assoc { Projects.Places.project = last; session } (Projects.Places.waiting places ~project:last) = Option.is_some handed
      && List.for_all (fun key -> key = last || Projects.Places.queued places ~project:key = []) visited
      && List.map snd (Projects.Places.queued places ~project:last) = Option.fold ~none:carried ~some:(fun _ -> []) handed
      &&
      let released = List.fold_left Projects.Places.add places [ Projects.Places.Released { chat = { project = last; session } } ] in
      List.map snd (Projects.Places.queued released ~project:last) = carried
      && Projects.Places.queued
           (List.fold_left Projects.Places.add released (List.map (fun _ -> Projects.Places.Unqueued { chat = { project = last; session } }) carried))
           ~project:last
         = [])

let wire =
  let open Gen in
  let checkout =
    map3
      (fun path head kind -> ({ path; head; kind; owner = Persons_checkout } : Protocol.checkout))
      (oneof_list [ "/r"; "/w/b c" ])
      (oneof_list Protocol.[ Head_branch { name = "master" }; Head_detached { commit = "abc" }; Head_unversioned ])
      (oneof_list Protocol.[ Main_folder; Linked_worktree ])
  in
  let place =
    map2 (fun checkout kind -> ({ project = "/r/.git"; name = "sqlgg"; kind; checkout } : Protocol.chat_location)) checkout (oneof_list Protocol.[ General_project; Folder_project ])
  in
  let change =
    oneof_list
      Protocol.
        [ Change_checkout { path = "/w/a" }; Change_new_worktree { name = "fix-cte"; base = "master" }; Change_move { folder = "/r" }; Change_keep_general ]
  in
  oneof
    [
      map3
        (fun text place attachments -> `Command (Protocol.Chat_new { text; place; attachments; waiting = None; groom_with = None }))
        Pbt.utf8
        (oneof_list Protocol.[ New_in_general; New_in_project { folder = "/r" } ])
        (option (list_size (int_range 0 2) (map2 (fun name data -> ({ name; media = "image/png"; data } : Protocol.chat_upload)) Pbt.utf8 Pbt.utf8)));
      map2 (fun ask answer -> `Command (Protocol.Run_answer { ask = Decision_id ask; answer })) (oneof_list [ "r1"; "r12" ]) (oneof_list Protocol.[ Run_allowed; Run_not_now ]);
      map2
        (fun commands folder -> `Event (Protocol.Run_asked { ask = Decision_id "r3"; agent = Agent_id "a2"; commands; folder }))
        (list_size (int_range 1 3) (oneof_list [ "dune test"; "dune exec test/run.exe"; "make -j" ]))
        (oneof_list [ "/w/sqlgg"; "/w/b c" ]);
      map (fun answer -> `Event (Protocol.Run_answered { ask = Decision_id "r3"; answer })) (oneof_list Protocol.[ Run_allowed; Run_not_now ]);
      map
        (fun commands -> `Thread ({ session = Thread_session { conversation = Conversation_id "01JD" }; title = "t"; state = Chat_needs_run { ask = Decision_id "r3"; commands; folder = "/w/sqlgg" }; entries = [ Chat_moved_line { into = "sqlgg"; kind = Repository_project { common = "/w/sqlgg/.git" }; by = Moved_by_model } ]; queued = None; consent = None; preview = None; place = None; filing = Some Filing_kept; history = Fresh_chat; room = None } : Protocol.chat_thread))
        (list_size (int_range 0 2) (oneof_list [ "dune test"; "make" ]));
      map2 (fun session change -> `Command (Protocol.Chat_place { session; change })) session change;
      map (fun work -> `Command (Protocol.Worktree_retire { path = "/w/a"; work })) (oneof_list Protocol.[ Work_merged; Work_discarded ]);
      map2 (fun session place -> `Event (Protocol.Chat_placed { session; place })) session place;
      map2
        (fun session place -> `Row ({ session; title = "t"; state = Chat_idle; last_model = None; place; filing = Some Filing_kept; origin = None; touched = None } : Protocol.chat_row))
        session (option place);
    ]

let protocol =
  Test.make ~name:"the new chat place messages survive the wire" ~count:(Pbt.count 300) wire (function
    | `Command command -> Protocol.command_parsed (Yojson.Safe.from_string (Yojson.Safe.to_string (Protocol.command_to_json command))) = Ok command
    | `Event body ->
        let event : Protocol.event = { seq = 7; ts = 1.5; session = Session_id "s1"; body } in
        Protocol.event_parsed (Yojson.Safe.from_string (Yojson.Safe.to_string (Protocol.event_to_json event))) = Ok event
    | `Row row -> Protocol.chat_row_parsed (Yojson.Safe.from_string (Yojson.Basic.to_string (Protocol.chat_row_to_json row))) = Ok row
    | `Thread thread -> Protocol.chat_thread_parsed (Yojson.Safe.from_string (Yojson.Basic.to_string (Protocol.chat_thread_to_json thread))) = Ok thread)

let runs_in =
  let checkout path kind = Projects.Checkout.of_porcelain (Printf.sprintf "worktree %s\nHEAD %s\nbranch refs/heads/%s\n\n" path (String.make 40 '1') kind) in
  let listed =
    List.concat_map
      (fun (path, branch) -> match checkout path branch with Ok read -> read | Error (`Checkout _) -> [])
      [ ("/w/sqlgg", "master"); ("/w/sqlgg-fix", "fix-cte"); ("/w/sqlgg-ts", "ts-gen") ]
  in
  Test.make ~name:"a chat's next turn runs in the checkout last chosen for it while git still lists it, else where its core runs"
    ~count:(Pbt.count 500)
    Gen.(pair (list_size (int_range 0 12) (pair session (oneof_list [ "/w/sqlgg"; "/w/sqlgg-fix"; "/w/sqlgg-ts"; "/w/gone" ]))) session)
    (fun (chosen, asked) ->
      let chat session = { Projects.Places.project = "/w/sqlgg/.git"; session } in
      let t = List.fold_left (fun t (session, path) -> Projects.Places.add t (Checked_out { chat = chat session; path })) Projects.Places.empty chosen in
      let standing = List.hd listed in
      let latest = List.fold_left (fun found (session, path) -> if session = asked then Some path else found) None chosen in
      let expected = Option.value ~default:standing (Option.bind latest (fun path -> List.find_opt (fun (c : Projects.Checkout.t) -> c.path = path) listed)) in
      Projects.Places.runs_in t (chat asked) ~standing listed = expected
      && Projects.Places.runs_in t { (chat asked) with project = "/elsewhere/.git" } ~standing listed = standing)

let runs_in_worktree =
  Test.make ~name:"a worktree chosen for a chat is found again among the checkouts git lists, however its path was written" ~count:(Pbt.count 10)
    Gen.(pair session (oneof_list [ `Real; `Slashed; `Dotted ]))
    (fun (session, written) ->
      scratch "teaide-pbt-runs-in" @@ fun dir ->
      let repo = repository dir in
      let tree = Filename.concat dir "fix-cte" in
      run (Printf.sprintf "cd %s && %s worktree add -q -b fix-cte %s" (q repo) tool (q tree));
      let project = project ~general:(Filename.concat dir "general") repo in
      let listed = match Lwt_main.run (Projects.Project.checkouts project) with Ok listed -> listed | Error _ -> Test.fail_report "unlisted" in
      let path = match written with `Real -> tree | `Slashed -> tree ^ "/" | `Dotted -> Filename.concat (Filename.concat dir "fix-cte") "." in
      let chat = { Projects.Places.project = Projects.Project.key project; session } in
      let standing = List.find (fun (c : Projects.Checkout.t) -> c.kind = Main_folder) listed in
      let chosen = Projects.Places.runs_in (Projects.Places.add Projects.Places.empty (Checked_out { chat; path })) chat ~standing listed in
      real chosen.path = real tree && chosen.kind = Worktree && chosen.head = Branch "fix-cte")

let carried =
  Test.make ~name:"a held first message keeps its files through filing: read back from the journal, they are found in the destination with the same bytes"
    ~count:(Pbt.count 30)
    Gen.(pair Pbt.utf8 (list_size (int_range 1 3) (pair (oneof_list [ "terminal.png"; "notes.txt"; "plan.md" ]) (string_size ~gen:printable (int_range 1 200)))))
    (fun (text, files) ->
      scratch "teaide-pbt-carried" @@ fun dir ->
      let from = Filename.concat dir "a" and into = Filename.concat dir "b" and home = Filename.concat dir "home" in
      let media name = match Filename.extension name with ".png" -> "image/png" | ".md" -> "text/markdown" | _ -> "text/plain" in
      let attachments =
        List.map
          (fun (name, bytes) ->
            match Attachments.kept ~folder:from { name; media = media name; data = Base64.encode_string bytes } with
            | Ok attachment -> (attachment, bytes)
            | Error (`Attachment error) -> Test.fail_report (Attachments.explained error))
          files
      in
      let here = { Projects.Places.project = "/r/.git"; session = Thread_session { conversation = Conversation_id "01JD0000000000000000000000" } } in
      (match Projects.Places.append ~home (Held { chat = here; text; attachments = List.map fst attachments; said = None; groom_with = None }) with Ok () -> () | Error (`Places _) -> Test.fail_report "unwritten");
      let held = Projects.Places.held (Projects.Places.read ~home) here in
      List.iter
        (fun (attachment : Protocol.chat_attachment) ->
          match Attachments.carried ~from ~into attachment with Ok () -> () | Error (`Attachment error) -> Test.fail_report (Attachments.explained error))
        (Option.fold ~none:[] ~some:(fun (held : Projects.Places.held) -> held.message.attachments) held);
      held = Some { Projects.Places.message = { text; attachments = List.map fst attachments }; said = None; groom_with = None }
      && List.for_all
           (fun ((attachment : Protocol.chat_attachment), bytes) ->
             match Attachments.found ~folder:into attachment.file with
             | Some found -> In_channel.with_open_bin found.path In_channel.input_all = bytes
             | None -> false)
           attachments)

let delivered =
  Test.make ~name:"a thread moved through another store's inbox arrives whole, once, and the inbox is emptied" ~count:(Pbt.count 20)
    Gen.(list_size (int_range 1 8) Pbt.utf8)
    (fun said ->
      scratch "teaide-pbt-inbox" @@ fun dir ->
      let source = Filename.concat dir "a" and target = Filename.concat dir "b" in
      Sys.mkdir source 0o755;
      Sys.mkdir target 0o755;
      let opened home = match Chat.Store.open_ ~home with Ok store -> store | Error (`Store _) -> Test.fail_report "store" in
      let from = opened source in
      let conversation = Chat.Ulid.fresh ~time:1_700_000_000_000 in
      let author = Chat.Author.person ~key:"k:p1" ~name:"Ada" ~colour:"teal" in
      let events =
        List.map
          (fun text ->
            ({ id = Chat.Ulid.fresh ~time:1_700_000_000_000; conversation; stamp = Chat.Store.stamp from; author; change = Turn { turn = Said { text; context = [] }; quoted = None } }
              : Chat.Event.t))
          said
      in
      (match Chat.Store.record from events with Ok () -> () | Error (`Store _) -> Test.fail_report "recorded");
      let moved () = match Chat.Store.deliver ~home:target (Chat.Ledger.of_conversation (Chat.Store.ledger from) conversation) with Ok () -> () | Error (`Store _) -> Test.fail_report "delivered" in
      moved ();
      let into = opened target in
      moved ();
      ignore (Chat.Store.import into);
      let kept = Chat.Ledger.of_conversation (Chat.Store.ledger into) conversation in
      List.length kept = List.length events
      && List.for_all (fun (event : Chat.Event.t) -> List.exists (fun (other : Chat.Event.t) -> Chat.Ulid.compare other.id event.id = 0) kept) events
      && Sys.readdir (List.fold_left Filename.concat target [ ".teaide"; "chat"; "inbox" ]) = [||])

let listing =
  Test.make ~name:"each project's chat list is read back as it was written, one file a project" ~count:(Pbt.count 30)
    Gen.(list_size (int_range 0 4) (pair (oneof_list [ "/r/.git"; "/s/.git"; "/home/t/launcher" ]) (list_size (int_range 0 3) session)))
    (fun written ->
      scratch "teaide-pbt-listing" @@ fun home ->
      let described key = ({ key; name = Filename.basename key; folder = key; kind = General_project; checkouts = [] } : Protocol.chat_project) in
      let rows sessions = List.map (fun session -> ({ session; title = "t"; state = Chat_idle; last_model = None; place = None; filing = None; origin = None; touched = None } : Protocol.chat_row)) sessions in
      List.iter (fun (key, sessions) -> match Projects.Listing.write ~home (described key) (rows sessions) with Ok () -> () | Error (`Listing _) -> Test.fail_report "unwritten") written;
      let latest = List.fold_left (fun kept (key, sessions) -> (key, sessions) :: List.remove_assoc key kept) [] written in
      List.sort compare (List.map (fun ((project : Protocol.chat_project), rows) -> (project.key, List.map (fun (row : Protocol.chat_row) -> row.session) rows)) (Projects.Listing.read ~home))
      = List.sort compare latest)

let window =
  let keys = [ "/a/.git"; "/b/.git"; "/home/t/launcher" ] in
  let described key : Protocol.chat_project =
    {
      key;
      name = Filename.basename (Filename.dirname key);
      folder = Filename.dirname key;
      kind = General_project;
      checkouts = [ { path = Filename.dirname key; head = Head_unversioned; kind = Main_folder; owner = Persons_checkout } ];
    }
  in
  let chat_session =
    Gen.(
      oneof
        [
          map (fun n -> Protocol.Thread_session { conversation = Conversation_id (Printf.sprintf "01JD00000000000000000000%02d" n) }) (int_range 0 4);
          map (fun n -> Protocol.Goal_session { goal = Goal_id (Printf.sprintf "g%d" n) }) (int_range 1 2);
        ])
  in
  let rows key = Gen.(map (List.sort_uniq compare) (list_size (int_range 0 4) chat_session) |> map (List.map (fun session -> (key, session)))) in
  let journal =
    Gen.(
      list_size (int_range 0 8)
        (map3
           (fun project session filing -> Projects.Places.Filed { chat = { project; session }; filing })
           (oneof_list keys) chat_session
           (oneof [ map (fun into -> Protocol.Filing_left { into }) (oneof_list keys); pure Protocol.Filing_kept ])))
  in
  let scene = Gen.(tup4 (oneof_list keys) (rows "own") (list_size (int_range 0 3) (oneof_list keys >>= fun key -> map (fun rows -> (key, rows)) (rows key))) journal) in
  Test.make ~name:"one window lists each chat once, never in a project the journal says it left, and loses none that has a project to be in"
    ~count:(Pbt.count 1000)
    ~print:(fun (this, own, listed, journal) ->
      Printf.sprintf "this %s, own %d, listed %s, journal %s" this (List.length own)
        (String.concat "; " (List.map (fun (key, rows) -> Printf.sprintf "%s:%d" key (List.length rows)) listed))
        (String.concat "; " (List.map (fun entry -> Yojson.Basic.to_string (Projects.Places.entry_to_json entry)) journal)))
    scene
    (fun (this, own, listed, journal) ->
      let places = List.fold_left Projects.Places.add Projects.Places.empty journal in
      let row key session : Protocol.chat_row =
        let project = described key in
        {
          session;
          title = key;
          state = Chat_idle;
          last_model = None;
          place = Some { project = key; name = project.name; kind = project.kind; checkout = List.hd project.checkouts };
          filing = None;
          origin = None;
          touched = None;
        }
      in
      let own = List.map (fun (_, session) -> row this session) own in
      let listed = List.map (fun (key, rows) -> (described key, List.map (fun (_, session) -> row key session) rows)) listed in
      let merged = Projects.Window.merged ~this:(described this) ~own listed ~known:(List.map described keys) places in
      let identity (row : Protocol.chat_row) =
        match row.session with Thread_session _ -> (row.session, "") | Goal_session _ -> (row.session, Option.fold ~none:"" ~some:(fun (place : Protocol.chat_location) -> place.project) row.place)
      in
      let left (key, session) =
        match (session, Projects.Places.filing places { project = key; session }) with Protocol.Thread_session _, Some (Filing_left _) -> true | _ -> false
      in
      let candidates =
        List.map (fun (row : Protocol.chat_row) -> (this, row.session)) own
        @ List.concat_map
            (fun ((project : Protocol.chat_project), rows) -> if project.key = this then [] else List.map (fun (row : Protocol.chat_row) -> (project.key, row.session)) rows)
            listed
      in
      let where (row : Protocol.chat_row) = Option.fold ~none:"" ~some:(fun (place : Protocol.chat_location) -> place.project) row.place in
      List.length (List.sort_uniq compare (List.map identity merged)) = List.length merged
      && List.for_all (fun row -> not (left (where row, row.session))) merged
      && List.for_all
           (fun (key, session) ->
             left (key, session)
             || List.exists (fun (row : Protocol.chat_row) -> row.session = session && (match session with Thread_session _ -> true | Goal_session _ -> where row = key)) merged)
           candidates
      && List.for_all (fun (row : Protocol.chat_row) -> List.exists (fun (key, session) -> session = row.session && (key = where row || left (key, session))) candidates) merged
      && List.for_all
           (fun (row : Protocol.chat_row) ->
             (not (List.exists (fun (own : Protocol.chat_row) -> own.session = row.session) own)) || left (this, row.session) || row.title = this || (match row.session with Goal_session _ -> true | Thread_session _ -> false))
           merged)


let confined =
  Test.make ~name:"a scratch run's scope never reaches outside its roots, however a path is written" ~count:(Pbt.count 400)
    Gen.(
      pair
        (list_size (int_range 0 5) (oneof_list [ "a"; "b"; ".."; "."; "outside"; "link"; "x"; "a b" ]))
        (oneof_list [ `Rooted; `Home; `Relative; `Elsewhere ]))
    (fun (parts, start) ->
      scratch "teaide-scope-" (fun dir ->
          let a = Filename.concat dir "a" and b = Filename.concat dir "b" and outside = Filename.concat dir "outside" in
          List.iter (fun path -> Sys.mkdir path 0o755) [ a; b; outside; Filename.concat a "x" ];
          Unix.symlink outside (Filename.concat a "link");
          let scope = Projects.Scope.read ~home:(Some outside) ~roots:(Some (a ^ ":" ^ b ^ "::relative")) in
          let tail = String.concat "/" parts in
          let words =
            match start with
            | `Rooted -> a ^ "/" ^ tail
            | `Home -> "~/" ^ tail
            | `Relative -> tail
            | `Elsewhere -> dir ^ "/" ^ tail
          in
          let inside place =
            let path = Projects.Scope.path place in
            List.exists (fun root -> path = root || String.starts_with ~prefix:(root ^ "/") path) [ a; b ]
          in
          let reached =
            Option.to_list (Projects.Scope.place scope words)
            @ List.concat_map
                (fun (tool, key) ->
                  match Projects.Lookup.read scope ~projects:(Filename.concat a "Work") ~tool (`Assoc [ ("name", `String "p"); (key, `String words) ]) with
                  | Ok (Find { under = Some place; _ } | Listing place | Preview place | Changes place | Open place | Move (Folder place)) -> [ place ]
                  | Ok (Clone { into; _ }) -> [ into ]
                  | Ok (Find { under = None; _ } | Run _ | Ask _ | Move (Named _) | Work _ | Worktree _ | Unworktree _ | Groom _ | Plan _ | Show | Pull _ | Suggest _ | Switch _ | Help _) | Error _ -> [])
                [ ("find_project", "under"); ("folders", "path"); ("open_project", "path"); ("clone_project", "url"); ("move_chat", "project") ]
          in
          List.for_all inside reached
          && (match start with `Relative -> Option.is_none (Projects.Scope.place scope words) | `Rooted | `Home | `Elsewhere -> true)
          && List.for_all inside (Projects.Scope.starts scope)))

let lookups =
  let open Gen in
  let blank = oneof_list [ None; Some ""; Some "  " ] in
  let given =
    oneof
      [
        map Option.some (oneof_list [ "sqlgg"; "sql*"; "Work/sqlgg"; "~"; "~/Work"; "~/missing"; "https://example.com/ygrek/sqlgg.git"; "gh repo list"; "new"; "same"; "origin/master"; "aa/billing"; ".worktrees/billing"; "/"; "fix..cte" ]);
        blank;
      ]
  in
  Test.make ~name:"a lookup call is read into exactly the request its tool and arguments name, or refused for what is missing or wrong in them"
    ~count:(Pbt.count 500)
    ~print:(fun (tool, name, under, (path, url)) ->
      String.concat " | " (tool :: List.map (Option.fold ~none:"-" ~some:(Printf.sprintf "%S")) [ name; under; path; url ]))
    (tup4 (oneof_list [ "find_project"; "folders"; "command"; "ask_person"; "open_project"; "clone_project"; "move_chat"; "start_work"; "chat_worktree"; "remove_worktree"; "open"; "projects" ]) given given (pair given given))
    (fun (tool, name, under, (path, url)) ->
      scratch "teaide-lookup-" (fun home ->
          Sys.mkdir (Filename.concat home "Work") 0o755;
          let scope = Projects.Scope.read ~home:(Some home) ~roots:None in
          let projects = Filename.concat home "Work" in
          let field key = Option.fold ~none:[] ~some:(fun value -> [ (key, `String value) ]) in
          let arguments = `Assoc (field "name" name @ field "under" under @ field "path" path @ field "url" url @ field "line" name @ field "question" under @ field "project" path @ field "folder" path @ field "work" url @ field "base" under) in
          let foldered words = String.starts_with ~prefix:"/" words || String.starts_with ~prefix:"~" words in
          let present = function Some value when String.trim value <> "" -> Some (String.trim value) | Some _ | None -> None in
          let folder words =
            Option.bind (Projects.Scope.place scope words) (fun place ->
                match Sys.is_directory (Projects.Scope.path place) with true -> Some place | false | (exception Sys_error _) -> None)
          in
          let same left right = Option.map Projects.Scope.path left = Option.map Projects.Scope.path right in
          match (tool, Projects.Lookup.read scope ~projects ~tool arguments) with
          | "projects", Error (Not_a_lookup other) -> other = tool
          | "open", Ok (Open place) -> same (Option.bind (present path) folder) (Some place)
          | "open", Error (Malformed _) -> present path = None
          | "open", Error (Unfit (Not_a_folder _ | Outside _)) -> Option.bind (present path) folder = None
          | "find_project", Error (Malformed _) -> present name = None
          | "find_project", Error (Unfit (Not_a_name named)) -> present name = Some named && String.contains named '/'
          | "find_project", Error (Unfit (Not_a_folder words)) -> present under = Some words && folder words = None
          | "find_project", Error (Unfit (Outside words)) -> present under = Some words && Projects.Scope.place scope words = None
          | "find_project", Ok (Find { name = found; under = place }) -> present name = Some found && same place (Option.bind (present under) folder)
          | "folders", Ok (Listing place) -> same (Some place) (Projects.Scope.place scope (Option.value ~default:"~" (present path)))
          | "folders", Error (Unfit (Outside words)) -> Projects.Scope.place scope words = None
          | "command", Ok (Run line) -> present name = Some line
          | "command", Error (Malformed _) -> present name = None
          | "ask_person", Ok (Ask question) -> present under = Some question
          | "ask_person", Error (Malformed _) -> present under = None
          | "open_project", Ok (Open place) -> same (Option.bind (present path) folder) (Some place)
          | "open_project", Error (Malformed _) -> present path = None
          | "open_project", Error (Unfit (Not_a_folder _ | Outside _)) -> Option.bind (present path) folder = None
          | "clone_project", Ok (Clone { url = cloned; into }) -> present url = Some cloned && Projects.Scope.path into = Projects.Lookup.clone_folder ~projects cloned
          | "move_chat", Ok (Move (Named named)) -> present path = Some named && not (foldered named)
          | "move_chat", Ok (Move (Folder place)) -> Option.fold ~none:false ~some:foldered (present path) && same (Option.bind (present path) folder) (Some place)
          | "move_chat", Error (Malformed _) -> present path = None
          | "move_chat", Error (Unfit (Not_a_folder words | Outside words)) -> present path = Some words && foldered words && folder words = None
          | "clone_project", Error (Malformed _) -> present url = None
          | "start_work", Ok (Work New_work) -> List.mem url [ None; Some "new" ]
          | "start_work", Ok (Work Same_work) -> url = Some "same"
          | "start_work", Error (Malformed _) -> not (List.mem url [ None; Some "new"; Some "same" ])
          | "chat_worktree", Ok (Worktree { base; name = named }) ->
              present under = (match base with Default_branch -> None | From branch -> Some (Projects.Ownership.Branch.to_string branch))
              && present name = (match named with After_chat -> None | Called branch -> Some (Projects.Ownership.Branch.to_string branch))
          | "remove_worktree", Ok (Unworktree folder) ->
              Option.fold ~none:false
                ~some:(fun given ->
                  folder
                  = match String.starts_with ~prefix:"~" given with
                    | true -> Option.value ~default:"/" (Sys.getenv_opt "HOME") ^ String.sub given 1 (String.length given - 1)
                    | false -> given)
                (present path)
          | "remove_worktree", Error (Malformed _) -> present path = None
          | "chat_worktree", Error (Unfit (Not_a_branch words)) ->
              List.mem (Some words) [ present under; present name ] && Result.is_error (Projects.Ownership.Branch.of_string words)
          | _, (Ok _ | Error _) -> false))

let nested =
  Test.make ~name:"the checkouts inside a folder are told by the folders that hold them, and those elsewhere never" ~count:(Pbt.count 200)
    ~print:Print.(list string)
    Gen.(list_size (int_range 0 8) (oneof_list [ "main/.work/a"; "main/.work/b"; "main/deep/er/c"; "main/d"; "beside"; "main-two/e" ]))
    (fun chosen ->
      let given = List.sort_uniq String.compare chosen in
      let text = String.concat "" (List.map (fun path -> Printf.sprintf "worktree /away/%s\nHEAD %s\ndetached\n\n" path (String.make 40 '1')) ("main" :: given)) in
      let wanted = List.filter_map (fun path -> List.assoc_opt path [ ("main/.work/a", ".work"); ("main/.work/b", ".work"); ("main/deep/er/c", "deep/er"); ("main/d", "d") ]) given in
      match Projects.Checkout.of_porcelain text with
      | Ok listed -> Projects.Checkout.nested ~within:"/away/main" listed = List.sort_uniq String.compare wanted
      | Error _ -> false)

let planned =
  Test.make ~name:"a plan is read as its steps in order, or refused for a step without a title or in an unknown state" ~count:(Pbt.count 300)
    Gen.(list_size (int_range 0 6) (pair (oneof_list [ "Read the parser"; "Run the tests"; " "; "" ]) (oneof_list [ "todo"; "doing"; "done"; "finished" ])))
    (fun steps ->
      let arguments = `Assoc [ ("steps", `List (List.map (fun (title, state) -> `List [ `String state; `String title ]) steps)) ] in
      match Projects.Lookup.read (Projects.Scope.read ~home:None ~roots:None) ~projects:"/" ~tool:"plan" arguments with
      | Ok (Plan read) ->
          List.map
            (fun (step : Projects.Lookup.step) ->
              match step with
              | Todo title -> (Derived.Words.said title, "todo")
              | Doing title -> (Derived.Words.said title, "doing")
              | Done title -> (Derived.Words.said title, "done"))
            read
          = steps
      | Error (Malformed _) -> List.exists (fun (title, state) -> String.trim title = "" || state = "finished") steps
      | Ok _ | Error _ -> false)

let scratch_clone =
  Test.make ~name:"a scratch run clones only a repository inside its roots, never one on the network" ~count:(Pbt.count 50)
    Gen.(oneof_list [ `Inside; `Inside_url; `Network; `Elsewhere ])
    (fun where ->
      scratch "teaide-clone-" (fun dir ->
          let root = Filename.concat dir "root" in
          Sys.mkdir root 0o755;
          let scope = Projects.Scope.read ~home:None ~roots:(Some root) in
          let url =
            match where with
            | `Inside -> Filename.concat root "remotes/p.git"
            | `Inside_url -> "file://" ^ Filename.concat root "remotes/p.git"
            | `Network -> "https://example.com/ygrek/sqlgg.git"
            | `Elsewhere -> Filename.concat dir "p.git"
          in
          match (where, Projects.Lookup.read scope ~projects:(Filename.concat root "Work") ~tool:"clone_project" (`Assoc [ ("url", `String url) ])) with
          | (`Inside | `Inside_url), Ok (Clone { into; _ }) -> Projects.Scope.path into = Filename.concat root "Work/p"
          | (`Network | `Elsewhere), Error (Unfit (Outside _)) -> true
          | _, (Ok _ | Error _) -> false))

let covered =
  Test.make ~name:"a known project covers what is inside it and its worktrees anywhere, and no other folder" ~count:(Pbt.count 6)
    Gen.(oneof_list [ `Inside; `Worktree_inside; `Worktree_beside; `Within_worktree; `Beside; `Other_repository; `Above ])
    (fun where ->
      scratch "teaide-covered-" (fun dir ->
          let dir = real dir in
          let repo = repository dir in
          let general = Filename.concat dir "general" and beside = Filename.concat dir "beside" and inner = Filename.concat repo ".worktrees/inner" in
          run (Printf.sprintf "cd %s && %s worktree add -q -b beside %s && %s worktree add -q -b inner %s" (q repo) tool (q beside) tool (q inner));
          run (Printf.sprintf "mkdir -p %s/sub %s/sub %s/repo-other %s/other && %s init -q %s/other" (q repo) (q beside) (q dir) (q dir) tool (q dir));
          let path, expected =
            match where with
            | `Inside -> (Filename.concat repo "sub", `Covered)
            | `Worktree_inside -> (inner, `Covered)
            | `Worktree_beside -> (beside, `Covered)
            | `Within_worktree -> (Filename.concat beside "sub", `Covered)
            | `Beside -> (Filename.concat dir "repo-other", `Asked_first)
            | `Other_repository -> (Filename.concat dir "other", `Asked_first)
            | `Above -> (dir, `Asked_first)
          in
          let place = Option.get (Projects.Scope.place (Projects.Scope.read ~home:(Some dir) ~roots:None) path) in
          let answer = Option.fold ~none:`Asked_first ~some:(fun _ -> `Covered) (Projects.Project.permitted ~general ~known:[ repo ] place) in
          let held =
            match Lwt_main.run (Projects.Project.checkouts (project ~general repo)) with
            | Ok listed -> Option.map (fun (c : Projects.Checkout.t) -> real c.path) (Projects.Checkout.holding path listed)
            | Error (`Checkout _ | `Git _) -> Test.fail_report "not listed"
          in
          let expected_checkout =
            match where with
            | `Inside -> Some repo
            | `Worktree_inside -> Some inner
            | `Worktree_beside | `Within_worktree -> Some beside
            | `Beside | `Other_repository | `Above -> None
          in
          answer = expected && held = expected_checkout))

let called =
  let word = Gen.oneof_list [ "no-ai"; "billing"; "main"; "shop"; "aa/billing"; ".worktrees/no-ai" ] in
  let head =
    Gen.oneof
      [ Gen.map (fun name -> Protocol.Head_branch { name }) (Gen.oneof [ word; Gen.map (fun name -> "bb/" ^ name) word ]); Gen.pure (Protocol.Head_detached { commit = "main" }); Gen.pure Protocol.Head_unversioned ]
  in
  Test.make ~name:"a checkout is called by its folder's name or its branch, and by its branch's last part only when nothing else is" ~count:(Pbt.count 200)
    Gen.(pair word (list_size (int_range 0 5) (pair word head)))
    (fun (said, places) ->
      let checkouts =
        List.mapi
          (fun at (folder, head) : Protocol.checkout -> { path = Printf.sprintf "/work/%d/%s" at folder; head; kind = Linked_worktree; owner = Persons_checkout })
          places
      in
      let whole (checkout : Protocol.checkout) = String.ends_with ~suffix:("/" ^ said) checkout.path || checkout.head = Head_branch { name = said } in
      let last (checkout : Protocol.checkout) = match checkout.head with Head_branch { name } -> Filename.basename name = said | Head_detached _ | Head_unversioned -> false in
      Projects.Checkout.called (String.uppercase_ascii said ^ " ") checkouts
      = match List.filter whole checkouts with [] -> List.filter last checkouts | found -> found)

let () = Pbt.run [ called; covered; porcelain; malformed; listed; plain_folder; verdict; journalled; damaged; retired; places; clones; placement; moves; protocol; runs_in; runs_in_worktree; carried; delivered; listing; window; confined; lookups; planned; nested; scratch_clone ]
