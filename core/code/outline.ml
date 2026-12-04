type definition = { name : string; line : int; signature : string }
type t = { module_name : string option; definitions : definition list }

(** How a definition's head goes on past its first line. *)
type head =
  | Alone
  | Indented  (** With the indented lines under it. *)
  | Until of (string -> bool)  (** With the next lines until the text so far holds. *)

(** A definition found on a top-level line: its name, how far its head goes, and what of the head is its signature. *)
type found = { called : string; head : head; cut : string -> string }

let ident text =
  let n = String.length text in
  let rec stop at = match at < n && (match text.[at] with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '\'' | '$' -> true | _ -> false) with true -> stop (at + 1) | false -> at in
  String.sub text 0 (stop 0)

let after keyword text =
  match String.starts_with ~prefix:(keyword ^ " ") text with
  | true -> Some (String.trim (String.sub text (String.length keyword) (String.length text - String.length keyword)))
  | false -> None

let rec stripped keywords text =
  Option.fold ~none:text ~some:(stripped keywords) (List.find_map (fun keyword -> after keyword text) keywords)

let scanned ~opens ~stop text =
  let n = String.length text in
  let rec scan at depth =
    match at >= n with
    | true -> String.trim text
    | false -> (
        match text.[at] with
        | c when depth = 0 && stop at c -> String.trim (String.sub text 0 at)
        | c when String.contains opens c -> scan (at + 1) (depth + 1)
        | ')' | ']' | '}' -> scan (at + 1) (max 0 (depth - 1))
        | _ -> scan (at + 1) depth)
  in
  scan 0 0

let bound text =
  let n = String.length text in
  scanned ~opens:"([{" text ~stop:(fun at c ->
      c = '='
      && (at = 0 || not (String.contains "<>!:=+-*/|&^@~" text.[at - 1]))
      && (at + 1 >= n || not (String.contains "=>~" text.[at + 1])))

let bodied text = scanned ~opens:"([" ~stop:(fun _ c -> c = '{') text

let rec unended text =
  let text = String.trim text in
  Option.fold ~none:text ~some:unended
    (List.find_map
       (fun ending ->
         match String.ends_with ~suffix:ending text with
         | true -> Some (String.sub text 0 (String.length text - String.length ending))
         | false -> None)
       [ "="; "{"; ":"; ";"; " struct"; " sig"; " begin" ])

let holds piece text =
  let n = String.length piece in
  let rec at i = i + n <= String.length text && (String.sub text i n = piece || at (i + 1)) in
  at 0

let named called head cut = match called with "" -> None | called -> Some { called; head; cut }

let read language source =
  let collapsed text =
    String.concat " " (List.filter (( <> ) "") (String.split_on_char ' ' (String.map (function '\t' | '\n' | '\r' -> ' ' | c -> c) text)))
  in
  let shortened text =
    match String.length text <= 160 with
    | true -> text
    | false ->
        let rec boundary at = match at > 0 && Char.code text.[at] land 0xC0 = 0x80 with true -> boundary (at - 1) | false -> at in
        String.sub text 0 (boundary 157) ^ "..."
  in
  let ocaml line =
    let operator text =
      match (String.length text > 0 && text.[0] = '(', String.index_opt text ')') with
      | true, Some close -> String.sub text 0 (close + 1)
      | true, None | false, _ -> ident text
    in
    let parameterless text =
      let text = String.trim text in
      let past closer = Option.fold ~none:"" ~some:(fun close -> String.trim (String.sub text (close + 1) (String.length text - close - 1))) (String.index_opt text closer) in
      match text with "" -> "" | _ -> ( match text.[0] with '(' -> past ')' | '[' -> past ']' | '\'' -> past ' ' | _ -> text)
    in
    let valued rest = match operator rest with "" | "()" | "_" -> None | called when called.[0] = '_' -> None | called -> named called (Until (holds "=")) bound in
    List.find_map Fun.id
      [
        Option.bind (after "let" line) (fun rest -> valued (stripped [ "rec"; "nonrec" ] rest));
        Option.bind (after "and" line) (fun rest -> named (ident (parameterless rest)) Alone (fun text -> unended (bound text)));
        Option.bind (after "type" line) (fun rest -> named (ident (parameterless (stripped [ "nonrec" ] rest))) Alone unended);
        Option.bind (after "module" line) (fun rest -> named (ident (stripped [ "rec"; "type" ] rest)) Alone unended);
        Option.bind (after "val" line) (fun rest -> named (operator rest) Indented Fun.id);
        Option.bind (after "external" line) (fun rest -> named (operator rest) Indented bound);
        Option.bind (after "exception" line) (fun rest -> named (ident rest) Alone Fun.id);
        Option.bind (after "class" line) (fun rest -> named (ident (parameterless (stripped [ "virtual"; "type" ] rest))) Alone bound);
      ]
  in
  let elm line =
    List.find_map Fun.id
      [
        Option.bind (after "type" line) (fun rest -> named (ident (stripped [ "alias" ] rest)) Alone bound);
        Option.bind (after "port" line) (fun rest -> match after "module" rest with Some _ -> None | None -> named (ident rest) Indented Fun.id);
        (match (after "import" line, after "module" line, after "infix" line, ident line) with
        | None, None, None, called when called <> "" && Char.lowercase_ascii called.[0] = called.[0] ->
            let rest = String.trim (String.sub line (String.length called) (String.length line - String.length called)) in
            (match String.starts_with ~prefix:":" rest with true -> named called Indented Fun.id | false -> None)
        | _ -> None);
      ]
  in
  let python line =
    let ended text = String.ends_with ~suffix:":" (String.trim text) in
    List.find_map Fun.id
      [
        Option.bind (after "def" (stripped [ "async" ] line)) (fun rest -> named (ident rest) (Until ended) unended);
        Option.bind (after "class" line) (fun rest -> named (ident rest) (Until ended) unended);
      ]
  in
  let go line =
    List.find_map Fun.id
      [
        Option.bind (after "func" line) (fun rest ->
            let rest =
              match String.starts_with ~prefix:"(" rest with
              | true -> Option.fold ~none:"" ~some:(fun close -> String.trim (String.sub rest (close + 1) (String.length rest - close - 1))) (String.index_opt rest ')')
              | false -> rest
            in
            named (ident rest) (Until (holds "{")) bodied);
        Option.bind (after "type" line) (fun rest -> named (ident rest) Alone (fun text -> unended (bodied text)));
        Option.bind (List.find_map (fun keyword -> after keyword line) [ "var"; "const" ]) (fun rest -> named (ident rest) Alone bound);
      ]
  in
  let rust line =
    let rest = stripped [ "pub"; "pub(crate)"; "pub(super)"; "pub(self)"; "async"; "unsafe"; "default"; "extern \"C\"" ] line in
    let rest = Option.value ~default:rest (Option.map (fun fn -> "fn " ^ fn) (after "const fn" rest)) in
    let opened text = holds "{" text || String.ends_with ~suffix:";" (String.trim text) in
    List.find_map Fun.id
      [
        Option.bind (after "fn" rest) (fun rest -> named (ident rest) (Until opened) (fun text -> unended (bodied text)));
        Option.bind (List.find_map (fun keyword -> after keyword rest) [ "struct"; "enum"; "trait"; "union"; "mod" ]) (fun name ->
            named (ident name) Alone (fun text -> unended (bodied text)));
        Option.bind (after "type" rest) (fun name -> named (ident name) Alone unended);
        Option.bind (List.find_map (fun keyword -> after keyword rest) [ "const"; "static" ]) (fun name -> named (ident (stripped [ "mut" ] name)) Alone bound);
        Option.bind (after "impl" rest) (fun _ -> named "impl" Alone (fun text -> unended (bodied text)));
        Option.bind (after "macro_rules!" rest) (fun name -> named (ident name) Alone (fun text -> unended (bodied text)));
      ]
  in
  let script line =
    let rest = stripped [ "export"; "default"; "declare"; "async"; "abstract" ] line in
    let exported = String.starts_with ~prefix:"export " line in
    List.find_map Fun.id
      [
        Option.bind (List.find_map (fun keyword -> after keyword rest) [ "function"; "function*" ]) (fun name ->
            named (ident (stripped [ "*" ] name)) (Until (fun text -> holds "{" text || String.ends_with ~suffix:";" (String.trim text))) (fun text -> unended (bodied text)));
        Option.bind (List.find_map (fun keyword -> after keyword rest) [ "class"; "interface"; "enum"; "namespace" ]) (fun name ->
            named (ident name) Alone (fun text -> unended (bodied text)));
        Option.bind (after "type" rest) (fun name -> named (ident name) Alone unended);
        Option.bind (List.find_map (fun keyword -> after keyword rest) [ "const"; "let"; "var" ]) (fun name ->
            match (exported, holds "=>" line || holds "function" line) with
            | false, false -> None
            | true, _ | _, true -> named (ident name) Alone (fun text -> unended (bodied text)));
      ]
  in
  let lines = Array.of_list (List.map (fun line -> match String.ends_with ~suffix:"\r" line with true -> String.sub line 0 (String.length line - 1) | false -> line) (String.split_on_char '\n' source)) in
  let count piece text =
    let n = String.length piece in
    let rec from at found = match at + n <= String.length text with false -> found | true -> ( match String.sub text at n = piece with true -> from (at + n) (found + 1) | false -> from (at + 1) found) in
    from 0 0
  in
  let matcher, comment, line_comments =
    match (language : Language.t) with
    | Ocaml | Ocaml_interface -> (ocaml, `Nested ("(*", "*)"), [])
    | Elm -> (elm, `Nested ("{-", "-}"), [ "--" ])
    | Python -> (python, `Toggled [ "\"\"\""; "'''" ], [ "#"; "@" ])
    | Go -> (go, `Nested ("/*", "*/"), [ "//" ])
    | Rust -> (rust, `Nested ("/*", "*/"), [ "//"; "#[" ])
    | Javascript | Typescript -> (script, `Nested ("/*", "*/"), [ "//"; "@" ])
  in
  let depth_after depth text =
    match comment with
    | `Nested (opener, closer) -> max 0 (depth + count opener text - count closer text)
    | `Toggled markers -> (depth + List.fold_left (fun sum marker -> sum + count marker text) 0 markers) mod 2
  in
  let top line = String.length line > 0 && line.[0] <> ' ' && line.[0] <> '\t' in
  let head at = function
    | Alone -> lines.(at)
    | Indented ->
        let rec gathered taken next =
          match next < Array.length lines && next - at <= 8 && top lines.(next) = false && String.trim lines.(next) <> "" with
          | true -> gathered (taken ^ " " ^ lines.(next)) (next + 1)
          | false -> taken
        in
        gathered lines.(at) (at + 1)
    | Until holding ->
        let rec gathered taken next =
          match holding taken || next >= Array.length lines || next - at > 6 with
          | true -> taken
          | false -> gathered (taken ^ " " ^ lines.(next)) (next + 1)
        in
        gathered lines.(at) (at + 1)
  in
  let module_name =
    List.find_map
      (fun line ->
        match (language : Language.t) with
        | Elm -> Option.map ident (after "module" (stripped [ "port"; "effect" ] line))
        | Go -> Option.map ident (after "package" line)
        | Ocaml | Ocaml_interface | Python | Rust | Javascript | Typescript -> None)
      (Array.to_list lines)
  in
  let _, definitions =
    Array.fold_left
      (fun ((depth, found), at) line ->
        let commented = depth > 0 || List.exists (fun prefix -> String.starts_with ~prefix line) line_comments || (match comment with `Nested (opener, _) -> String.starts_with ~prefix:opener line | `Toggled _ -> false) in
        let found =
          match (commented, top line) with
          | false, true ->
              Option.fold ~none:found
                ~some:(fun { called; head = how; cut } -> { name = called; line = at + 1; signature = shortened (collapsed (cut (collapsed (head at how)))) } :: found)
                (matcher line)
          | _, _ -> found
        in
        ((depth_after depth line, found), at + 1))
      ((0, []), 0) lines
    |> fst
  in
  { module_name; definitions = List.rev definitions }
