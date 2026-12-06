type metric =
  | Own_class
  | Style
  | Div
  | Span
  | Css
  | Title
  | Unsized

type allowance =
  | Module of string
  | Folder of string
  | Function of { file : string; name : string }
  | Sheet of string

module Counts = Map.Make (struct
  type t = metric * string

  let compare (metric, file) (other, elsewhere) =
    match Stdlib.compare metric other with 0 -> String.compare file elsewhere | order -> order
end)

type counts = int Counts.t

type change =
  | Rose of { metric : metric; file : string; was : int; now : int }
  | Fell of { metric : metric; file : string; was : int; now : int }

let metrics = [ (Own_class, "own-class"); (Style, "style"); (Div, "div"); (Span, "span"); (Css, "css"); (Title, "title"); (Unsized, "unsized") ]

let metric_name metric = List.assoc metric metrics

let lines text = String.split_on_char '\n' text |> List.map String.trim

let meaningful line = line <> "" && line.[0] <> '#'

let allowances text =
  List.filter meaningful (lines text)
  |> List.fold_left
       (fun parsed line ->
         Result.bind parsed (fun kept ->
             match String.split_on_char ' ' line |> List.filter (( <> ) "") with
             | [ "module"; file ] -> Ok (Module file :: kept)
             | [ "folder"; folder ] -> Ok (Folder folder :: kept)
             | [ "function"; file; name ] -> Ok (Function { file; name } :: kept)
             | [ "sheet"; file ] -> Ok (Sheet file :: kept)
             | _ -> Error (`Law0 ("not an allowance: " ^ line))))
       (Ok [])

let bump metric file counts =
  Counts.update (metric, file) (fun was -> Some (1 + Option.value ~default:0 was)) counts

let baseline text =
  List.filter meaningful (lines text)
  |> List.fold_left
       (fun parsed line ->
         Result.bind parsed (fun counts ->
             let metric name = List.find_map (fun (metric, named) -> if named = name then Some metric else None) metrics in
             match String.split_on_char ' ' line |> List.filter (( <> ) "") with
             | [ name; file; number ] -> (
                 match (metric name, int_of_string_opt number) with
                 | Some metric, Some count -> Ok (Counts.add (metric, file) count counts)
                 | _ -> Error (`Law0 ("not a count: " ^ line)))
             | _ -> Error (`Law0 ("not a count: " ^ line))))
       (Ok Counts.empty)

type lexeme =
  | Name of string
  | Quoted of string
  | Mark
  | Opening
  | Closing

type token = { decl : string option; lexeme : lexeme }

let view allowances ~file source =
  let tokens source =
    let length = String.length source in
    let at index = if index < length then Some source.[index] else None in
    let starts index prefix =
      index + String.length prefix <= length && String.sub source index (String.length prefix) = prefix
    in
    let naming = function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '.' -> true | _ -> false in
    let rec past_block index depth =
      if index >= length then length
      else if starts index "{-" then past_block (index + 2) (depth + 1)
      else if starts index "-}" then if depth = 1 then index + 2 else past_block (index + 2) (depth - 1)
      else past_block (index + 1) depth
    in
    let rec past_line index = if index >= length || source.[index] = '\n' then index else past_line (index + 1) in
    let rec closing index quote buffer =
      if index >= length then (index, Buffer.contents buffer)
      else if starts index quote then (index + String.length quote, Buffer.contents buffer)
      else if source.[index] = '\\' && index + 1 < length then (
        Buffer.add_char buffer source.[index + 1];
        closing (index + 2) quote buffer)
      else (
        Buffer.add_char buffer source.[index];
        closing (index + 1) quote buffer)
    in
    let rec scan index line_start decl found =
      match at index with
      | None -> List.rev found
      | Some '\n' -> scan (index + 1) (index + 1) decl found
      | Some _ when starts index "{-" -> scan (past_block index 0) line_start decl found
      | Some _ when starts index "--" -> scan (past_line index) line_start decl found
      | Some _ when starts index "\"\"\"" ->
          let next, text = closing (index + 3) "\"\"\"" (Buffer.create 16) in
          scan next line_start decl ({ decl; lexeme = Quoted text } :: found)
      | Some '"' ->
          let next, text = closing (index + 1) "\"" (Buffer.create 16) in
          scan next line_start decl ({ decl; lexeme = Quoted text } :: found)
      | Some '\'' ->
          let next, _ = closing (index + 1) "'" (Buffer.create 4) in
          scan next line_start decl ({ decl; lexeme = Mark } :: found)
      | Some c when naming c ->
          let rec stop index = if index < length && naming source.[index] then stop (index + 1) else index in
          let next = stop index in
          let text = String.sub source index (next - index) in
          let decl =
            if index <> line_start then decl
            else
              match (text, c) with
              | ("type" | "module" | "import" | "port" | "infix"), _ -> None
              | _, 'a' .. 'z' -> Some text
              | _ -> decl
          in
          scan next line_start decl ({ decl; lexeme = Name text } :: found)
      | Some (' ' | '\t' | '\r') -> scan (index + 1) line_start decl found
      | Some ('[' | '(' | '{') -> scan (index + 1) line_start decl ({ decl; lexeme = Opening } :: found)
      | Some (']' | ')' | '}') -> scan (index + 1) line_start decl ({ decl; lexeme = Closing } :: found)
      | Some _ -> scan (index + 1) line_start decl ({ decl; lexeme = Mark } :: found)
    in
    scan 0 0 None []
  in
  let named name text =
    text = name
    || String.length text > String.length name
       && String.ends_with ~suffix:("." ^ name) text
  in
  let carbon classes =
    String.split_on_char ' ' classes
    |> List.filter (( <> ) "")
    |> List.for_all (String.starts_with ~prefix:"cds--")
  in
  let allowed allowances file decl =
    let in_folder folder = String.starts_with ~prefix:("src/" ^ folder ^ "/") file in
    List.exists
      (function
        | Module name -> file = "src/" ^ name
        | Folder folder -> in_folder folder
        | Function { file = owner; name } -> file = "src/" ^ owner && decl = Some name
        | Sheet _ -> false)
      allowances
  in
  let rec walk counts = function
    | [] -> counts
    | Name text :: Quoted classes :: rest when named "class" text ->
        walk (if carbon classes then counts else bump Own_class file counts) rest
    | Name text :: rest when named "class" text || named "classList" text -> walk (bump Own_class file counts) rest
    | Name text :: Quoted "class" :: rest when named "attribute" text -> walk (bump Own_class file counts) rest
    | Name text :: Quoted "className" :: rest when named "property" text -> walk (bump Own_class file counts) rest
    | Name text :: Quoted "style" :: rest when named "attribute" text || named "property" text ->
        walk (bump Style file counts) rest
    | Name text :: Quoted _ :: rest when named "style" text -> walk (bump Style file counts) rest
    | Name "Html.div" :: rest -> walk (bump Div file counts) rest
    | Name "Html.span" :: rest -> walk (bump Span file counts) rest
    | Name text :: Quoted "div" :: rest when named "node" text -> walk (bump Div file counts) rest
    | Name text :: Quoted "span" :: rest when named "node" text -> walk (bump Span file counts) rest
    | (Name _ | Quoted _ | Mark | Opening | Closing) :: rest -> walk counts rest
  in
  let rec titles counts = function
    | [] -> counts
    | { lexeme = Name "import"; _ } :: { lexeme = Name "Html.Attributes"; _ } :: { lexeme = Name "exposing"; _ } :: rest ->
        let rec exposed = function
          | { decl = None; lexeme = Name ("title" | "..") } :: _ -> bump Title file counts
          | { decl = Some _; _ } :: _ | { lexeme = Name ("import" | "type" | "port" | "module"); _ } :: _ | [] -> counts
          | _ :: rest -> exposed rest
        in
        titles (exposed rest) rest
    | { lexeme = Name text; _ } :: { lexeme = Quoted "title"; _ } :: rest when named "attribute" text ->
        titles (bump Title file counts) rest
    | { decl; lexeme = Name text } :: { lexeme = Quoted "title"; _ } :: rest
      when named "property" text && not (allowed allowances file decl) ->
        titles (bump Title file counts) rest
    | { lexeme = Name text; _ } :: rest when String.ends_with ~suffix:"Attributes.title" text -> titles (bump Title file counts) rest
    | _ :: rest -> titles counts rest
  in
  let sized =
    [ "cds-button"; "cds-icon-button"; "cds-text-input"; "cds-select"; "cds-dropdown"; "cds-combo-box"; "cds-multi-select";
      "cds-number-input"; "cds-search"; "cds-table"; "cds-tag"; "cds-content-switcher"; "cds-overflow-menu";
      "cds-menu-button"; "cds-combo-button"; "cds-copy-button"; "cds-tree-view"; "cds-pagination";
      "cds-date-picker-input"; "cds-ai-label"; "cds-modal" ]
  in
  let rec unsized counts = function
    | [] -> counts
    | Name text :: Quoted tag :: (Opening :: _ as rest) when named "node" text && List.mem tag sized ->
        let rec sizing depth = function
          | [] -> `Unsized
          | Name attribute :: Quoted "size" :: _ when named "attribute" attribute -> `Sized
          | Opening :: rest -> sizing (depth + 1) rest
          | Closing :: _ when depth = 1 -> `Unsized
          | Closing :: rest -> sizing (depth - 1) rest
          | _ :: rest -> sizing depth rest
        in
        unsized (match sizing 0 rest with `Sized -> counts | `Unsized -> bump Unsized file counts) rest
    | _ :: rest -> unsized counts rest
  in
  let found = tokens source in
  let add = Counts.union (fun _ a b -> Some (a + b)) in
  add
    (add (titles Counts.empty found) (unsized Counts.empty (List.map (fun { lexeme; _ } -> lexeme) found)))
    (found
    |> List.filter_map (fun { decl; lexeme } -> if allowed allowances file decl then None else Some lexeme)
    |> walk Counts.empty)

let css allowances ~file source =
  let length = String.length source in
  let kept = Buffer.create length in
  let rec strip index =
    if index >= length then Buffer.contents kept
    else if index + 1 < length && source.[index] = '/' && source.[index + 1] = '*' then
      let rec close index =
        if index + 1 >= length then length
        else if source.[index] = '*' && source.[index + 1] = '/' then index + 2
        else (
          if source.[index] = '\n' then Buffer.add_char kept '\n';
          close (index + 1))
      in
      strip (close (index + 2))
    else (
      Buffer.add_char kept source.[index];
      strip (index + 1))
  in
  List.find_map
    (function Sheet sheet when file = "www/" ^ sheet -> Some Counts.empty | Sheet _ | Module _ | Folder _ | Function _ -> None)
    allowances
  |> Option.value
       ~default:
         (strip 0 |> lines
         |> List.fold_left (fun counts line -> if line = "" then counts else bump Css file counts) Counts.empty)

let union counts = List.fold_left (Counts.union (fun _ a b -> Some (a + b))) Counts.empty counts

let total metric counts =
  Counts.fold (fun (counted, _) count sum -> if counted = metric then sum + count else sum) counts 0

let changes ~baseline counts =
  Counts.merge
    (fun _ was now -> Some (Option.value ~default:0 was, Option.value ~default:0 now))
    baseline counts
  |> Counts.bindings
  |> List.filter_map (fun ((metric, file), (was, now)) ->
         if now > was then Some (Rose { metric; file; was; now })
         else if now < was then Some (Fell { metric; file; was; now })
         else None)

let to_baseline counts =
  "# Law 0's ratchet (docs/design/DESIGN.md §14): every count may only fall. Lower it with\n\
   # `dune exec shell/law0/main.exe -- write shell shell/law0/baseline shell/law0/allowed`.\n"
  ^ (Counts.bindings counts
    |> List.filter (fun (_, count) -> count > 0)
    |> List.map (fun ((metric, file), count) -> Printf.sprintf "%s %s %d\n" (metric_name metric) file count)
    |> String.concat "")
