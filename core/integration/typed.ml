type tool = { call : string; access : Client.access; answer : Schema.t }
type t = { exposed : string list; outline : string; coders : string }

(** An answer's shape with a name for every object in it. *)
type node = Text | Whole | Fraction | Truth | Any | Many of node | Nullable of node | Record of { name : string; members : member list }

(** A member of a named object: its JSON key, its Elm field, and whether every answer has it. *)
and member = { key : string; field : string; need : Schema.need; node : node }

let reserved_types =
  [ "Feed"; "Value"; "Decoder"; "Task"; "Cmd"; "Sub"; "String"; "Int"; "Float"; "Bool"; "List"; "Maybe"; "Result"; "Never"; "Char"; "Order"; "Error"; "Program" ]

let capitalized text = if text = "" then text else String.capitalize_ascii text
let type_name call = match capitalized call with name when List.mem name reserved_types -> name ^ "Answer" | name -> name
let decoder call = call ^ "Decoder"
let coders_heading = "-- Decoders and encoders of the typed answers, generated from their schemas"
let encoder call = "encode" ^ type_name call

let declared tools =
  let keywords = [ "if"; "then"; "else"; "case"; "of"; "let"; "in"; "type"; "module"; "where"; "import"; "exposing"; "as"; "port"; "alias"; "infix"; "effect" ] in
  let words key =
    let finished, current =
      String.fold_left
        (fun (words, current) c ->
          match c with
          | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> (words, current ^ String.make 1 c)
          | _ -> ((if current = "" then words else words @ [ current ]), ""))
        ([], "") key
    in
    if current = "" then finished else finished @ [ current ]
  in
  let joined key =
    match words key with
    | [] -> "value"
    | first :: rest -> (
        let camel = String.uncapitalize_ascii first ^ String.concat "" (List.map capitalized rest) in
        match camel.[0] with '0' .. '9' -> "n" ^ camel | _ -> if List.mem camel keywords then camel ^ "_" else camel)
  in
  let fresh taken wanted =
    let rec go number =
      let name = if number = 1 then wanted else wanted ^ string_of_int number in
      if List.mem name taken then go (number + 1) else name
    in
    go 1
  in
  let singular word =
    let ends suffix = String.ends_with ~suffix word && String.length word > String.length suffix in
    let cut n = String.sub word 0 (String.length word - n) in
    if ends "ies" then cut 3 ^ "y"
    else if ends "sses" || ends "ches" || ends "shes" || ends "xes" then cut 2
    else if ends "ss" || ends "us" || ends "is" then word
    else if ends "s" then cut 1
    else word ^ "Item"
  in
  let tops = List.map (fun tool -> type_name tool.call) tools in
  let named =
    List.fold_left
      (fun (taken, done_) tool ->
        let rec name taken wanted (shape : Schema.t) ~top =
          match shape with
          | Text -> (taken, Text)
          | Whole -> (taken, Whole)
          | Fraction -> (taken, Fraction)
          | Truth -> (taken, Truth)
          | Any -> (taken, Any)
          | Nullable shape ->
              let taken, node = name taken (match top with `Top -> wanted ^ "Value" | `Nested -> wanted) shape ~top:`Nested in
              (taken, Nullable node)
          | Many shape ->
              let taken, node = name taken (match top with `Top -> wanted ^ "Item" | `Nested -> wanted) shape ~top:`Nested in
              (taken, Many node)
          | Fields fields ->
              let record, taken = match top with `Top -> (wanted, taken) | `Nested -> (let record = fresh taken wanted in (record, record :: taken)) in
              let taken, members, _ =
                List.fold_left
                  (fun (taken, members, fields_taken) (field : Schema.field) ->
                    if List.exists (fun member -> member.key = field.key) members then (taken, members, fields_taken)
                    else
                      let elm = fresh fields_taken (joined field.key) in
                      let child = record ^ capitalized (joined field.key) in
                      let child = match field.shape with Many _ | Nullable (Many _) -> record ^ capitalized (singular (joined field.key)) | _ -> child in
                      let taken, node = name taken child field.shape ~top:`Nested in
                      (taken, members @ [ { key = field.key; field = elm; need = field.need; node } ], elm :: fields_taken))
                  (taken, [], []) fields
              in
              (taken, Record { name = record; members })
        in
        let top = type_name tool.call in
        let taken, node = name taken top tool.answer ~top:`Top in
        (taken, done_ @ [ (tool, top, node) ]))
      (reserved_types @ tops, [])
      (List.filter (fun tool -> List.length (List.filter (String.equal (type_name tool.call)) tops) = 1) tools)
    |> snd
  in
  let rec records node =
    match node with
    | Record { members; _ } -> node :: List.concat_map (fun member -> records member.node) members
    | Many node | Nullable node -> records node
    | Text | Whole | Fraction | Truth | Any -> []
  in
  let parens text = if String.contains text ' ' then "(" ^ text ^ ")" else text in
  let rec elm_type = function
    | Text -> "String"
    | Whole -> "Int"
    | Fraction -> "Float"
    | Truth -> "Bool"
    | Any -> "Decode.Value"
    | Many node -> "List " ^ parens (elm_type node)
    | Nullable node -> "Maybe " ^ parens (elm_type node)
    | Record { name; _ } -> name
  in
  let member_type member =
    match (member.need, member.node) with
    | Optional, Nullable node | Optional, node -> "Maybe " ^ parens (elm_type node)
    | Required, node -> elm_type node
  in
  let literal text =
    let buffer = Buffer.create (String.length text + 2) in
    Buffer.add_char buffer '"';
    String.iter
      (function
        | '"' -> Buffer.add_string buffer "\\\""
        | '\\' -> Buffer.add_string buffer "\\\\"
        | '\n' -> Buffer.add_string buffer "\\n"
        | '\r' -> Buffer.add_string buffer "\\r"
        | '\t' -> Buffer.add_string buffer "\\t"
        | c when Char.code c < 0x20 || Char.code c = 0x7f -> Buffer.add_string buffer (Printf.sprintf "\\u{%04X}" (Char.code c))
        | c -> Buffer.add_char buffer c)
      text;
    Buffer.add_char buffer '"';
    Buffer.contents buffer
  in
  let record_decoder ~top name = match top with Some (call, record) when record = name -> decoder call | Some _ | None -> "decode" ^ name in
  let rec decoding ~top = function
    | Text -> "Decode.string"
    | Whole -> "Decode.int"
    | Fraction -> "Decode.float"
    | Truth -> "Decode.bool"
    | Any -> "Decode.value"
    | Many node -> "Decode.list " ^ parens (decoding ~top node)
    | Nullable node -> "Decode.nullable " ^ parens (decoding ~top node)
    | Record { name; _ } -> record_decoder ~top name
  in
  let rec encoding depth node value =
    match node with
    | Text -> "Encode.string " ^ value
    | Whole -> "Encode.int " ^ value
    | Fraction -> "Encode.float " ^ value
    | Truth -> "Encode.bool " ^ value
    | Any -> value
    | Many node ->
        let item = Printf.sprintf "typedItem%d" depth in
        Printf.sprintf "Encode.list (\\%s -> %s) %s" item (encoding (depth + 1) node item) value
    | Nullable node ->
        let some = Printf.sprintf "typedSome%d" depth in
        Printf.sprintf "Maybe.withDefault Encode.null (Maybe.map (\\%s -> %s) %s)" some (encoding (depth + 1) node some) value
    | Record { name; _ } -> "encode" ^ name ^ " " ^ value
  in
  let declarations =
    List.map
      (fun (tool, top, node) ->
        let top_record = match node with Record { name; _ } when name = top -> Some (tool.call, top) | _ -> None in
        let recorded = records node in
        let alias = function
          | Record { name; members } ->
              Printf.sprintf "{-| %s.\n-}\ntype alias %s =\n    { %s\n    }\n"
                (if name = top then "What " ^ tool.call ^ " answers" else "A part of what " ^ tool.call ^ " answers")
                name
                (String.concat "\n    , " (List.map (fun member -> member.field ^ " : " ^ member_type member) members))
          | _ -> ""
        in
        let aliases =
          List.map alias recorded
          @ (match node with Record _ -> [] | node -> [ Printf.sprintf "{-| What %s answers.\n-}\ntype alias %s =\n    %s\n" tool.call top (elm_type node) ])
        in
        let live =
          Printf.sprintf
            "{-| What %s answers, as a Feed that arrives again whenever it changes.\n-}\n%sLive : Encode.Value -> (Feed %s -> msg) -> Sub msg\n%sLive typedArguments typedToMsg =\n    %sFeed typedArguments (\\typedValue -> typedToMsg (Feed.decode %s typedValue))\n"
            tool.call tool.call top tool.call tool.call (decoder tool.call)
        and once =
          Printf.sprintf
            "{-| Calls %s once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.\n-}\n%sOnce : Encode.Value -> (Feed %s -> msg) -> Cmd msg\n%sOnce typedArguments typedToMsg =\n    Live.attempt (\\typedAnswer -> typedToMsg (Feed.answered %s typedAnswer)) (%s typedArguments)\n"
            tool.call tool.call top tool.call (decoder tool.call) tool.call
        in
        let calls = match tool.access with Reads -> [ live; once ] | Changes -> [ once ] in
        let record_coders = function
          | Record { name; members } ->
              let names = List.mapi (fun index _ -> Printf.sprintf "typedV%d" index) members in
              let decoding_member member =
                match (member.need, member.node) with
                | Required, node -> Printf.sprintf "Decode.field %s %s" (literal member.key) (parens (decoding ~top:top_record node))
                | Optional, (Nullable node | node) -> Printf.sprintf "optionalTypedField %s %s" (literal member.key) (parens (decoding ~top:top_record node))
              in
              let encoding_member member =
                let reached = "typedRecord." ^ member.field in
                match (member.need, member.node) with
                | Required, node -> Printf.sprintf "Just ( %s, %s )" (literal member.key) (encoding 1 node reached)
                | Optional, (Nullable node | node) ->
                    Printf.sprintf "Maybe.map (\\typedPresent -> ( %s, %s )) %s" (literal member.key) (encoding 1 node "typedPresent") reached
              in
              let decoder_name = record_decoder ~top:top_record name in
              [
                Printf.sprintf "%s : Decode.Decoder %s\n%s =\n    Decode.succeed (\\%s -> { %s })\n%s\n" decoder_name name decoder_name (String.concat " " names)
                  (String.concat ", " (List.map2 (fun member value -> member.field ^ " = " ^ value) members names))
                  (String.concat "\n" (List.map (fun member -> "        |> andTypedField (" ^ decoding_member member ^ ")") members));
                Printf.sprintf "encode%s : %s -> Encode.Value\nencode%s typedRecord =\n    Encode.object\n        (List.filterMap identity\n            [ %s\n            ]\n        )\n"
                  name name name
                  (String.concat "\n            , " (List.map encoding_member members));
              ]
          | _ -> []
        in
        let coders =
          List.concat_map record_coders recorded
          @
          match node with
          | Record _ -> []
          | node ->
              [
                Printf.sprintf "%s : Decode.Decoder %s\n%s =\n    %s\n" (decoder tool.call) top (decoder tool.call) (decoding ~top:None node);
                Printf.sprintf "encode%s : %s -> Encode.Value\nencode%s typedValue =\n    %s\n" top top top (encoding 1 node "typedValue");
              ]
        in
        ( List.filter_map (function Record { name; _ } -> Some name | _ -> None) recorded
          @ (match node with Record _ -> [] | _ -> [ top ])
          @ [ decoder tool.call; "encode" ^ top ]
          @ List.map (fun suffix -> tool.call ^ suffix) (match tool.access with Reads -> [ "Live"; "Once" ] | Changes -> [ "Once" ]),
          aliases @ calls,
          coders ))
      named
  in
  let helpers =
    match named with
    | [] -> []
    | _ :: _ ->
        [
          "andTypedField : Decode.Decoder a -> Decode.Decoder (a -> b) -> Decode.Decoder b\nandTypedField typedNext typedDecoder =\n    Decode.map2 (\\typedApply typedArgument -> typedApply typedArgument) typedDecoder typedNext\n";
          "optionalTypedField : String -> Decode.Decoder a -> Decode.Decoder (Maybe a)\noptionalTypedField typedKey typedDecoder =\n    Decode.value\n        |> Decode.andThen\n            (\\typedObject ->\n                case Decode.decodeValue (Decode.field typedKey Decode.value) typedObject of\n                    Ok _ ->\n                        Decode.field typedKey (Decode.nullable typedDecoder)\n\n                    Err _ ->\n                        Decode.succeed Nothing\n            )\n";
        ]
  in
  {
    exposed = List.concat_map (fun (exposed, _, _) -> exposed) declarations;
    outline = String.concat "\n\n" (List.concat_map (fun (_, outline, _) -> outline) declarations);
    coders = String.concat "\n\n" (List.concat_map (fun (_, _, coders) -> coders) declarations @ helpers);
  }
