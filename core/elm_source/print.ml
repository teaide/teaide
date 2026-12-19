let width = 120
let indented n lines = List.map (fun line -> match String.length line with 0 -> line | _ -> String.make n ' ' ^ line) lines
let led lead lines = match lines with [] -> [ lead ] | first :: rest -> (lead ^ first) :: rest

let qualified qualifier name =
  Option.fold ~none:(Upper.to_string name) ~some:(fun qualifier -> Module_name.to_string qualifier ^ "." ^ Upper.to_string name) qualifier

let quoted text =
  let buffer = Buffer.create (String.length text + 2) in
  Buffer.add_char buffer '"';
  String.iter
    (function
      | '"' -> Buffer.add_string buffer "\\\""
      | '\\' -> Buffer.add_string buffer "\\\\"
      | '\n' -> Buffer.add_string buffer "\\n"
      | '\r' -> Buffer.add_string buffer "\\r"
      | '\t' -> Buffer.add_string buffer "\\t"
      | '`' -> Buffer.add_string buffer "\\u{0060}"
      | c when Char.code c < 0x20 || Char.code c = 0x7f -> Buffer.add_string buffer (Printf.sprintf "\\u{%04X}" (Char.code c))
      | c -> Buffer.add_char buffer c)
    text;
  Buffer.add_char buffer '"';
  Buffer.contents buffer

