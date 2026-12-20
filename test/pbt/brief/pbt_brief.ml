open QCheck2

let parts = [ "query"; "tree"; "branch"; "status"; "schema"; "table"; "lint"; "deploy"; "metric"; "invoice"; "ticket"; "sprint"; "board"; "graph" ]
let prose = [ "the"; "every"; "latest"; "rows"; "of"; "a"; "project"; "with"; "its"; "owner"; "answer"; "kept"; "in"; "order" ]

let call_name = Gen.(map (fun words -> String.concat "" (List.mapi (fun at word -> if at = 0 then word else String.capitalize_ascii word) words)) (list_size (int_range 1 3) (oneof_list parts)))

let shape =
  Gen.(
    sized_size (int_range 0 3)
      (fix (fun self depth ->
           let leaf = oneof_list Integration.Schema.[ Text; Whole; Truth ] in
           match depth with
           | 0 -> leaf
           | _ ->
               oneof_weighted
                 [
                   (2, leaf);
                   (1, map (fun shape -> Integration.Schema.Many shape) (self (depth - 1)));
                   ( 3,
                     map
                       (fun keys ->
                         Integration.Schema.Fields
                           (List.map (fun key -> { Integration.Schema.key; need = Required; shape = Text }) (List.sort_uniq compare keys)))
                       (list_size (int_range 1 4) (oneof_list [ "path"; "owner"; "count"; "line"; "title"; "state" ])) );
                 ])))

(** A generated integration module: its name and its tools, each with its call, whether it reads, its doc and its
    answer. *)
type made = { module_name : string; tools : (string * Integration.Client.access * string * Integration.Schema.t option) list }

let integration =
  Gen.(
    map2
      (fun module_name tools ->
        {
          module_name;
          tools = List.fold_left (fun kept ((call, _, _, _) as tool) -> if List.exists (fun (seen, _, _, _) -> seen = call) kept then kept else kept @ [ tool ]) [] tools;
        })
      (oneof_list [ "Tracker"; "Ledger"; "Planner"; "Warehouse" ])
      (list_size (int_range 1 6)
         (quad call_name (oneof_list Integration.Client.[ Reads; Changes ]) (map (String.concat " ") (list_size (int_range 2 8) (oneof_list (prose @ parts)))) (option shape))))

let source { module_name; tools } =
  let open Elm_source in
  let lower = String.lowercase_ascii module_name in
  let typed =
    Integration.Typed.declared
      (List.filter_map (fun (call, access, _, answer) -> Option.map (fun answer -> { Integration.Typed.call; access; answer }) answer) tools)
  in
  let message = Type.Variable (Lower.known "msg") and encode_value = Build.named ~qualifier:"Encode" "Value" [] and decode_value = Build.named ~qualifier:"Decode" "Value" [] in
  let functions =
    List.concat_map
      (fun (call, (access : Integration.Client.access), about, _) ->
        let action =
          Declaration.Value
            {
              doc =
                Some
                  (about ^ "\n\n"
                  ^ (match access with Reads -> "Only reads." | Changes -> "Changes data: a person confirms the call.")
                  ^ "\nArguments (Encode.object):\n    none");
              annotation = Some (Type.Function (encode_value, Build.named "Task" [ Build.named "String" []; decode_value ]));
              name = Lower.known call;
              arguments = [ Build.bound "arguments" ];
              body = Build.apply (Build.value "Elm.Kernel.Agent" "call") [ String (lower ^ "." ^ call); Build.variable "arguments" ];
            }
        in
        let feed =
          Declaration.Value
            {
              doc = Some ("Live data of " ^ call ^ ": it arrives again whenever it changes.");
              annotation = Some (Build.arrows [ encode_value; Type.Function (decode_value, message) ] (Build.named "Sub" [ message ]));
              name = Lower.known (call ^ "Feed");
              arguments = [ Build.bound "arguments"; Build.bound "toMsg" ];
              body = Build.apply (Build.value "Live" "listen") [ String ("mcp:" ^ lower ^ "/" ^ call); Build.variable "toMsg" ];
            }
        in
        match access with Reads -> [ (call, action); (call ^ "Feed", feed) ] | Changes -> [ (call, action) ])
      tools
  in
  File.print
    {
      name = Module_name.known module_name;
      exposing =
        (match List.map (fun (name, _) -> Exposing.Value (Lower.known name)) functions @ typed.exposed with
        | [] -> Everything
        | first :: rest -> Only (first, rest));
      doc = Some (module_name ^ " (Code): the integration's calls over MCP.");
      imports =
        [
          Build.import ~exposing:(Only (Build.exposed_type "Task", [])) "Agent";
          Build.import ~exposing:(Only (Build.exposed_type "Feed", [])) "Feed";
          Build.import ~alias:"Decode" "Json.Decode";
          Build.import ~alias:"Encode" "Json.Encode";
          Build.import "Live";
        ];
      declarations =
        List.map snd functions
        @ (match typed.exposed with [] -> [] | _ :: _ -> (Declaration.Comment "Typed answers" :: typed.outline) @ typed.coders);
    }

