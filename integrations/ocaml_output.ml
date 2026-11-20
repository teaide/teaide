(** How bad a compiler message is. *)
type severity = Error | Warning | Alert

(** One message the OCaml compiler or dune printed about a place in a file; lines from 1, columns from 1 (in bytes as printed, in characters after [in_characters]). *)
type problem = {
  path : string;
  line : int;
  column : int;
  end_line : int;
  end_column : int;
  severity : severity;
  code : string option;  (** The warning number or the alert's name. *)
  message : string;
}

(** Whether an opam package is one the project names, only for its tests, or one those pull in. *)
type scope = Direct | Test | Transitive

let problems output =
  let header = Str.regexp {|^File "\([^"]+\)", lines? \([0-9]+\)\(-\([0-9]+\)\)?, characters \([0-9]+\)-\([0-9]+\):|} in
  let starter = Str.regexp {|^\(Error\|Warning\|Alert\)\([^:]*\):\(.*\)$|} in
  let excerpt line =
    Str.string_match (Str.regexp {|^ *[0-9]+ | |}) line 0
    || Str.string_match (Str.regexp {|^ *\^+ *$|}) line 0
    || String.trim line = "..."
  in
  let group number line = match Str.matched_group number line with text -> Some text | exception Not_found -> None in
  let rec scan found = function
    | [] -> List.rev found
    | line :: rest when Str.string_match header line 0 ->
        let path = Str.matched_group 1 line and first = int_of_string (Str.matched_group 2 line) in
        let last = Option.fold ~none:first ~some:int_of_string (group 4 line) in
        let start = int_of_string (Str.matched_group 5 line) and finish = int_of_string (Str.matched_group 6 line) in
        let rec body = function
          | next :: more when excerpt next -> body more
          | next :: more when Str.string_match starter next 0 ->
              let kind = Str.matched_group 1 next and middle = Str.matched_group 2 next and said = Str.matched_group 3 next in
              let rec message kept = function
                | next :: more when not (Str.string_match header next 0) -> message (next :: kept) more
                | remaining -> (kept, remaining)
              in
              let kept, remaining = message [] more in
              let rec trimmed = function blank :: older when String.trim blank = "" -> trimmed older | lines -> lines in
              let code =
                match Str.search_forward (Str.regexp "[0-9]+") middle 0 with
                | _ -> Some (Str.matched_string middle)
                | exception Not_found -> ( match String.trim middle with "" -> None | named -> Some named)
              in
              let severity = match kind with "Warning" -> Warning | "Alert" -> Alert | _ -> Error in
              ( Some
                  {
                    path;
                    line = first;
                    column = start + 1;
                    end_line = last;
                    end_column = finish + 1;
                    severity;
                    code;
                    message = String.concat "\n" (String.trim said :: List.rev_map (fun kept -> String.trim kept) (trimmed kept));
                  },
                remaining )
          | remaining -> (None, remaining)
        in
        let problem, remaining = body rest in
        scan (Option.fold ~none:found ~some:(fun problem -> problem :: found) problem) remaining
    | _ :: rest -> scan found rest
  in
  scan [] (String.split_on_char '\n' output)

let in_characters text problem =
  let lines = Array.of_list (String.split_on_char '\n' text) in
  let counted line column =
    Option.fold ~none:column
      ~some:(fun row ->
        let limit = min (column - 1) (String.length row) in
        let rec count byte chars =
          if byte >= limit then chars + 1 + (column - 1 - limit) else count (byte + Uchar.utf_decode_length (String.get_utf_8_uchar row byte)) (chars + 1)
        in
        count 0 0)
      (if line >= 1 && line <= Array.length lines then Some lines.(line - 1) else None)
  in
  { problem with column = counted problem.line problem.column; end_column = counted problem.end_line problem.end_column }

let json_of_problem problem =
  `Assoc
    [
      ("path", `String problem.path);
      ("line", `Int problem.line);
      ("column", `Int problem.column);
      ("endLine", `Int problem.end_line);
      ("endColumn", `Int problem.end_column);
      ("severity", `String (match problem.severity with Error -> "error" | Warning -> "warning" | Alert -> "alert"));
      ("code", Option.fold ~none:`Null ~some:(fun code -> `String code) problem.code);
      ("message", `String problem.message);
    ]

let promoted output =
  let flat = Str.global_replace (Str.regexp "[ \t\r\n]+") " " output in
  let pattern = Str.regexp {|Promoting \([^ ]+\) to \([^ ]+\)\.\( \|$\)|} in
  let rec found from acc =
    match Str.search_forward pattern flat from with
    | _ -> found (Str.match_end ()) (Str.matched_group 2 flat :: acc)
    | exception Not_found -> List.rev acc
  in
  found 0 []

