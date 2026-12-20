module Elm = struct
  type declaration = { name : string; interface : string; mentions : string list; fields : string list }
  type t = { name : string; about : string; declarations : declaration list }

  (** A run of lines at a module's top level: its module line, a doc comment, or a declaration's code. *)
  type item = Header of string list | Doc of string list | Code of string list

  (** What a declaration declares. *)
  type kind = Alias | Custom | Function

  (** A declaration while the module is read: its doc comment, its signature lines and the rest of its code. *)
  type read = { kind : kind; called : string; doc : string list; signature : string list; code : string list }

  let parse ?until source =
    let lines =
      let all = String.split_on_char '\n' source in
      Option.fold ~none:all
        ~some:(fun marker ->
          let rec before = function [] -> [] | line :: _ when String.trim line = marker -> [] | line :: rest -> line :: before rest in
          before all)
        until
    in
    let contains piece whole =
      let n = String.length piece in
      let rec at i = i + n <= String.length whole && (String.sub whole i n = piece || at (i + 1)) in
      at 0
    in
    let top line = String.length line > 0 && line.[0] <> ' ' && line.[0] <> '\t' in
    let rec comment taken = function
      | [] -> (List.rev taken, [])
      | line :: rest -> ( match contains "-}" line with true -> (List.rev (line :: taken), rest) | false -> comment (line :: taken) rest)
    in
    let rec indented taken = function
      | line :: rest when not (top line) -> indented (line :: taken) rest
      | rest ->
          let rec unpadded = function "" :: rest -> unpadded rest | kept -> kept in
          (List.rev (unpadded (List.map (fun line -> if String.trim line = "" then "" else line) taken)), rest)
    in
    let rec items acc = function
      | [] -> List.rev acc
      | line :: _ as here when String.starts_with ~prefix:"{-|" line ->
          let taken, rest = comment [] here in
          items (Doc taken :: acc) rest
      | line :: _ as here when String.starts_with ~prefix:"{-" line -> items acc (snd (comment [] here))
      | line :: rest when String.trim line = "" || String.starts_with ~prefix:"--" line || not (top line) -> items acc rest
      | line :: rest when String.starts_with ~prefix:"import " line -> items acc (snd (indented [] rest))
      | line :: rest when String.starts_with ~prefix:"module " line ->
          let taken, rest = indented [ line ] rest in
          items (Header taken :: acc) rest
      | line :: rest ->
          let taken, rest = indented [ line ] rest in
          items (Code taken :: acc) rest
    in
    let words line = List.filter (( <> ) "") (String.split_on_char ' ' (String.trim line)) in
    let found = items [] lines in
    Option.map
      (fun header ->
        let joined = String.concat " " header in
        let name = match words joined with _ :: name :: _ -> name | _ -> "" in
        let exposed =
          match String.index_opt joined '(' with
          | None -> `Every
          | Some opened ->
              let inside = String.sub joined (opened + 1) (Option.value ~default:(String.length joined) (String.rindex_opt joined ')') - opened - 1) in
              let listed = List.map String.trim (String.split_on_char ',' inside) in
              if List.mem ".." listed then `Every else `Listed listed
        in
        let shown called = match exposed with `Every -> true | `Listed listed -> List.exists (fun item -> item = called || item = called ^ "(..)") listed in
        let opened called = match exposed with `Every -> true | `Listed listed -> List.mem (called ^ "(..)") listed in
        let about, rest =
          let rec after = function Header _ :: Doc doc :: rest -> (doc, rest) | Header _ :: rest -> ([], rest) | _ :: rest -> after rest | [] -> ([], []) in
          after found
        in
        let text doc =
          let body = String.trim (String.concat "\n" doc) in
          let body = if String.starts_with ~prefix:"{-|" body then String.sub body 3 (String.length body - 3) else body in
          let body = if String.ends_with ~suffix:"-}" body then String.sub body 0 (String.length body - 2) else body in
          String.trim body
        in
        let read =
          List.fold_left
            (fun (acc, doc) item ->
              match item with
              | Header _ -> (acc, doc)
              | Doc lines -> (acc, lines)
              | Code [] -> (acc, [])
              | Code (first :: _ as code) -> (
                  let kind, called =
                    match words first with
                    | "type" :: "alias" :: called :: _ -> (Alias, called)
                    | "type" :: called :: _ -> (Custom, called)
                    | "port" :: called :: _ -> (Function, called)
                    | called :: _ -> (Function, called)
                    | [] -> (Function, "")
                  in
                  let part = match String.starts_with ~prefix:(called ^ " :") first with true -> `Signature | false -> `Body in
                  match (acc, kind, part) with
                  | ({ kind = Function; called = known; _ } as last) :: before, Function, `Signature when known = called -> ({ last with signature = code } :: before, [])
                  | ({ kind = Function; called = known; _ } as last) :: before, Function, `Body when known = called -> ({ last with code = last.code @ code } :: before, [])
                  | _, _, `Signature -> ({ kind; called; doc; signature = code; code = [] } :: acc, [])
                  | _, _, `Body -> ({ kind; called; doc; signature = []; code } :: acc, [])))
            ([], []) rest
          |> fst |> List.rev
        in
        let identifiers text =
          let tokens = ref [] and token = Buffer.create 16 in
          let flush () =
            if Buffer.length token > 0 then tokens := Buffer.contents token :: !tokens;
            Buffer.clear token
          in
          String.iter (fun c -> match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '.' -> Buffer.add_char token c | _ -> flush ()) text;
          flush ();
          List.rev !tokens
        in
        let declarations =
          List.filter_map
            (fun { kind; called; doc; signature; code } ->
              match (called, shown called) with
              | "", _ | _, false -> None
              | _, true ->
                  let shape =
                    match (kind, signature, code) with
                    | Alias, _, _ -> code
                    | Custom, _, _ when opened called -> code
                    | Custom, _, first :: _ | Function, [], first :: _ ->
                        [ String.trim (match String.index_opt first '=' with Some at -> String.sub first 0 at | None -> first) ]
                    | (Custom | Function), _, [] | Function, _ :: _, _ -> signature
                  in
                  let shaped = String.concat "\n" shape in
                  let mentions =
                    List.sort_uniq compare
                      (List.filter (fun token -> token.[0] >= 'A' && token.[0] <= 'Z' && not (String.contains token '.') && token <> called) (identifiers shaped))
                  in
                  let fields =
                    match kind with
                    | Alias ->
                        List.sort_uniq compare
                          (List.filter_map
                             (fun piece -> match words piece with field :: ":" :: _ -> Some field | _ -> None)
                             (String.split_on_char '\n' (String.map (fun c -> match c with '{' | ',' -> '\n' | c -> c) shaped)))
                    | Custom | Function -> []
                  in
                  Some
                    {
                      name = called;
                      interface = String.concat "\n" (List.filter (( <> ) "") [ String.concat "\n" doc; shaped ]);
                      mentions;
                      fields;
                    })
            read
        in
        { name; about = text about; declarations })
      (List.find_map (function Header lines -> Some lines | Doc _ | Code _ -> None) found)
end

module Tool = struct
  type t = { module_name : string; name : string; declarations : Elm.declaration list }
end

module Words = struct
  let lowered text =
    let out = Buffer.create (String.length text) in
    let n = String.length text in
    let rec go i =
      if i < n then
        match (text.[i], if i + 1 < n then Some text.[i + 1] else None) with
        | '\xD0', Some c when c >= '\x90' && c <= '\x9F' ->
            Buffer.add_char out '\xD0';
            Buffer.add_char out (Char.chr (Char.code c + 0x20));
            go (i + 2)
        | '\xD0', Some c when c >= '\xA0' && c <= '\xAF' ->
            Buffer.add_char out '\xD1';
            Buffer.add_char out (Char.chr (Char.code c - 0x20));
            go (i + 2)
        | '\xD0', Some '\x81' ->
            Buffer.add_string out "\xD1\x91";
            go (i + 2)
        | c, _ ->
            Buffer.add_char out (Char.lowercase_ascii c);
            go (i + 1)
    in
    go 0;
    Buffer.contents out

  let split text =
    let runs = ref [] and run = Buffer.create 16 in
    let flush () =
      if Buffer.length run > 0 then runs := Buffer.contents run :: !runs;
      Buffer.clear run
    in
    let previous = ref ' ' in
    String.iter
      (fun c ->
        (match c with
        | 'A' .. 'Z' when (match !previous with 'a' .. 'z' | '0' .. '9' -> true | _ -> false) ->
            flush ();
            Buffer.add_char run c
        | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> Buffer.add_char run c
        | c when Char.code c >= 0x80 -> Buffer.add_char run c
        | _ -> flush ());
        previous := c)
      text;
    flush ();
    List.rev_map lowered !runs

  let stem word =
    let n = String.length word in
    let singular =
      match (String.ends_with ~suffix:"ies" word, String.ends_with ~suffix:"ss" word, String.ends_with ~suffix:"s" word) with
      | true, _, _ when n > 4 -> String.sub word 0 (n - 3) ^ "y"
      | false, false, true when n > 3 -> String.sub word 0 (n - 1)
      | _ -> word
    in
    let ascii = String.for_all (fun c -> Char.code c < 0x80) singular in
    let most = match ascii with true -> 5 | false -> 4 in
    let rec cut i points = if i >= String.length singular then singular else if Char.code singular.[i] land 0xC0 <> 0x80 then (if points = most then String.sub singular 0 i else cut (i + 1) (points + 1)) else cut (i + 1) points in
    cut 0 0

  let ignored =
    List.map stem
      [
        "a"; "an"; "the"; "to"; "of"; "in"; "on"; "for"; "with"; "and"; "or"; "but"; "is"; "are"; "be"; "me"; "my"; "you";
        "your"; "it"; "its"; "this"; "that"; "these"; "those"; "make"; "made"; "build"; "show"; "display"; "widget"; "panel";
        "view"; "page"; "tile"; "want"; "need"; "please"; "can"; "could"; "would"; "should"; "create"; "add"; "new"; "all";
        "every"; "each"; "some"; "any"; "from"; "into"; "out"; "by"; "at"; "as"; "about"; "like"; "just"; "only"; "also";
        "then"; "than"; "so"; "what"; "which"; "who"; "where"; "when"; "how"; "let"; "give"; "get"; "see"; "list"; "data";
        "thing"; "something"; "project"; "our"; "we"; "us"; "one"; "own"; "has"; "have"; "not"; "no"; "there"; "here"; "use";
        "using"; "try"; "way"; "lets"; "сделай"; "сделать"; "сделайте"; "виджет"; "покажи"; "показать"; "показывал"; "нужен";
        "нужна"; "нужно"; "хочу"; "чтобы"; "можно"; "можешь"; "было"; "был"; "мне"; "мой"; "моя"; "для"; "это"; "этот";
        "все"; "всех"; "каждый"; "как"; "что"; "где"; "когда"; "видеть"; "панель";
      ]

  let kin =
    List.map
      (fun (word, kin) -> (stem word, kin))
      [
        ("cli", [ "command" ]); ("shell", [ "command" ]); ("script", [ "command" ]); ("bash", [ "command" ]); ("run", [ "command" ]);
        ("execute", [ "command" ]); ("commit", [ "log" ]); ("history", [ "log" ]); ("change", [ "diff"; "changes" ]);
        ("edit", [ "diff"; "changes" ]); ("modified", [ "diff"; "changes" ]); ("file", [ "directory"; "tree"; "read" ]);
        ("folder", [ "directory"; "tree" ]); ("path", [ "directory"; "tree"; "read" ]); ("search", [ "grep" ]); ("find", [ "grep" ]);
        ("branch", [ "branches" ]); ("author", [ "blame" ]); ("owner", [ "owners" ]); ("команда", [ "command" ]);
        ("запуск", [ "command" ]); ("запустить", [ "command" ]); ("коммит", [ "log" ]); ("история", [ "log" ]);
        ("изменения", [ "diff"; "changes" ]); ("дифф", [ "diff" ]); ("файл", [ "directory"; "tree"; "read" ]);
        ("папка", [ "directory"; "tree" ]); ("дерево", [ "directory"; "tree" ]); ("поиск", [ "grep" ]); ("найти", [ "grep" ]);
        ("ветка", [ "branches" ]); ("тест", [ "test" ]); ("sqlite", [ "command" ]); ("sqlite3", [ "command" ]);
        ("database", [ "command" ]); ("db", [ "command" ]); ("local", [ "command" ]); ("jq", [ "command" ]); ("csv", [ "command" ]);
        ("бд", [ "command" ]); ("база", [ "command" ]); ("локальной", [ "command" ]); ("локальный", [ "command" ]);
      ]

  (** The stems of an ask's own words, and of the words its words are kin to. *)
  type asked = { own : string list; kin : string list }

  let asked ask =
    let pathlike token =
      String.contains token '/' || String.contains token '*'
      || Option.fold ~none:false ~some:(fun at -> at > 0 && at < String.length token - 1 && String.length token - at <= 5) (String.rindex_opt token '.')
    in
    let own = List.sort_uniq compare (List.filter (fun stem -> String.length stem >= 2 && not (List.mem stem ignored)) (List.map stem (split ask))) in
    let pathed = match List.exists pathlike (String.split_on_char ' ' ask) with true -> [ "directory"; "tree"; "read"; "command" ] | false -> [] in
    {
      own;
      kin =
        List.filter
          (fun stem -> not (List.mem stem own))
          (List.sort_uniq compare (List.map stem (pathed @ List.concat_map (fun stem -> Option.value ~default:[] (List.assoc_opt stem kin)) own)));
    }
end

module Catalogue = struct
  (** A tool with the stems of its module's name, of its own name and of the rest of its words. *)
  type entry = { tool : Tool.t; called : string list; named : string list; worded : string list }

  type t = { primitives : Elm.t list; modules : Elm.t list; entries : entry list }

  let make ~primitives ~modules =
    let modules = List.filter_map (fun source -> Elm.parse source) modules in
    let entries =
      List.concat_map
        (fun (elm : Elm.t) ->
          let functions = List.filter (fun (declaration : Elm.declaration) -> Char.lowercase_ascii declaration.name.[0] = declaration.name.[0]) elm.declarations in
          let types = List.filter (fun (declaration : Elm.declaration) -> Char.lowercase_ascii declaration.name.[0] <> declaration.name.[0]) elm.declarations in
          let root (declaration : Elm.declaration) =
            Option.value ~default:declaration.name
              (List.find_map
                 (fun suffix ->
                   let n = String.length declaration.name - String.length suffix in
                   match String.ends_with ~suffix declaration.name && n > 0 with
                   | true ->
                       let base = String.sub declaration.name 0 n in
                       Option.map (fun _ -> base) (List.find_opt (fun (other : Elm.declaration) -> other.name = base) functions)
                   | false -> None)
                 [ "Feed"; "Live"; "Once" ])
          in
          let roots = List.fold_left (fun roots declaration -> match List.mem (root declaration) roots with true -> roots | false -> roots @ [ root declaration ]) [] functions in
          List.map
            (fun name ->
              let calls = List.filter (fun declaration -> root declaration = name) functions in
              let rec reach seen = function
                | [] -> seen
                | wanted :: rest when List.mem wanted seen -> reach seen rest
                | wanted :: rest ->
                    Option.fold ~none:(reach seen rest)
                      ~some:(fun (found : Elm.declaration) -> reach (wanted :: seen) (found.mentions @ rest))
                      (List.find_opt (fun (declaration : Elm.declaration) -> declaration.name = wanted) types)
              in
              let reached = reach [] (List.concat_map (fun (call : Elm.declaration) -> call.mentions) calls) in
              let declarations =
                List.filter (fun (declaration : Elm.declaration) -> List.memq declaration calls || List.mem declaration.name reached) elm.declarations
              in
              let doc =
                Option.fold ~none:""
                  ~some:(fun (call : Elm.declaration) ->
                    match String.starts_with ~prefix:"{-|" call.interface with
                    | true ->
                        let body = String.sub call.interface 3 (String.length call.interface - 3) in
                        let rec first i = if i + 1 >= String.length body then body else if body.[i] = '\n' && body.[i + 1] = '\n' then String.sub body 0 i else first (i + 1) in
                        first 0
                    | false -> "")
                  (List.find_opt (fun (call : Elm.declaration) -> call.name = name) calls)
              in
              {
                tool = { Tool.module_name = elm.name; name; declarations };
                called = List.map Words.stem (Words.split elm.name);
                named = List.map Words.stem (Words.split name);
                worded =
                  List.sort_uniq compare
                    (List.map Words.stem (Words.split doc @ List.concat_map (fun (declaration : Elm.declaration) -> List.concat_map Words.split declaration.fields) declarations));
              })
            roots)
        modules
    in
    { primitives = List.filter_map (fun source -> Elm.parse source) primitives; modules; entries }

  let tools t = List.map (fun entry -> entry.tool) t.entries
end

module Choice = struct
  type t = Tool.t list

  let asked (catalogue : Catalogue.t) ask =
    let ({ own; kin } : Words.asked) = Words.asked ask in
    let scored =
      List.mapi
        (fun at (entry : Catalogue.entry) ->
          let hits stems words = List.length (List.filter (fun stem -> List.mem stem words) stems) in
          let rest = List.filter (fun stem -> not (List.mem stem entry.named)) entry.worded in
          (at, (3 * hits own entry.named) + (2 * hits kin entry.named) + hits (own @ kin) rest, entry))
        catalogue.entries
    in
    let pool, least =
      match List.filter (fun (_, _, (entry : Catalogue.entry)) -> entry.called <> [] && List.for_all (fun stem -> List.mem stem own) entry.called) scored with
      | [] -> (scored, match List.exists (fun (_, score, _) -> score >= 2) scored with true -> 2 | false -> 1)
      | named -> (named, 0)
    in
    let best =
      List.filteri (fun rank _ -> rank < 8) (List.stable_sort (fun (_, a, _) (_, b, _) -> compare b a) (List.filter (fun (_, score, _) -> score >= least) pool))
    in
    List.map (fun (_, _, (entry : Catalogue.entry)) -> entry.tool) (List.sort (fun (a, _, _) (b, _, _) -> compare a b) best)

  let widened (catalogue : Catalogue.t) names t =
    let wanted (tool : Tool.t) =
      List.memq tool t
      || List.exists
           (fun name ->
             match String.index_opt name '.' with
             | None -> name = tool.module_name
             | Some at ->
                 String.sub name 0 at = tool.module_name
                 && List.exists (fun (declaration : Elm.declaration) -> declaration.name = String.sub name (at + 1) (String.length name - at - 1)) tool.declarations)
           names
    in
    List.filter wanted (Catalogue.tools catalogue)

  let added ~earlier ~later = List.filter (fun tool -> not (List.memq tool earlier)) later
end

type t = { stable : string; asked : string }

let fenced name about declarations =
  String.concat "\n\n"
    ([ "```elm\nmodule " ^ name ^ match about with "" -> "" | about -> "\n-- " ^ String.concat " " (String.split_on_char '\n' about) ]
    @ List.map (fun (declaration : Elm.declaration) -> declaration.interface) declarations)
  ^ "\n```"