let catalogue =
  Gen.map
    (fun made ->
      let made = List.fold_left (fun kept one -> if List.exists (fun seen -> seen.module_name = one.module_name) kept then kept else kept @ [ one ]) [] made in
      ( made,
        Brief.Catalogue.make
          ~primitives:[ Widgets.Library.widget; Widgets.Library.action; Widgets.Library.feed; Widgets.Library.auto ]
          ~modules:
            (List.map
               (fun one ->
                 let rec before = function [] -> [] | line :: _ when line = Integration.Typed.coders_heading -> [] | line :: rest -> line :: before rest in
                 String.concat "\n" (before (String.split_on_char '\n' (source one))))
               made) ))
    (Gen.list_size (Gen.int_range 1 4) integration)

let ask = Gen.(map (String.concat " ") (list_size (int_range 0 7) (oneof_list (parts @ prose @ [ "cli"; "files"; "test/*.sql"; "сделай"; "виджет"; "коммиты"; "widget"; "make" ]))))

let contains piece whole =
  let n = String.length piece in
  let rec at i = i + n <= String.length whole && (String.sub whole i n = piece || at (i + 1)) in
  at 0

let section name text =
  let opening = "```elm\nmodule " ^ name ^ "\n" in
  let n = String.length opening in
  let rec start i = if i + n > String.length text then None else if String.sub text i n = opening then Some (i + n) else start (i + 1) in
  Option.fold ~none:""
    ~some:(fun from ->
      let rec stop i = if i + 4 > String.length text then String.length text else if String.sub text i 4 = "\n```" then i else stop (i + 1) in
      String.sub text from (stop from - from))
    (start 0)

let chosen choice = (choice : Brief.Choice.t :> Brief.Tool.t list)

