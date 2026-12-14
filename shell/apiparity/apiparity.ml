type message = Command | Event | Reply
type entry = { message : message; kind : string }
type change = Added of entry | Dropped of entry

(** A token of Elm source: a name with its qualifier, a type colon, a string's contents or any other mark. *)
type lexeme = Name of string | Colon | Literal of string | Mark of string

(** Where a token stands on its line: first, at this column, or after another token. *)
type place = Leading of int | Inner

type token = { lexeme : lexeme; place : place }

(** Whether a shell module's tokens are values, or a type down to the next line at or left of this column. *)
type context = Values | Types of int

let tokens text =
  let length = String.length text in
  let at i = if i < length then Some text.[i] else None in
  let rec skip_line i = match at i with None -> i | Some '\n' -> i | Some _ -> skip_line (i + 1) in
  let rec skip_block depth i =
    match (at i, at (i + 1)) with
    | None, _ -> i
    | Some '-', Some '}' -> if depth = 1 then i + 2 else skip_block (depth - 1) (i + 2)
    | Some '{', Some '-' -> skip_block (depth + 1) (i + 2)
    | Some _, _ -> skip_block depth (i + 1)
  in
  let rec string_end close i =
    match at i with
    | None -> i
    | Some '\\' -> string_end close (i + 2)
    | Some _ when i + String.length close <= length && String.sub text i (String.length close) = close -> i
    | Some _ -> string_end close (i + 1)
  in
  let word = function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' -> true | _ -> false in
  let rec name_end i =
    match (at i, at (i + 1)) with
    | Some c, _ when word c -> name_end (i + 1)
    | Some '.', Some ('a' .. 'z' | 'A' .. 'Z') -> name_end (i + 1)
    | _ -> i
  in
  let rec go i line_start leading found =
    let place = match leading with `Fresh -> Leading (i - line_start) | `Taken -> Inner in
    let emitted lexeme next = go next line_start `Taken ({ lexeme; place } :: found) in
    match (at i, at (i + 1), at (i + 2)) with
    | None, _, _ -> List.rev found
    | Some '\n', _, _ -> go (i + 1) (i + 1) `Fresh found
    | Some (' ' | '\t' | '\r'), _, _ -> go (i + 1) line_start leading found
    | Some '-', Some '-', _ -> go (skip_line i) line_start leading found
    | Some '{', Some '-', _ ->
        let next = skip_block 1 (i + 2) in
        let line_start, leading =
          Option.fold ~none:(line_start, leading)
            ~some:(fun newline -> (newline + 1, `Fresh))
            (Option.bind (String.rindex_from_opt text (next - 1) '\n') (fun newline -> if newline >= i then Some newline else None))
        in
        go next line_start leading found
    | Some '"', Some '"', Some '"' ->
        let close = string_end "\"\"\"" (i + 3) in
        emitted (Literal (String.sub text (i + 3) (close - i - 3))) (close + 3)
    | Some '"', _, _ ->
        let close = string_end "\"" (i + 1) in
        emitted (Literal (String.sub text (i + 1) (close - i - 1))) (close + 1)
    | Some '\'', _, _ -> emitted (Mark "'") (string_end "'" (i + 1) + 1)
    | Some ':', Some ':', _ -> emitted (Mark "::") (i + 2)
    | Some ':', _, _ -> emitted Colon (i + 1)
    | Some '.', Some '.', _ -> emitted (Mark "..") (i + 2)
    | Some ('a' .. 'z' | 'A' .. 'Z' | '_'), _, _ ->
        let close = name_end i in
        emitted (Name (String.sub text i (close - i))) close
    | Some c, _, _ when word c ->
        let rec digits j = match at j with Some c when word c || c = '.' -> digits (j + 1) | _ -> j in
        emitted (Mark "0") (digits i)
    | Some c, _, _ -> emitted (Mark (String.make 1 c)) (i + 1)
  in
  go 0 0 `Fresh []

let catalogue (schema : Schema.t) =
  List.concat_map
    (fun (union, message, (messages : Schema.message list)) ->
      List.map (fun (found : Schema.message) -> (Names.elm_constructor found.kind, (union, { message; kind = found.kind }))) messages)
    [ ("Command", Command, (List.map Schema.message_of_command schema.commands)); ("Body", Event, schema.events); ("Reply", Reply, schema.replies) ]

let shell schema text =
  let constructors = catalogue schema in
  let found = tokens text in
  let rec imports = function
    | { lexeme = Name "import"; place = Leading 0 } :: { lexeme = Name "Protocol"; _ } :: rest ->
        let rec span kept = function
          | ({ place = Inner; _ } as token) :: rest -> span (token :: kept) rest
          | rest -> (List.rev kept, rest)
        in
        let clause, rest = span [] rest in
        let rec opened = function
          | { lexeme = Name union; _ } :: { lexeme = Mark "("; _ } :: { lexeme = Mark ".."; _ } :: { lexeme = Mark ")"; _ } :: rest ->
              (if union = "exposing" then [ "Command"; "Body"; "Reply" ] else [ union ]) @ opened rest
          | _ :: rest -> opened rest
          | [] -> []
        in
        let qualifier =
          let rec named = function
            | { lexeme = Name "as"; _ } :: { lexeme = Name alias; _ } :: _ -> alias
            | _ :: rest -> named rest
            | [] -> "Protocol"
          in
          named clause
        in
        (qualifier, opened clause) :: imports rest
    | _ :: rest -> imports rest
    | [] -> []
  in
  let qualifiers = List.map fst (imports found) and opened = List.concat_map snd (imports found) in
  let used name =
    match String.rindex_opt name '.' with
    | Some dot ->
        Option.bind (List.assoc_opt (String.sub name (dot + 1) (String.length name - dot - 1)) constructors) (fun (_, entry) ->
            Option.map (fun _ -> entry) (List.find_opt (String.equal (String.sub name 0 dot)) qualifiers))
    | None -> Option.bind (List.assoc_opt name constructors) (fun (union, entry) -> Option.map (fun _ -> entry) (List.find_opt (String.equal union) opened))
  in
  let rec walk context tokens =
    match (context, tokens) with
    | _, [] -> []
    | Types deepest, ({ place = Leading column; _ } :: _ as rest) when column <= deepest -> walk Values rest
    | Types _, _ :: rest -> walk context rest
    | Values, { lexeme = Name "type"; place = Leading 0 } :: rest -> walk (Types 0) rest
    | Values, { lexeme = Name name; place = Leading column } :: { lexeme = Colon; _ } :: rest when Char.lowercase_ascii name.[0] = name.[0] ->
        walk (Types column) rest
    | Values, { lexeme = Name name; _ } :: rest -> Option.to_list (used name) @ walk context rest
    | Values, _ :: rest -> walk context rest
  in
  List.sort_uniq compare (walk Values found)

let widget (schema : Schema.t) text =
  let kinds message (messages : Schema.message list) = List.map (fun (found : Schema.message) -> (found.kind, { message; kind = found.kind })) messages in
  let commands = kinds Command (List.map Schema.message_of_command schema.commands) @ kinds Reply schema.replies and events = kinds Event schema.events in
  let rec definitions current kept = function
    | [] -> List.rev (List.rev current :: kept)
    | ({ place = Leading 0; _ } as token) :: rest -> definitions [ token ] (List.rev current :: kept) rest
    | token :: rest -> definitions (token :: current) kept rest
  in
  let rec listened = function
    | { lexeme = Name "Live.listen"; _ } :: { lexeme = Literal source; _ } :: rest ->
        Option.to_list (List.assoc_opt source events) @ listened rest
    | _ :: rest -> listened rest
    | [] -> []
  in
  let called definition =
    Option.fold ~none:[]
      ~some:(fun _ -> List.filter_map (function { lexeme = Literal literal; _ } -> List.assoc_opt literal commands | _ -> None) definition)
      (List.find_opt (fun token -> token.lexeme = Name "Elm.Kernel.Agent.call") definition)
  in
  let found = tokens text in
  List.sort_uniq compare (listened found @ List.concat_map called (definitions [] [] found))

let mcp (schema : Schema.t) ~tools =
  List.sort_uniq compare
    (List.filter_map (fun (command : Schema.command) -> if List.mem command.kind tools then Some { message = Command; kind = command.kind } else None) schema.commands
    @ List.map (fun (event : Schema.message) -> { message = Event; kind = event.kind }) schema.events
    @ List.map (fun (reply : Schema.message) -> { message = Reply; kind = reply.kind }) schema.replies)

let unreached ~used ~reached = List.sort_uniq compare (List.filter (fun entry -> not (List.mem entry reached)) used)

type column = Widgets | Mcp

let named entry = (match entry.message with Command -> "command " | Event -> "event " | Reply -> "reply ") ^ entry.kind

let baseline text =
  List.fold_right
    (fun line kept ->
      Result.bind kept (fun kept ->
          match String.split_on_char ' ' (String.trim line) with
          | [ "" ] -> Ok kept
          | first :: _ when String.length first > 0 && first.[0] = '#' -> Ok kept
          | [ "command"; kind ] -> Ok ({ message = Command; kind } :: kept)
          | [ "event"; kind ] -> Ok ({ message = Event; kind } :: kept)
          | [ "reply"; kind ] -> Ok ({ message = Reply; kind } :: kept)
          | _ -> Error (`Apiparity ("a baseline line is command, event or reply and a kind, not: " ^ line))))
    (String.split_on_char '\n' text) (Ok [])
  |> Result.map (List.sort_uniq compare)

let to_baseline column entries =
  String.concat "\n"
    ((match column with
     | Widgets -> "# The API parity ratchet (docs/dev.md): what built-in apps use that no widget can reach yet. It may only shrink;"
     | Mcp -> "# The API parity ratchet (docs/mcp.md): what widgets use that no MCP tool reaches yet. It may only shrink;")
     :: [ "# lower it with `dune exec shell/apiparity/main.exe -- write shell/src core/widgets/lib shell/apiparity/baseline shell/apiparity/baseline-mcp`." ]
    @ List.map named (List.sort_uniq compare entries))
  ^ "\n"

let changes ~baseline current =
  List.map (fun entry -> Added entry) (List.filter (fun entry -> not (List.mem entry baseline)) current)
  @ List.map (fun entry -> Dropped entry) (List.filter (fun entry -> not (List.mem entry current)) baseline)