let rec pattern ~at (p : Pattern.t) =
  match (p, at) with
  | Variable name, _ -> Lower.to_string name
  | Anything, _ -> "_"
  | Constructor { qualifier; name; arguments = [] }, _ -> qualified qualifier name
  | Constructor { qualifier; name; arguments }, at -> (
      let applied = String.concat " " (qualified qualifier name :: List.map (pattern ~at:`Argument) arguments) in
      match at with `Argument -> "(" ^ applied ^ ")" | `Top -> applied)

let rec type_ ~at (t : Type.t) =
  match (t, at) with
  | Variable name, _ -> Lower.to_string name
  | Unit, _ -> "()"
  | Named { qualifier; name; arguments = [] }, _ -> qualified qualifier name
  | Named { qualifier; name; arguments }, at -> (
      let applied = String.concat " " (qualified qualifier name :: List.map (type_ ~at:`Argument) arguments) in
      match at with `Argument -> "(" ^ applied ^ ")" | `Left | `Top -> applied)
  | Function (argument, result), at -> (
      let arrow = type_ ~at:`Left argument ^ " -> " ^ type_ ~at:`Top result in
      match at with `Argument | `Left -> "(" ^ arrow ^ ")" | `Top -> arrow)
  | Record [], _ -> "{}"
  | Record fields, _ -> "{ " ^ String.concat ", " (List.map (fun (field, t) -> Lower.to_string field ^ " : " ^ type_ ~at:`Top t) fields) ^ " }"

let number = function
  | value when value = min_int -> "(" ^ string_of_int (value + 1) ^ " - 1)"
  | value when value < 0 -> "(" ^ string_of_int value ^ ")"
  | value -> string_of_int value

let fraction finite =
  let value = Expr.Finite.to_float finite in
  let written =
    Option.value ~default:(Printf.sprintf "%.17g" value)
      (List.find_map
         (fun digits -> match Printf.sprintf "%.*g" digits value with text when float_of_string text = value -> Some text | _ -> None)
         [ 15; 16 ])
  in
  let written = match String.exists (function '.' | 'e' -> true | _ -> false) written with true -> written | false -> written ^ ".0" in
  match Float.sign_bit value with true -> "(" ^ written ^ ")" | false -> written

let wrapping position (e : Expr.t) =
  match (position, e) with
  | _, (Pipe _ | Lambda _ | Case _ | Let _) | `Argument, (Apply _ | Append _) | `Left, Append _ -> `Wrapped
  | (`Argument | `Left | `Right), _ -> `Bare

let rec flat (e : Expr.t) =
  let all items = List.fold_right (fun item kept -> Option.bind item (fun item -> Option.map (List.cons item) kept)) items (Some []) in
  let placed position e = Option.map (fun text -> match wrapping position e with `Wrapped -> "(" ^ text ^ ")" | `Bare -> text) (flat e) in
  match e with
  | Variable name -> Some (Lower.to_string name)
  | Value (qualifier, name) -> Some (Module_name.to_string qualifier ^ "." ^ Lower.to_string name)
  | Constructor { qualifier; name } -> Some (qualified qualifier name)
  | Field (record, field) -> Some (Lower.to_string record ^ "." ^ Lower.to_string field)
  | String text -> Some (quoted text)
  | Int value -> Some (number value)
  | Float value -> Some (fraction value)
  | Apply (f, first, rest) -> Option.map (String.concat " ") (all (List.map (placed `Argument) (f :: first :: rest)))
  | Append (left, right) -> Option.bind (placed `Left left) (fun left -> Option.map (fun right -> left ^ " ++ " ^ right) (placed `Right right))
  | Pipe _ | Case _ | Let _ -> None
  | Record [] -> Some "{}"
  | Record fields ->
      Option.map
        (fun fields -> "{ " ^ String.concat ", " fields ^ " }")
        (all (List.map (fun (field, value) -> Option.map (fun value -> Lower.to_string field ^ " = " ^ value) (flat value)) fields))
  | List [] -> Some "[]"
  | List items -> Option.map (fun items -> "[ " ^ String.concat ", " items ^ " ]") (all (List.map flat items))
  | Tuple (first, second, third) ->
      Option.map (fun items -> "( " ^ String.concat ", " items ^ " )") (all (List.map flat (first :: second :: Option.to_list third)))
  | Lambda (first, rest, body) ->
      Option.map (fun body -> "\\" ^ String.concat " " (List.map (pattern ~at:`Argument) (first :: rest)) ^ " -> " ^ body) (flat body)

let rec block ~column (e : Expr.t) =
  match flat e with
  | Some text when column + String.length text <= width -> [ text ]
  | shown -> (
      let placed position ~column e =
        match (wrapping position e, block ~column:(column + 1) e) with
        | `Bare, lines -> lines
        | `Wrapped, [ line ] -> [ "(" ^ line ^ ")" ]
        | `Wrapped, lines -> led "(" lines @ [ ")" ]
      in
      let items opening closing elements =
        List.concat
          (List.mapi
             (fun index element ->
               led (match index with 0 -> opening ^ " " | _ -> ", ") (match element with [] -> [] | first :: rest -> first :: indented 2 rest))
             elements)
        @ [ closing ]
      in
      match e with
      | Apply (f, first, rest) -> (
          let others = List.concat_map (fun e -> indented 4 (placed `Argument ~column:(column + 4) e)) in
          match (placed `Argument ~column f, placed `Argument ~column:(column + 4) first) with
          | [ head ], [ argument ] -> (head ^ " " ^ argument) :: others rest
          | head, leading -> head @ indented 4 leading @ others rest)
      | Append (left, right) -> placed `Left ~column left @ indented 4 (led "++ " (placed `Right ~column:(column + 7) right))
      | Pipe (head, first, rest) ->
          placed `Right ~column head @ List.concat_map (fun stage -> indented 4 (led "|> " (placed `Right ~column:(column + 7) stage))) (first :: rest)
      | Record (_ :: _ as fields) ->
          List.concat
            (List.mapi
               (fun index (field, value) ->
                 let lead = (match index with 0 -> "{ " | _ -> ", ") ^ Lower.to_string field ^ " =" in
                 match block ~column:(column + 4) value with
                 | [ line ]
                   when column + String.length lead + 1 + String.length line <= width
                        || match value with Variable _ | Value _ | Constructor _ | Field _ | String _ | Int _ | Float _ | Record [] | List [] -> true | _ -> false ->
                     [ lead ^ " " ^ line ]
                 | lines -> lead :: indented 4 lines)
               fields)
          @ [ "}" ]
      | List (_ :: _ as elements) -> items "[" "]" (List.map (block ~column:(column + 2)) elements)
      | Tuple (first, second, third) -> items "(" ")" (List.map (block ~column:(column + 2)) (first :: second :: Option.to_list third))
      | Lambda (first, rest, body) ->
          ("\\" ^ String.concat " " (List.map (pattern ~at:`Argument) (first :: rest)) ^ " ->") :: indented 4 (block ~column:(column + 4) body)
      | Case (scrutinee, first, rest) ->
          (match block ~column:(column + 5) scrutinee with [ line ] -> [ "case " ^ line ^ " of" ] | lines -> ("case" :: indented 4 lines) @ [ "of" ])
          @ List.concat
              (List.mapi
                 (fun index (matched, body) ->
                   (match index with 0 -> [] | _ -> [ "" ]) @ indented 4 ((pattern ~at:`Top matched ^ " ->") :: indented 4 (block ~column:(column + 8) body)))
                 (first :: rest))
      | Let (first, rest, body) ->
          ("let"
          :: List.concat
               (List.mapi
                  (fun index (name, value) ->
                    (match index with 0 -> [] | _ -> [ "" ]) @ indented 4 ((Lower.to_string name ^ " =") :: indented 4 (block ~column:(column + 8) value)))
                  (first :: rest)))
          @ ("in" :: block ~column body)
      | Variable _ | Value _ | Constructor _ | Field _ | String _ | Int _ | Float _ | Record [] | List [] -> Option.to_list shown)