let () =
  Pbt.run
    [
      Test.make ~name:"brief: every declaration a chosen tool needs is in what the ask needs, the primitives in the stable part" ~count:(Pbt.count 200)
        Gen.(pair catalogue ask)
        (fun ((_, catalogue), ask) ->
          let choice = Brief.Choice.asked catalogue ask in
          let brief = Brief.made catalogue choice in
          List.for_all
            (fun (tool : Brief.Tool.t) ->
              tool.declarations <> [] && List.for_all (fun (declaration : Brief.Elm.declaration) -> contains declaration.interface (section tool.module_name brief.asked)) tool.declarations)
            (chosen choice)
          && List.for_all
               (fun source ->
                 Option.fold ~none:false
                   ~some:(fun (elm : Brief.Elm.t) -> List.for_all (fun (declaration : Brief.Elm.declaration) -> contains declaration.interface brief.stable) elm.declarations)
                   (Brief.Elm.parse source))
               [ Widgets.Library.widget; Widgets.Library.action; Widgets.Library.feed; Widgets.Library.auto ]);
      Test.make ~name:"brief: nothing of a tool it did not choose, and no tool at all in the stable part" ~count:(Pbt.count 200)
        ~print:(fun ((made, _), ask) -> ask ^ "\n" ^ String.concat "\n=====\n" (List.map source made))
        Gen.(pair catalogue ask)
        (fun ((_, catalogue), ask) ->
          let choice = Brief.Choice.asked catalogue ask in
          let brief = Brief.made catalogue choice in
          let needed = List.concat_map (fun (tool : Brief.Tool.t) -> tool.declarations) (chosen choice) in
          List.for_all
            (fun (tool : Brief.Tool.t) ->
              List.for_all
                (fun (declaration : Brief.Elm.declaration) ->
                  (not (contains declaration.interface brief.stable))
                  && (List.memq declaration needed || not (contains declaration.interface (section tool.module_name brief.asked))))
                tool.declarations)
            (Brief.Catalogue.tools catalogue));
      Test.make ~name:"brief: the stable part is the same whatever the ask" ~count:(Pbt.count 200)
        Gen.(triple catalogue ask ask)
        (fun ((_, catalogue), one, other) ->
          (Brief.made catalogue (Brief.Choice.asked catalogue one)).stable = (Brief.made catalogue (Brief.Choice.asked catalogue other)).stable);
      Test.make ~name:"brief: an ask in a tool's own words chooses it, unless eight others share every word" ~count:(Pbt.count 300) catalogue
        (fun (_, catalogue) ->
          let tools = Brief.Catalogue.tools catalogue in
          let words (tool : Brief.Tool.t) =
            let out = ref [] and run = Buffer.create 8 in
            String.iter
              (fun c ->
                if c >= 'A' && c <= 'Z' then (
                  if Buffer.length run > 0 then out := Buffer.contents run :: !out;
                  Buffer.clear run);
                Buffer.add_char run (Char.lowercase_ascii c))
              tool.name;
            if Buffer.length run > 0 then out := Buffer.contents run :: !out;
            List.rev !out
          in
          List.for_all
            (fun (tool : Brief.Tool.t) ->
              List.memq tool (chosen (Brief.Choice.asked catalogue (String.concat " " (words tool))))
              || List.length (List.filter (fun (other : Brief.Tool.t) -> other != tool && List.for_all (fun word -> List.mem word (words other)) (words tool)) tools) >= 8)
            tools);
      Test.make ~name:"D84: run 2's words and the dogfood's g71 words choose Terminal's runCommand beside a database integration's tables" ~count:1
        Gen.(pure ())
        (fun () ->
          let catalogue =
            Brief.Catalogue.make ~primitives:[]
              ~modules:
                (List.map source
                   [
                     {
                       module_name = "Terminal";
                       tools =
                         [
                           ("runCommand", Changes, "Run a shell command (/bin/sh -c) in the project root.", None);
                           ("listTasks", Reads, "Project tasks: dune build/test, npm scripts from package.json, make targets from the Makefile.", None);
                         ];
                     };
                     {
                       module_name = "Postgres";
                       tools =
                         [
                           ("listTables", Reads, "The tables of the database's schema.", None);
                           ("query", Reads, "Rows of a read-only SQL query on the database.", None);
                           ("describeTable", Reads, "The columns of one table of the database.", None);
                         ];
                     };
                     {
                       module_name = "Github";
                       tools = [ ("listIssues", Reads, "Issues of a repository.", None); ("getFileContents", Reads, "A file of a repository.", None) ];
                     };
                   ])
          in
          List.for_all
            (fun ask ->
              List.exists (fun (tool : Brief.Tool.t) -> tool.module_name = "Terminal" && tool.name = "runCommand") (Brief.Choice.asked catalogue ask :> Brief.Tool.t list)
              || Test.fail_reportf "%S does not choose Terminal.runCommand" ask)
            [
              "A widget that connects to a local SQLite database and shows its tables. The database is /tmp/run3/shop.db";
              "можешь сделать виджет чтобы можно было подключиться к локальной бд и видеть таблицы";
            ]);
      Test.make ~name:"brief: a module's name shows all of its tools, Module.tool that tool, and other names nothing" ~count:(Pbt.count 200) catalogue
        (fun (made, catalogue) ->
          let tools = Brief.Catalogue.tools catalogue in
          List.for_all
            (fun one ->
              let whole = chosen (Brief.Choice.widened catalogue [ one.module_name ] (Brief.Choice.asked catalogue "")) in
              List.length whole = List.length (List.filter (fun (tool : Brief.Tool.t) -> tool.module_name = one.module_name) tools)
              && List.for_all
                   (fun (call, _, _, _) ->
                     let named = chosen (Brief.Choice.widened catalogue [ one.module_name ^ "." ^ call; "Nowhere.at"; "Nowhere" ] (Brief.Choice.asked catalogue "")) in
                     List.length named = 1 && List.for_all (fun (tool : Brief.Tool.t) -> tool.name = call && tool.module_name = one.module_name) named)
                   one.tools)
            made);
      Test.make ~name:"brief: an ask that names a module (\"from Ledger\") chooses up to eight of its tools and none of another's" ~count:(Pbt.count 300)
        ~print:(fun ((made, _), ask, at) -> ask ^ " @" ^ string_of_int at ^ "\n" ^ String.concat "\n=====\n" (List.map source made))
        Gen.(triple catalogue ask (int_range 0 3))
        (fun ((made, catalogue), ask, at) ->
          let one = List.nth made (at mod List.length made) in
          let choice = chosen (Brief.Choice.asked catalogue (ask ^ " from " ^ one.module_name)) in
          choice <> [] && List.length choice <= 8 && List.for_all (fun (tool : Brief.Tool.t) -> tool.module_name = one.module_name) choice);
      Test.make ~name:"brief: what a model's Show line lists reads back, and what is shown are the tools added" ~count:(Pbt.count 200)
        Gen.(pair catalogue (list_size (int_range 0 4) (oneof_list (parts @ [ "Tracker"; "Ledger.query"; "`Planner.tree`" ]))))
        (fun ((_, catalogue), names) ->
          let read = Brief.requested ("I need more first.\nShow: " ^ String.concat ", " names ^ "\n") in
          let earlier = Brief.Choice.asked catalogue "" in
          let later = Brief.Choice.widened catalogue read earlier in
          let added = Brief.Choice.added ~earlier ~later in
          read = List.map (fun name -> String.trim (String.map (fun c -> if c = '`' then ' ' else c) name)) names
          && List.for_all
               (fun (tool : Brief.Tool.t) -> List.for_all (fun (declaration : Brief.Elm.declaration) -> contains declaration.interface (section tool.module_name (Brief.shown added))) tool.declarations)
               (chosen added));
      Test.make ~name:"brief: reading any text as an Elm module never fails, and a text without a module line is none" ~count:(Pbt.count 300) Pbt.utf8 (fun text ->
          match Brief.Elm.parse text with
          | None -> not (List.exists (fun line -> String.starts_with ~prefix:"module " line) (String.split_on_char '\n' text))
          | Some _ -> true);
    ]