let shown (choice : Choice.t) =
  let modules = List.fold_left (fun names (tool : Tool.t) -> match List.mem tool.module_name names with true -> names | false -> names @ [ tool.module_name ]) [] choice in
  String.concat "\n\n"
    (List.map
       (fun name ->
         let declarations =
           List.fold_left
             (fun kept (declaration : Elm.declaration) -> match List.memq declaration kept with true -> kept | false -> kept @ [ declaration ])
             []
             (List.concat_map (fun (tool : Tool.t) -> match tool.module_name = name with true -> tool.declarations | false -> []) choice)
         in
         fenced name "" declarations)
       modules)

let made (catalogue : Catalogue.t) (choice : Choice.t) =
  let headline about =
    let cut = List.find_map (fun mark -> String.index_opt about mark) [ ':'; '.' ] in
    String.trim (Option.fold ~none:about ~some:(fun at -> String.sub about 0 at) cut)
  in
  {
    stable =
      String.concat "\n\n"
        ([
           "# The modules a widget calls";
           "## Primitives";
           "Every widget draws with `Widget` and acts with `Action`; `Feed` carries an integration's typed answer; `Auto` draws any answer with no view to write; `Canvas` is a free drawing, 2D shapes or WebGL, that `Widget.drawing` puts in a view.";
           "A widget's clock is `Widget.every ms msg body` and `Widget.onFrame msg body` (at most every 33 ms, only while it is on screen); there is no `Time`, `Browser.Events`, `Process` or `Random`.";
         ]
        @ List.map (fun (elm : Elm.t) -> fenced elm.name (headline elm.about) elm.declarations) catalogue.primitives
        @ [
            "## Every other module, by its tools";
            String.concat "\n"
              (List.map
                 (fun (elm : Elm.t) ->
                   Printf.sprintf "- %s (%s): %s" elm.name (headline elm.about)
                     (String.concat ", "
                        (List.filter_map (fun (tool : Tool.t) -> match tool.module_name = elm.name with true -> Some tool.name | false -> None) (Catalogue.tools catalogue))))
                 catalogue.modules);
            "Only the tools under \"What this ask needs\" are shown whole. To see others before you write, answer with one line \
             `Show: Module.tool, Module` and nothing else; they come back, and you write the widget then.";
          ]);
    asked =
      String.concat "\n\n"
        [
          "## What this ask needs";
          (match choice with
          | [] -> "No module beyond the primitives: the ask names no integration. When its data must come from one, ask to see it first."
          | _ :: _ -> shown choice);
        ];
  }

let requested answer =
  List.concat_map
    (fun line ->
      let line = String.trim line in
      match String.starts_with ~prefix:"Show:" line with
      | true ->
          List.filter (( <> ) "")
            (List.map
               (fun name -> String.trim (String.map (fun c -> match c with '`' -> ' ' | c -> c) name))
               (String.split_on_char ',' (String.sub line 5 (String.length line - 5))))
      | false -> [])
    (String.split_on_char '\n' answer)