let commented text =
  let buffer = Buffer.create (String.length text) in
  String.iteri
    (fun index c ->
      Buffer.add_char buffer c;
      match (c, if index + 1 < String.length text then Some text.[index + 1] else None) with
      | '{', Some '-' | '-', Some '}' -> Buffer.add_char buffer ' '
      | _ -> ())
    text;
  Buffer.contents buffer

let documented doc = Option.fold ~none:[] ~some:(fun text -> led "{-| " (String.split_on_char '\n' (commented text)) @ [ "-}" ]) doc

let declaration (d : Declaration.t) =
  match d with
  | Value { doc; annotation; name; arguments; body } ->
      let name = Lower.to_string name in
      documented doc
      @ Option.fold ~none:[] ~some:(fun t -> [ name ^ " : " ^ type_ ~at:`Top t ]) annotation
      @ [ String.concat " " ((name :: List.map (pattern ~at:`Argument) arguments) @ [ "=" ]) ]
      @ indented 4 (block ~column:4 body)
  | Alias { doc; name; body } ->
      documented doc
      @ [ "type alias " ^ Upper.to_string name ^ " =" ]
      @ indented 4
          (match body with
          | Record (_ :: _ as fields) ->
              List.mapi (fun index (field, t) -> (match index with 0 -> "{ " | _ -> ", ") ^ Lower.to_string field ^ " : " ^ type_ ~at:`Top t) fields @ [ "}" ]
          | body -> [ type_ ~at:`Top body ])
  | Custom { doc; name; constructors = first, rest } ->
      let constructor (c : Declaration.constructor) = String.concat " " (Upper.to_string c.name :: List.map (type_ ~at:`Argument) c.arguments) in
      documented doc @ [ "type " ^ Upper.to_string name ] @ indented 4 (("= " ^ constructor first) :: List.map (fun c -> "| " ^ constructor c) rest)
  | Comment text -> List.map (fun line -> "-- " ^ line) (String.split_on_char '\n' text)

let exposing (t : Exposing.t) =
  match t with
  | Everything -> "(..)"
  | Only (first, rest) ->
      "("
      ^ String.concat ", "
          (List.map
             (function
               | Exposing.Value name -> Lower.to_string name | Type name -> Upper.to_string name | Type_open name -> Upper.to_string name ^ "(..)")
             (first :: rest))
      ^ ")"

let header name exposed = "module " ^ Module_name.to_string name ^ " exposing " ^ exposing exposed

let import (i : Import.t) =
  String.concat ""
    ([ "import "; Module_name.to_string i.name ]
    @ Option.fold ~none:[] ~some:(fun alias -> [ " as "; Upper.to_string alias ]) i.alias
    @ Option.fold ~none:[] ~some:(fun exposed -> [ " exposing "; exposing exposed ]) i.exposing)
