open QCheck2

(** What the self map is computed from: the journal's events and what the core sees besides. *)
type live = { bodies : Protocol.body list; seen : Self.Catalogue.seen }

let logged bodies = List.mapi (fun at body -> { Protocol.seq = at + 1; ts = float_of_int at; session = Protocol.Session_id "s"; body }) bodies
let mapped live = Self.Catalogue.of_live (logged live.bodies) live.seen

let live =
  let open Gen in
  let camel = map (String.concat "") (list_size (int_range 1 2) (oneof_list [ "Sentry"; "Deploy"; "Weather"; "Snake"; "Todo"; "Billing"; "Inbox"; "Metrics"; "Orders"; "Latency" ])) in
  let title =
    oneof_weighted
      [
        (6, oneof_list [ "Sentry issue"; "Fix the login form"; "Refactor the router"; "Write the docs"; "Update deps"; "Speed up search"; "Починить вход"; "Posts pagination" ]);
        (1, Pbt.utf8);
      ]
  in
  let person = oneof_list [ "Mira Patel"; "Ravi Shah"; "Sam Okafor"; "Мира Ли" ] in
  let file = oneof_list [ "README.md"; "src/main.ml"; "lib/words.ml"; "app/api/posts/route.ts"; "docs/self.md" ] in
  map
    (fun (widgets, agents, sessions, (people, comments), ((files, integrations, layouts, commands), (terminals, threads, budgets))) ->
      let people = List.sort_uniq compare people in
      {
        bodies =
          List.map (fun name -> Protocol.Widget_live { widget = Widget_id name; shape = Card_shape; parts = [] }) (List.sort_uniq compare widgets)
          @ List.mapi (fun at text -> Protocol.Goal_created { goal = Goal_id ("g" ^ string_of_int (at + 1)); text }) sessions
          @ List.mapi
              (fun at title -> Protocol.Agent_spawned { agent = Agent_id ("a" ^ string_of_int (at + 1)); goal = Goal_id "g0"; parent = None; task = title; title = Some title; role = None })
              agents
          @ List.mapi (fun at name -> Protocol.Person_invited { person = Person_id ("p" ^ string_of_int at); name; colour = "#e0a040"; role = Guest }) people
          @ List.mapi
              (fun at (by, path, text) ->
                Protocol.Comment_added
                  {
                    comment = Comment_id ("c" ^ string_of_int at);
                    thread = None;
                    target = In_file { path; room = path; anchor = ""; head = ""; quote = "" };
                    author = Person_id ("p" ^ string_of_int (by mod max 1 (List.length people)));
                    text;
                  })
              (match people with [] -> [] | _ :: _ -> comments)
          @ List.mapi
              (fun at (asked, text) ->
                Protocol.Question_asked
                  { question = Question_id ("k" ^ string_of_int at); text; items = []; conversation = Some (Conversation_id ("v" ^ string_of_int (asked mod 2))); turn = None })
              threads
          @ List.concat
              (List.mapi
                 (fun at budget ->
                   [
                     Protocol.Goal_launched { goal = Goal_id ("g" ^ string_of_int (at + 1)); budget; branch = ""; model = "replay" };
                     Agent_spawned { agent = Agent_id ("b" ^ string_of_int at); goal = Goal_id ("g" ^ string_of_int (at + 1)); parent = None; task = "spend"; title = None; role = None };
                     Budget_tick
                       {
                         agent = Agent_id ("b" ^ string_of_int at);
                         input_tokens = budget / 3;
                         output_tokens = 120;
                         counted = None;
                         cached_tokens = Some (budget / 9);
                         written_tokens = None;
                         model = None;
                         step = None;
                         over = None;
                       };
                   ])
                 (List.filteri (fun at _ -> at < List.length sessions) budgets));
        seen =
          {
            Self.Catalogue.unseen with
            files;
            integrations;
            layouts;
            commands;
            terminals;
            packs = [ "home" ];
          };
      })
    (tup5 (list_size (int_range 0 3) camel) (list_size (int_range 0 4) title) (list_size (int_range 0 3) title)
       (pair (list_size (int_range 0 3) person) (list_size (int_range 0 3) (triple nat file title)))
       (pair (quad (list_size (int_range 0 3) file)
          (list_size (int_range 0 2) (oneof_list [ { Self.Catalogue.name = "sentry"; title = "Sentry" }; { name = "github"; title = "GitHub" } ]))
          (list_size (int_range 0 3) (oneof_list [ "Agents"; "Diff"; "Review desk"; "Отладка" ]))
          (list_size (int_range 0 3)
             (oneof_list
                ([ ("show-tests", "Show Tests"); ("open-board", "Open the agents board"); ("find-command", "Run a command") ]
                |> List.map (fun (id, title) : Self.Catalogue.command -> { id; title; takes = None })))))
          (triple
            (map
               (List.mapi (fun at (title, command, cwd, run) : Self.Catalogue.terminal -> { id = "t" ^ string_of_int (at + 1); title; command; cwd; run }))
               (list_size (int_range 0 3)
                  (quad (oneof_list [ "zsh"; "dune test"; "npm run dev"; "Сборка" ]) (option (oneof_list [ "dune test"; "npm run dev"; "make" ])) (oneof_list [ "."; "test"; "web" ])
                     (oneof_list Self.Catalogue.[ Runs; Ended (Some 0); Ended None ]))))
            (list_size (int_range 0 3) (pair nat (oneof_list [ "How is the index built?"; "Why does the build fail on CI"; "Где хранится индекс?"; "What calls parse_select" ])))
            (list_size (int_range 0 3) (int_range 1000 90000)))))

let shown map = String.concat "; " (List.map (fun (entry : Self.Catalogue.entry) -> Self.Ref.to_uri entry.ref ^ " [" ^ String.concat ", " entry.names ^ "]") (Self.Catalogue.entries map))

let resolved_as = function
  | Self.Summoning.Found entry -> "found " ^ Self.Ref.to_uri entry.ref
  | Between (first, second, rest) -> "between " ^ String.concat ", " (List.map (fun (entry : Self.Catalogue.entry) -> Self.Ref.to_uri entry.ref) (first :: second :: rest))
  | Unknown -> "unknown"

let kind_word : Self.Ref.kind -> string = function
  | View -> "view"
  | Widget -> "widget"
  | Layout -> "layout"
  | Layer -> "layer"
  | Pack -> "pack"
  | Session -> "session"
  | Agent -> "agent"
  | Person -> "person"
  | File -> "file"
  | Diff -> "diff"
  | Comment -> "comment"
  | Integration -> "integration"
  | Setting -> "setting"
  | Command -> "command"
  | Evidence -> "evidence"
  | Machine -> "machine"
  | Terminal -> "terminal"
  | Thread -> "thread"
  | Budget -> "budget"
  | Store_app -> "store"

let named_by (entry : Self.Catalogue.entry) key = List.exists (fun name -> Self.Names.key name = key) entry.names

let () =
  Pbt.run
    [
      Test.make ~name:"Ref URIs round-trip, and a URI holds only unreserved characters, escapes and the kind's separators" ~count:(Pbt.count 2000)
        ~print:(fun (kind, id) -> kind_word kind ^ " " ^ String.escaped id)
        Gen.(pair (oneof_list Self.Ref.kinds) (oneof [ Pbt.utf8; oneof_list [ "a/b"; "%41"; "x#y"; "teaide:file/x"; "a b"; "/"; "%"; "src/main.ml" ] ]))
        (fun (kind, id) ->
          match Self.Ref.make kind id with
          | None -> id = ""
          | Some ref ->
              let uri = Self.Ref.to_uri ref in
              Self.Ref.of_uri uri = Ok ref
              && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '.' | '_' | '~' | '%' | ':' | '/' -> true | _ -> false) uri);
      Test.make ~name:"every entry's derived names resolve back to that entry, alone and after its kind's word" ~count:(Pbt.count 300)
        ~print:(fun live -> shown (mapped live))
        live
        (fun live ->
          let map = mapped live in
          let entries = Self.Catalogue.entries map in
          List.for_all
            (fun (entry : Self.Catalogue.entry) ->
              List.for_all
                (fun name ->
                  let key = Self.Names.key name in
                  let sharing among = List.filter (fun (other : Self.Catalogue.entry) -> other.ref <> entry.ref && named_by other key) among in
                  let holds phrase among = function
                    | Self.Summoning.Found found -> found.ref = entry.ref && sharing among = []
                    | Between (first, second, rest) -> sharing among <> [] && List.exists (fun (found : Self.Catalogue.entry) -> found.ref = entry.ref) (first :: second :: rest)
                    | Unknown -> Test.fail_reportf "%S names nothing" phrase
                  in
                  let kinded = kind_word entry.ref.kind ^ " " ^ name in
                  let kinds : Self.Ref.kind list = match entry.ref.kind with Widget | View -> [ Widget; View ] | Thread -> [ Thread; Comment ] | kind -> [ kind ] in
                  let alone = Self.Summoning.resolve map ~within:None Show name in
                  (holds name entries alone || Test.fail_reportf "%S of %s resolves to %s" name (Self.Ref.to_uri entry.ref) (resolved_as alone))
                  && (List.exists (fun other -> named_by other (Self.Names.key kinded)) entries
                     ||
                     let after = Self.Summoning.resolve map ~within:None Show kinded in
                     holds kinded (List.filter (fun (other : Self.Catalogue.entry) -> List.mem other.ref.kind kinds) entries) after
                     || Test.fail_reportf "%S of %s resolves to %s" kinded (Self.Ref.to_uri entry.ref) (resolved_as after)))
                entry.names)
            entries);
      Test.make ~name:"a misspelt name within the bound resolves to the right entry" ~count:(Pbt.count 500)
        ~print:(fun (_, (entry, name, at, edit)) ->
          Printf.sprintf "entry %d, name %d, at %d, %s" entry name at (match edit with `Swap -> "swap" | `Drop -> "drop" | `Change -> "change" | `Add -> "add"))
        Gen.(pair live (quad nat nat nat (oneof_list [ `Swap; `Drop; `Change; `Add ])))
        (fun (live, (picked, named, at, edit)) ->
          let map = mapped live in
          let entries = Self.Catalogue.entries map in
          let long =
            List.concat_map
              (fun (entry : Self.Catalogue.entry) ->
                List.filter_map
                  (fun name ->
                    let key = Self.Names.key name in
                    match String.length key >= 6 && String.for_all (function 'a' .. 'z' | ' ' -> true | _ -> false) key with true -> Some (entry, key) | false -> None)
                  entry.names)
              entries
          in
          assume (long <> []);
          let (entry : Self.Catalogue.entry), key = List.nth long ((picked + named) mod List.length long) in
          let n = String.length key in
          let at = 1 + (at mod (n - 2)) in
          let typo =
            match edit with
            | `Swap -> String.mapi (fun i c -> match i with _ when i = at -> key.[at + 1] | _ when i = at + 1 -> key.[at] | _ -> c) key
            | `Drop -> String.sub key 0 at ^ String.sub key (at + 1) (n - at - 1)
            | `Change -> String.mapi (fun i c -> match (i = at, c) with true, 'q' -> 'z' | true, _ -> 'q' | false, _ -> c) key
            | `Add -> String.sub key 0 at ^ "q" ^ String.sub key at (n - at)
          in
          let kinds = [ "view"; "widget"; "chart"; "layout"; "layer"; "pack"; "session"; "chat"; "goal"; "agent"; "person"; "file"; "diff"; "change"; "comment"; "thread"; "integration"; "setting"; "command"; "evidence"; "card"; "conversation"; "people"; "terminal"; "budget"; "spend" ] in
          let words = String.split_on_char ' ' typo in
          assume (typo <> key && not (String.contains typo ' ' && String.contains key ' ' && List.length words <> List.length (String.split_on_char ' ' key)));
          assume (List.for_all (fun word -> word <> "" && not (List.exists (fun kind -> word = kind || word = kind ^ "s" || Self.Names.distance word kind = 1 || Self.Names.distance word (kind ^ "s") = 1) kinds)) words);
          assume
            (List.for_all
               (fun (other : Self.Catalogue.entry) ->
                 other.ref = entry.ref
                 || List.for_all
                      (fun name ->
                        let other = Self.Names.key name in
                        Self.Names.distance typo other > Self.Names.bound typo
                        && (not (String.starts_with ~prefix:(typo ^ " ") other))
                        && not (Self.Names.bound typo > 0 && String.starts_with ~prefix:typo other))
                      other.names)
               entries);
          let found = Self.Summoning.resolve map ~within:None Show typo in
          match found with
          | Found found when found.ref = entry.ref -> true
          | other -> Test.fail_reportf "%S (from %S of %s) resolves to %s" typo key (Self.Ref.to_uri entry.ref) (resolved_as other));
      Test.make
        ~name:"a pointing word resolves to the focus, else to the last thing named in this conversation, else to the last named anywhere: the first of them the verb can act on"
        ~count:(Pbt.count 500)
        Gen.(
          triple live
            (pair (option nat) (list_size (int_range 0 5) (pair (int_range 1 3) nat)))
            (pair (oneof_list [ "this"; "that"; "it"; "here"; "это"; "его"; "сюда"; "то" ]) (oneof_list Self.Catalogue.[ Show; Move; Hide ])))
        (fun (live, (focused, named), (word, action)) ->
          let entries = Self.Catalogue.entries (mapped live) in
          let pick at = List.nth entries (at mod List.length entries) in
          let focus = Option.map (fun at -> (pick at).ref) focused in
          let op (entry : Self.Catalogue.entry) : Protocol.arrangement_op =
            match entry.ref.kind with
            | View -> Place_view { view = entry.ref.id; dock = Right_dock; layout = None }
            | Widget -> Place_view { view = "widget:" ^ entry.ref.id; dock = Right_dock; layout = None }
            | _ -> Open_object { ref = Self.Ref.to_uri entry.ref }
          in
          let arranged =
            List.map (fun (goal, at) -> (Protocol.Goal_id ("r" ^ string_of_int goal), (pick at).ref, op (pick at))) named
          in
          let map =
            Self.Catalogue.of_live
              (logged (live.bodies @ List.map (fun (goal, _, op) -> Protocol.Goal_arranged { goal; ops = [ op ]; said = ""; before = []; audience = None }) arranged))
              { live.seen with focus }
          in
          let within = Protocol.Goal_id "r1" in
          let newest among = List.rev_map (fun (_, ref, _) -> ref) among in
          let ours, others = List.partition (fun (goal, _, _) -> goal = within) arranged in
          let acts ref = List.exists (fun (entry : Self.Catalogue.entry) -> entry.ref = ref && List.mem action entry.can.acts) (Self.Catalogue.entries map) in
          let wanted = List.find_opt acts (Option.to_list focus @ newest ours @ newest others) in
          match (wanted, Self.Summoning.resolve map ~within:(Some within) action word) with
          | Some ref, Found found -> found.ref = ref || Test.fail_reportf "%s, not %s" (Self.Ref.to_uri found.ref) (Self.Ref.to_uri ref)
          | None, Unknown -> true
          | wanted, found -> Test.fail_reportf "wanted %s, %s" (Option.fold ~none:"nothing" ~some:Self.Ref.to_uri wanted) (resolved_as found));
      Test.make ~name:"a panel named by the self map is summoned, dismissed or moved by its name alone, with no model" ~count:(Pbt.count 500)
        Gen.(
          let map = mapped { bodies = [ Widget_live { widget = Widget_id "SentryIssues"; shape = Card_shape; parts = [] }; Widget_live { widget = Widget_id "Snake"; shape = Card_shape; parts = [] } ]; seen = Self.Catalogue.unseen } in
          let panels =
            List.filter_map
              (fun (entry : Self.Catalogue.entry) ->
                match (entry.ref.kind, entry.where.place) with (View | Widget), Panel { view; dock } -> Some (map, entry, view, dock) | _ -> None)
              (Self.Catalogue.entries map)
          in
          quad (oneof_list panels) (oneof_list [ `Show; `Show_at; `Hide; `Move ]) nat
            (pair (list_size (int_range 0 2) (oneof_list [ "the"; "please"; "panel" ]))
               (oneof_list [ ("left", [ "on"; "the"; "left" ]); ("right", [ "on"; "the"; "right" ]); ("bottom", [ "at"; "the"; "bottom" ]); ("bottom", [ "below" ]); ("right", [ "beside" ]); ("right", [ "справа" ]) ])))
        (fun ((map, (entry : Self.Catalogue.entry), view, dock), verb, at, (fillers, side)) ->
          let name = List.nth entry.names (at mod List.length entry.names) in
          let said =
            match verb with
            | `Show -> String.concat " " ([ "show" ] @ fillers @ [ name ])
            | `Show_at -> String.concat " " ([ "show" ] @ fillers @ [ name ] @ snd side)
            | `Hide -> String.concat " " ([ "hide" ] @ fillers @ [ name ])
            | `Move -> String.concat " " ([ "put" ] @ fillers @ [ name ] @ snd side)
          in
          let wanted : Protocol.dock_side = match fst side with "left" -> Code_dock | "right" -> Right_dock | _ -> Bottom_dock in
          match (verb, Self.Summoning.read map ~within:None said) with
          | `Show, Some (Summoned { ops = [ Place_view { view = placed; dock = into; _ } ]; _ }) -> placed = view && into = dock
          | `Show_at, Some (Summoned { ops = [ Place_view { view = placed; dock = into; _ } ]; _ }) -> placed = view && into = wanted
          | `Hide, Some (Summoned { ops = [ Hide_dock { dock = hidden; _ } ]; _ }) -> hidden = dock
          | `Move, Some (Summoned { ops = [ Place_view { view = placed; dock = into; _ } ]; _ }) -> placed = view && into = wanted
          | _, found ->
              Test.fail_reportf "%s read as %s" said
                (match found with None -> "nothing" | Some (Summoned { said; _ }) -> said | Some (Asked { question; _ }) -> question | Some (Connecting _) -> "connecting" | Some (Defining name) -> "defining " ^ name | Some (Toolchain _) -> "toolchain"));
      Test.make ~name:"“hide it” and “put it on the left” name the panel named last, and nothing without one; a name two panels begin with asks; work is never a summoning"
        ~count:(Pbt.count 200)
        Gen.(
          pair
            (oneof_list [ "explorer"; "terminal"; "widget:Snake"; "test-runs" ])
            (oneof_list [ "fix the bug in lib/sql.ml"; "add a test for unique_by"; "show me why the build fails"; "open a pull request for this"; "make a widget that shows the tests" ]))
        (fun (view, work) ->
          let widgets = [ Protocol.Widget_live { widget = Widget_id "Snake"; shape = Card_shape; parts = [] }; Widget_live { widget = Widget_id "SentryIssues"; shape = Card_shape; parts = [] } ] in
          let bare = mapped { bodies = widgets; seen = Self.Catalogue.unseen } in
          let dock =
            List.find_map
              (fun (entry : Self.Catalogue.entry) -> match entry.where.place with Panel { view = shown; dock } when shown = view -> Some dock | _ -> None)
              (Self.Catalogue.entries bare)
          in
          let goal = Protocol.Goal_id "g7" in
          let named =
            mapped { bodies = widgets @ [ Goal_arranged { goal; ops = [ Place_view { view; dock = Right_dock; layout = None } ]; said = ""; before = []; audience = None } ]; seen = Self.Catalogue.unseen }
          in
          (match Self.Summoning.read named ~within:(Some goal) "hide it" with Some (Summoned { ops = [ Hide_dock { dock = hidden; _ } ]; _ }) -> Some hidden = dock | _ -> false)
          && (match Self.Summoning.read named ~within:(Some goal) "put it on the left" with
             | Some (Summoned { ops = [ Place_view { view = placed; dock = Code_dock; _ } ]; _ }) -> placed = view
             | _ -> false)
          && Self.Summoning.read bare ~within:None "hide it" = None
          && (match Self.Summoning.read bare ~within:None "activate the Sentry panel" with
             | Some (Summoned { ops = [ Place_view { view = "widget:SentryIssues"; _ } ]; _ }) -> true
             | _ -> false)
          && (match Self.Summoning.read bare ~within:None "Show the test runs at the bottom" with
             | Some (Summoned { ops = [ Place_view { view = "test-runs"; dock = Bottom_dock; _ } ]; _ }) -> true
             | _ -> false)
          && (match Self.Summoning.read bare ~within:None "show test" with Some (Asked { choices = [ _; _ ]; _ }) -> true | _ -> false)
          && Self.Summoning.read named ~within:(Some goal) work = None);
      Test.make ~name:"the person's layer names an entry anew, hides one, and adds a pointing word, read from its settings" ~count:(Pbt.count 200)
        ~print:(fun (live, (aliased, hidden)) -> Printf.sprintf "%s; alias %d, hide %d" (shown (mapped live)) aliased hidden)
        Gen.(pair live (pair nat nat))
        (fun (live, (aliased, hidden)) ->
          let entries = Self.Catalogue.entries (mapped live) in
          let aliased = (List.nth entries (aliased mod List.length entries)).ref and hidden = (List.nth entries (hidden mod List.length entries)).ref in
          assume (aliased <> hidden);
          match
            Self.Catalogue.custom_of_json
              (`Assoc
                [
                  ("aliases", `Assoc [ (Self.Ref.to_uri aliased, `List [ `String "Zebra Garden" ]) ]);
                  ("hidden", `List [ `String (Self.Ref.to_uri hidden) ]);
                  ("pointing", `List [ `String "Вот" ]);
                ])
          with
          | Error (`Custom problem) -> Test.fail_reportf "the settings do not read: %s" problem
          | Ok custom ->
              let map = Self.Catalogue.of_live (logged live.bodies) { live.seen with custom; focus = Some aliased } in
              (match Self.Summoning.resolve map ~within:None Show "zebra garden" with Found found -> found.ref = aliased | _ -> false)
              && not (List.exists (fun (entry : Self.Catalogue.entry) -> entry.ref = hidden) (Self.Catalogue.entries map))
              && (match Self.Summoning.resolve map ~within:None Show "вот" with Found found -> found.ref = aliased | _ -> false));
      Test.make ~name:"D32: a misspelt word still reaches what it names, and making a widget with one is still the maker's" ~count:1 Gen.unit (fun () ->
          let map = mapped { bodies = []; seen = Self.Catalogue.unseen } in
          (match Self.Summoning.read map ~within:None "покажи видже" with Some (Summoned { ops = [ Place_view { view = "widgets"; _ } ]; _ }) -> true | _ -> false)
          && (match Self.Summoning.read map ~within:None "show the terminl" with Some (Summoned { ops = [ Place_view { view = "terminal"; _ } ]; _ }) -> true | _ -> false)
          && Self.Summoning.read map ~within:None "сделай видже с todomvc" = None
          && Route.hinted Stock "сделай видже с todomvc" = Workspace { place = Personal; surface = Widget });
      Test.make ~name:"a kind's word with a name or with words of what it shows names one thing, and opens it" ~count:1 Gen.unit (fun () ->
          let map =
            mapped
              {
                bodies =
                  [
                    Goal_created { goal = Goal_id "g1"; text = "Paginate the posts list" };
                    Goal_created { goal = Goal_id "g2"; text = "Triage Sentry" };
                    Agent_spawned { agent = Agent_id "a1"; goal = Goal_id "g2"; parent = None; task = "Look at the newest issue"; title = Some "Sentry issue"; role = None };
                    Person_invited { person = Person_id "p1"; name = "Mira"; colour = "#e0a040"; role = Guest };
                    Comment_added
                      { comment = Comment_id "c1"; thread = None; target = In_file { path = "README.md"; room = "README.md"; anchor = ""; head = ""; quote = "" }; author = Person_id "p1"; text = "Say what it does first" };
                  ];
                seen = Self.Catalogue.unseen;
              }
          in
          (match Self.Summoning.read map ~within:None "покажи агента Sentry issue" with
          | Some (Summoned { ops = [ Open_object { ref = "teaide:goal/g2" }; Open_object { ref = "teaide:agent/a1" } ]; _ }) -> true
          | _ -> false)
          && (match Self.Summoning.read map ~within:None "открой сессию posts" with Some (Summoned { ops = [ Open_object { ref = "teaide:goal/g1" } ]; _ }) -> true | _ -> false)
          && match Self.Summoning.read map ~within:None "show Mira's comment" with
             | Some (Summoned { ops = [ Open_object { ref = "teaide:file/README.md" }; Open_object { ref = "teaide:comment/c1" } ]; _ }) -> true
             | _ -> false);
      Test.make
        ~name:
          "words name a machine with no model: connect to it, open it, ask what is open on it; this machine is never connected \
           to; words about the toolchain ask which it is or name a switch to use"
        ~count:(Pbt.count 200)
        Gen.(
          pair
            (oneof_weighted
               [
                 (4, map2 (fun head tail -> head ^ tail) (string_size ~gen:(char_range 'a' 'z') (int_range 3 7)) (oneof_list [ ""; "-box"; "2" ]));
                 (1, oneof_list [ "and"; "server"; "host"; "read"; "write"; "edit"; "over"; "access" ]);
               ])
            (oneof_list [ `Connect; `Connect_ru; `Ask; `Open; `Open_ru; `Looked; `Looked_ru; `Path; `Here; `Raw; `Folder; `Which; `Which_ru; `Use; `Use_ru ]))
        (fun (alias, said) ->
          let map =
            mapped
              {
                bodies = [];
                seen = { Self.Catalogue.unseen with machines = [ { alias = "laptop"; reach = Here }; { alias; reach = Known } ] };
              }
          in
          let words, wanted =
            match said with
            | `Connect -> ("connect to " ^ alias, `Connects (Self.Summoning.Named alias, None, Protocol.Machine_reads))
            | `Connect_ru -> ("подключись к " ^ alias ^ " по ssh", `Connects (Named alias, None, Machine_reads))
            | `Ask -> ("подключи меня по ssh", `Connects (Unnamed, None, Machine_reads))
            | `Path -> ("connect to " ^ alias ^ " ~/api with write access", `Connects (Named alias, Some "~/api", Machine_writes))
            | `Raw -> ("connect to deploy@" ^ alias ^ ".example.org over ssh", `Connects (Named ("deploy@" ^ alias ^ ".example.org"), None, Machine_reads))
            | `Open -> ("open the " ^ alias ^ " machine", `Opens ("teaide:machine/" ^ alias))
            | `Open_ru -> ("открой машину " ^ alias, `Opens ("teaide:machine/" ^ alias))
            | `Looked -> ("what is open on " ^ alias, `Opens ("teaide:machine/" ^ alias))
            | `Looked_ru -> ("что открыто на " ^ alias, `Opens ("teaide:machine/" ^ alias))
            | `Here -> ("connect to this machine", `Nothing)
            | `Folder -> ("open ~/api on the " ^ alias ^ " machine", `Connects (Named alias, Some "~/api", Machine_reads))
            | `Which -> ("which toolchain does this project use?", `Toolchain Self.Summoning.Which_toolchain)
            | `Which_ru -> ("какой тулчейн?", `Toolchain Which_toolchain)
            | `Use -> ("use opam switch " ^ alias, `Toolchain (Use_switch alias))
            | `Use_ru -> ("используй свитч " ^ alias, `Toolchain (Use_switch alias))
          in
          match (Self.Summoning.read map ~within:None words, wanted) with
          | Some (Connecting { machine; path; access }), `Connects (named, at, granted) when machine = named && path = at && access = granted -> true
          | Some (Summoned { ops = [ Open_object { ref } ]; _ }), `Opens wanted when ref = wanted -> true
          | None, `Nothing -> true
          | Some (Toolchain toolchain), `Toolchain wanted when toolchain = wanted -> true
          | found, _ ->
              Test.fail_reportf "%S read as %s" words
                (match found with
                | None -> "nothing"
                | Some (Summoned { said; _ }) -> "summoned " ^ said
                | Some (Asked { question; _ }) -> "asked " ^ question
                | Some (Connecting { machine = Named named; path; _ }) -> "connecting to " ^ named ^ " at " ^ Option.value ~default:"-" path
                | Some (Connecting { machine = Unnamed; _ }) -> "connecting to an unnamed machine"
                | Some (Defining name) -> "defining " ^ name
                | Some (Toolchain Which_toolchain) -> "which toolchain"
                | Some (Toolchain (Use_switch name)) -> "use switch " ^ name));
      Test.make ~name:"words ask where a name is defined with no model, in English and Russian, keeping its case" ~count:(Pbt.count 200)
        Gen.(
          pair
            (map2 (fun head tail -> head ^ tail) (oneof_list [ "parse"; "Index.b"; "Repo_map.drawn"; "x"; "Code.Index.built" ]) (string_size ~gen:(oneof_list [ 'a'; 'Z'; '_'; '9' ]) (int_range 0 4)))
            (oneof_list [ "where is %s defined?"; "Where's `%s` defined"; "find the definition of %s"; "go to definition of %s"; "найди определение %s"; "где определён %s"; "Где %s определена?" ]))
        (fun (name, phrase) ->
          let words = Printf.sprintf (Scanf.format_from_string phrase "%s") name in
          match Self.Summoning.read (mapped { bodies = []; seen = Self.Catalogue.unseen }) ~within:None words with
          | Some (Defining found) when found = name -> true
          | _ -> Test.fail_reportf "%S did not ask for %s" words name);
      Test.make ~name:"the model's slice of the map is bounded and the same bytes for the same map, and holds what the words name" ~count:(Pbt.count 300)
        ~print:(fun (live, phrase) -> phrase ^ " in " ^ shown (mapped live))
        Gen.(pair live (oneof_list [ "put Sentry issues next to the diff"; "открой терминал с тестами"; "the chart with failing deploys"; "вернись к треду про индекс"; "Mira's notes"; "x" ]))
        (fun (live, phrase) ->
          let map = mapped live in
          let slice = Self.Slice.chosen map phrase in
          let again = Self.Slice.chosen (mapped live) phrase in
          let text = Self.Slice.text slice in
          (String.length text <= Self.Slice.bound || Test.fail_reportf "%d bytes" (String.length text))
          && (text = Self.Slice.text again || Test.fail_reportf "two slices of one map differ")
          && List.for_all (fun ref -> List.exists (fun (entry : Self.Catalogue.entry) -> entry.ref = ref) (Self.Catalogue.entries map)) (Self.Slice.refs slice)
          && List.length (String.split_on_char '\n' text) = max 1 (List.length (Self.Slice.refs slice)));
      Test.make ~name:"a model answer naming a ref outside the slice is refused, one naming a ref of the slice is read" ~count:(Pbt.count 300)
        Gen.(triple live nat (oneof_list [ `Act; `Ask ]))
        (fun (live, at, shape) ->
          let map = mapped live in
          let slice = Self.Slice.chosen map "show the sentry chart with deploys or the terminal" in
          let outside =
            List.filter (fun (entry : Self.Catalogue.entry) -> not (List.mem entry.ref (Self.Slice.refs slice))) (Self.Catalogue.entries map)
            |> List.map (fun (entry : Self.Catalogue.entry) -> Self.Ref.to_uri entry.ref)
            |> fun refs -> refs @ [ "teaide:file/not-in-the-slice.md"; "teaide:widget/Nowhere" ]
          in
          let uri = List.nth outside (at mod List.length outside) in
          let inside = List.map Self.Ref.to_uri (Self.Slice.refs slice) in
          let answer =
            match (shape, inside) with
            | `Act, _ | `Ask, [] -> Printf.sprintf "```json\n{\"ref\": %S, \"verb\": \"show\"}\n```" uri
            | `Ask, first :: _ -> Printf.sprintf "{\"ask\": \"Which one?\", \"refs\": [%S, %S]}" first uri
          in
          (match Self.Slice.read slice ~said:"show it" answer with
          | Error (`Slice (Self.Slice.Outside named)) -> named = uri
          | Error (`Slice refusal) -> Test.fail_reportf "%s: %s" answer (Self.Slice.explained refusal)
          | Ok _ -> Test.fail_reportf "%s was read" answer)
          && List.for_all
               (fun uri ->
                 match Self.Slice.read slice ~said:"show it" (Printf.sprintf "{\"ref\": %S, \"verb\": \"show\"}" uri) with
                 | Ok (Named _) | Error (`Slice (Unfit _)) -> true
                 | Ok _ | Error (`Slice (Outside _ | Unreadable _)) -> Test.fail_reportf "%s inside the slice is not read" uri)
               inside);
      Test.make ~name:"an agent's ui handle never lists, resolves or finds a kind the person's layer hides from agents" ~count:(Pbt.count 300)
        Gen.(pair live (list_size (int_range 0 6) (oneof_list Self.Ref.kinds)))
        (fun (live, allowed) ->
          match Self.Catalogue.custom_of_json (`Assoc [ ("agents", `List (List.map (fun kind -> `String (Self.Ref.word kind)) allowed)) ]) with
          | Error (`Custom problem) -> Test.fail_reportf "the layer does not read: %s" problem
          | Ok custom ->
              let map = Self.Catalogue.of_live (logged live.bodies) { live.seen with custom } in
              let handle = Self.Catalogue.for_agents map ~shown:(fun _ -> true) in
              let kinds json =
                match json with
                | `Assoc fields ->
                    List.concat_map
                      (fun (_, value) ->
                        match value with
                        | `List entries -> List.filter_map (function `Assoc entry -> (match List.assoc_opt "kind" entry with Some (`String kind) -> Some kind | _ -> None) | _ -> None) entries
                        | `Assoc entry -> (match List.assoc_opt "kind" entry with Some (`String kind) -> [ kind ] | _ -> [])
                        | _ -> [])
                      fields
                | _ -> []
              in
              let seen = List.map Self.Ref.word allowed in
              let fits result = match result with Ok json -> List.for_all (fun kind -> List.mem kind seen) (kinds json) | Error _ -> true in
              fits (Self.Directory.answered handle (List { kind = None }))
              && List.for_all (fun kind -> fits (Self.Directory.answered handle (List { kind = Some (One kind) }))) Self.Ref.kinds
              && List.for_all
                   (fun (entry : Self.Catalogue.entry) ->
                     let read tool argument text =
                       match Integration.Offer.read Self.Directory.offers ~tool (`Assoc [ (argument, `String text) ]) with
                       | Ok (Read read) -> fits (Self.Directory.answered handle read)
                       | Ok (Open _) -> false
                       | Error (`Offer (Malformed _)) -> String.trim text = ""
                       | Error (`Offer (Unoffered _)) -> false
                     in
                     read "resolve" "words" entry.title && read "entry" "ref" (Self.Ref.to_uri entry.ref))
                   (Self.Catalogue.entries map));
      Test.make ~name:"terminals, Ask threads and budgets are in the map, and the words for them open them with no model" ~count:1 Gen.unit (fun () ->
          let map =
            Self.Catalogue.of_live
              (logged
                 [
                   Goal_created { goal = Goal_id "g1"; text = "Paginate the posts list" };
                   Goal_launched { goal = Goal_id "g1"; budget = 40000; branch = ""; model = "replay" };
                   Agent_spawned { agent = Agent_id "a1"; goal = Goal_id "g1"; parent = None; task = "Paginate"; title = None; role = None };
                   Budget_tick
                     { agent = Agent_id "a1"; input_tokens = 3000; output_tokens = 200; counted = None; cached_tokens = Some 1000; written_tokens = None; model = None; step = None; over = None };
                   Question_asked { question = Question_id "k1"; text = "How is the code index kept on disk?"; items = []; conversation = Some (Conversation_id "v1"); turn = None };
                   Question_asked { question = Question_id "k2"; text = "Why is the build slow?"; items = []; conversation = Some (Conversation_id "v2"); turn = None };
                 ])
              {
                Self.Catalogue.unseen with
                terminals =
                  [
                    { id = "t1"; title = "zsh"; command = None; cwd = "."; run = Runs };
                    { id = "t2"; title = "zsh"; command = None; cwd = "test"; run = Runs };
                  ];
                focus = Self.Ref.make File "README.md";
                arranged = { layout = Some "Agents"; placed = [ ("room", "the right dock of Agents") ] };
                layouts = [ "Agents"; "Diff" ];
              }
          in
          let opened words = match Self.Summoning.read map ~within:None words with Some (Summoned { ops; _ }) -> ops | _ -> [] in
          let said words = match Self.Summoning.read map ~within:None words with Some (Summoned { said; ops = []; _ }) -> said | _ -> "" in
          (match opened "открой терминал с тестами" with
          | [ Place_view { view = "terminal"; dock = Bottom_dock; _ }; Open_object { ref = "teaide:terminal/t2" } ] -> true
          | ops -> Test.fail_reportf "the terminal with tests: %d ops" (List.length ops))
          && (match opened "вернись к треду про индекс" with
             | [ Place_view { view = "threads"; _ }; Open_object { ref = "teaide:thread/v1" } ] -> true
             | ops -> Test.fail_reportf "the thread about the index: %d ops" (List.length ops))
          && (match Self.Summoning.read map ~within:None "покажи бюджет" with
             | Some (Summoned { ops = [ Place_view { view = "settings"; _ }; Open_object { ref = "teaide:budget/today" } ]; said; _ }) ->
                 String.starts_with ~prefix:"Today's spend: spent today: 2,300 tokens" said || Test.fail_reportf "the budget says %S" said
             | _ -> Test.fail_reportf "покажи бюджет opens nothing")
          && List.for_all
               (fun words ->
                 let listed = said words in
                 List.for_all
                   (fun part -> Self.Names.words part |> List.for_all (fun word -> List.mem word (Self.Names.words listed)))
                   [ "Agents (layout, shown now)"; "README.md (file, in the editor)"; "Review room (view, the right dock of Agents)"; "zsh (terminal, running in test)" ]
                 || Test.fail_reportf "%S lists %S" words listed)
               [ "что у меня открыто"; "what is open"; "what's open?" ]);
      Test.make ~name:"the model's answer to “put Sentry issues next to the diff” places the widget beside the diff in the Diff layout" ~count:1 Gen.unit (fun () ->
          let map =
            mapped { bodies = [ Widget_live { widget = Widget_id "SentryIssues"; shape = Card_shape; parts = [] } ]; seen = { Self.Catalogue.unseen with layouts = [ "Agents"; "Diff" ] } }
          in
          let words = "put Sentry issues next to the diff" in
          let slice = Self.Slice.chosen map words in
          Self.Summoning.read map ~within:None words = None
          && List.mem "teaide:widget/SentryIssues" (List.map Self.Ref.to_uri (Self.Slice.refs slice))
          && List.mem "teaide:layout/Diff" (List.map Self.Ref.to_uri (Self.Slice.refs slice))
          &&
          match
            Self.Slice.read slice ~said:words "{\"ref\": \"teaide:widget/SentryIssues\", \"verb\": \"move\", \"side\": \"right\", \"layout\": \"teaide:layout/Diff\"}"
          with
          | Ok (Named { ops = [ Switch_layout { layout = "Diff" }; Place_view { view = "widget:SentryIssues"; dock = Right_dock; layout = Some "Diff" } ]; _ }) -> true
          | Ok _ -> Test.fail_reportf "other ops"
          | Error (`Slice refusal) -> Test.fail_reportf "%s" (Self.Slice.explained refusal));
      Test.make ~name:"a log that installs a widget anew thousands of times maps as one that installed it once" ~count:1 Gen.unit (fun () ->
          let installed at =
            [
              Protocol.Widget_installed { widget = Widget_id "SentryIssues"; title = "Sentry issues"; source = "git"; path = Some "SentryIssues.elm"; config = None };
              Widget_live { widget = Widget_id ("Widget" ^ string_of_int (at mod 40)); shape = Card_shape; parts = [] };
            ]
          in
          let entries times =
            Self.Catalogue.entries (Self.Catalogue.of_live (logged (List.concat_map installed (List.init times Fun.id))) Self.Catalogue.unseen)
          in
          entries 40 = entries 30_000);
    ]