let units text =
  let open Tests_text.Sexp in
  let field key = function
    | List items -> List.find_map (function List [ Atom name; value ] when name = key -> Some value | _ -> None) items
    | Atom _ -> None
  in
  let atoms = function List items -> List.filter_map (function Atom atom -> Some atom | List _ -> None) items | Atom atom -> [ atom ] in
  let relative path = Option.value ~default:path (Tests_text.after ~prefix:"_build/default/" path) in
  let modules record =
    Option.fold ~none:[]
      ~some:(function
        | List entries -> List.filter_map (fun entry -> Option.bind (field "name" entry) (function Atom name -> Some name | List _ -> None)) entries
        | Atom _ -> [])
      (field "modules" record)
  in
  let stanzas = match parse text with [ List items ] -> items | _ -> [] in
  let libraries =
    List.filter_map
      (function
        | List [ Atom "library"; record ] ->
            Option.bind (field "uid" record) (function
              | Atom uid -> Option.map (fun name -> (uid, name)) (Option.bind (field "name" record) (function Atom name -> Some name | List _ -> None))
              | List _ -> None)
        | _ -> None)
      stanzas
  in
  let names record = List.filter_map (fun uid -> List.assoc_opt uid libraries) (Option.fold ~none:[] ~some:atoms (field "requires" record)) in
  List.filter_map
    (function
      | List [ Atom "library"; record ] ->
          Option.map
            (fun name ->
              `Assoc
                [
                  ("name", `String name);
                  ("kind", `String "library");
                  ("origin", `String (match field "local" record with Some (Atom "true") -> "project" | _ -> "installed"));
                  ("dir", `String (Option.fold ~none:"" ~some:(fun dir -> relative (String.concat "" (atoms dir))) (field "source_dir" record)));
                  ("requires", `List (List.map (fun name -> `String name) (names record)));
                  ("modules", `List (List.map (fun name -> `String name) (modules record)));
                ])
            (Option.bind (field "name" record) (function Atom name -> Some name | List _ -> None))
      | List [ Atom "executables"; record ] ->
          let named = Option.fold ~none:[] ~some:atoms (field "names" record) in
          let dir =
            Option.value ~default:""
              (List.find_map
                 (fun entry -> Option.map (fun impl -> Filename.dirname (relative (String.concat "" (atoms impl)))) (field "impl" entry))
                 (match field "modules" record with Some (List entries) -> entries | Some (Atom _) | None -> []))
          in
          Option.map
            (fun _ ->
              `Assoc
                [
                  ("name", `String (String.concat ", " named));
                  ("kind", `String "executable");
                  ("origin", `String "project");
                  ("dir", `String dir);
                  ("requires", `List (List.map (fun name -> `String name) (names record)));
                  ("modules", `List (List.map (fun name -> `String name) (modules record)));
                ])
            (List.nth_opt named 0)
      | _ -> None)
    stanzas

let depends text =
  match Str.search_forward (Str.regexp {|^depends:[ \t\n]*\[|}) text 0 with
  | exception Not_found -> []
  | _ ->
      let length = String.length text in
      let rec scan i braces found =
        if i >= length then List.rev found
        else
          match text.[i] with
          | ']' when braces = 0 -> List.rev found
          | '{' -> scan (i + 1) (braces + 1) found
          | '}' -> scan (i + 1) (max 0 (braces - 1)) found
          | '#' -> scan (Option.value ~default:length (String.index_from_opt text i '\n')) braces found
          | '"' when braces = 0 ->
              let finish = Option.value ~default:length (String.index_from_opt text (i + 1) '"') in
              let name = String.sub text (i + 1) (finish - i - 1) in
              let rec next j = if j < length && String.contains " \t\n" text.[j] then next (j + 1) else j in
              let after = next (finish + 1) in
              let filter =
                if after < length && text.[after] = '{' then
                  String.sub text after (Option.value ~default:length (String.index_from_opt text after '}') - after)
                else ""
              in
              let scope =
                match
                  List.find_opt
                    (fun word -> match Str.search_forward (Str.regexp_string word) filter 0 with _ -> true | exception Not_found -> false)
                    [ "with-test"; "with-doc"; "with-dev-setup" ]
                with
                | Some _ -> Test
                | None -> Direct
              in
              scan (finish + 1) braces ((name, scope) :: found)
          | _ -> scan (i + 1) braces found
      in
      scan (Str.match_end ()) 0 []
