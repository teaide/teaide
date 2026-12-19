type tool = { call : string; access : Client.access; answer : Schema.t }
type t = { exposed : Elm_source.Exposing.item list; outline : Elm_source.Declaration.t list; coders : Elm_source.Declaration.t list }

(** An answer's shape with a name for every object in it. *)
type node = Text | Whole | Fraction | Truth | Any | Many of node | Nullable of node | Record of { name : string; members : member list }

(** A member of a named object: its JSON key, its Elm field, and whether every answer has it. *)
and member = { key : string; field : string; need : Schema.need; node : node }

let reserved_types =
  [ "Feed"; "Value"; "Decoder"; "Task"; "Cmd"; "Sub"; "String"; "Int"; "Float"; "Bool"; "List"; "Maybe"; "Result"; "Never"; "Char"; "Order"; "Error"; "Program" ]

let capitalized text = if text = "" then text else String.capitalize_ascii text
let type_name call = match capitalized call with name when List.mem name reserved_types -> name ^ "Answer" | name -> name
let decoder call = call ^ "Decoder"
let coders_said = "Decoders and encoders of the typed answers, generated from their schemas"
let coders_heading = "-- " ^ coders_said
let encoder call = "encode" ^ type_name call

let declared tools =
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
        match (camel.[0], Elm_source.Lower.of_string camel) with
        | '0' .. '9', _ -> "n" ^ camel
        | _, Error (`Lower (Reserved _)) -> camel ^ "_"
        | _, (Ok _ | Error (`Lower (Misshaped _))) -> camel)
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
      (List.filter
         (fun tool -> List.length (List.filter (String.equal (type_name tool.call)) tops) = 1 && Result.is_ok (Elm_source.Lower.of_string tool.call))
         tools)
    |> snd
  in
  let rec records node =
    match node with
    | Record { members; _ } -> node :: List.concat_map (fun member -> records member.node) members
    | Many node | Nullable node -> records node
    | Text | Whole | Fraction | Truth | Any -> []
  in
  let open Elm_source in
  let lambda name body = Expr.Lambda (Build.bound name, [], body) in
  let rec elm_type = function
    | Text -> Build.named "String" []
    | Whole -> Build.named "Int" []
    | Fraction -> Build.named "Float" []
    | Truth -> Build.named "Bool" []
    | Any -> Build.named ~qualifier:"Decode" "Value" []
    | Many node -> Build.named "List" [ elm_type node ]
    | Nullable node -> Build.named "Maybe" [ elm_type node ]
    | Record { name; _ } -> Build.named name []
  in
  let member_type member =
    match (member.need, member.node) with Optional, Nullable node | Optional, node -> Build.named "Maybe" [ elm_type node ] | Required, node -> elm_type node
  in
  let record_decoder ~top name = match top with Some (call, record) when record = name -> decoder call | Some _ | None -> "decode" ^ name in
  let rec decoding ~top = function
    | Text -> Build.value "Decode" "string"
    | Whole -> Build.value "Decode" "int"
    | Fraction -> Build.value "Decode" "float"
    | Truth -> Build.value "Decode" "bool"
    | Any -> Build.value "Decode" "value"
    | Many node -> Build.apply (Build.value "Decode" "list") [ decoding ~top node ]
    | Nullable node -> Build.apply (Build.value "Decode" "nullable") [ decoding ~top node ]
    | Record { name; _ } -> Build.variable (record_decoder ~top name)
  in
  let rec encoding depth node reached =
    match node with
    | Text -> Build.apply (Build.value "Encode" "string") [ reached ]
    | Whole -> Build.apply (Build.value "Encode" "int") [ reached ]
    | Fraction -> Build.apply (Build.value "Encode" "float") [ reached ]
    | Truth -> Build.apply (Build.value "Encode" "bool") [ reached ]
    | Any -> reached
    | Many node ->
        let item = Printf.sprintf "typedItem%d" depth in
        Build.apply (Build.value "Encode" "list") [ lambda item (encoding (depth + 1) node (Build.variable item)); reached ]
    | Nullable node ->
        let some = Printf.sprintf "typedSome%d" depth in
        Build.apply (Build.value "Maybe" "withDefault") [ Build.value "Encode" "null"; Build.apply (Build.value "Maybe" "map") [ lambda some (encoding (depth + 1) node (Build.variable some)); reached ] ]
    | Record { name; _ } -> Build.apply (Build.variable ("encode" ^ name)) [ reached ]
  in
  let defined ?doc ?annotation name arguments body =
    Declaration.Value { doc; annotation; name = Lower.known name; arguments = List.map Build.bound arguments; body }
  in
  let encode_value = Build.named ~qualifier:"Encode" "Value" [] and decoder_of t = Build.named ~qualifier:"Decode" "Decoder" [ t ] in
  let message = Type.Variable (Lower.known "msg") in
  let declarations =
    List.map
      (fun (tool, top, node) ->
        let top_record = match node with Record { name; _ } when name = top -> Some (tool.call, top) | _ -> None in
        let recorded = records node in
        let alias = function
          | Record { name; members } ->
              [
                Declaration.Alias
                  {
                    doc = Some ((if name = top then "What " ^ tool.call ^ " answers" else "A part of what " ^ tool.call ^ " answers") ^ ".");
                    name = Upper.known name;
                    body = Record (List.map (fun member -> (Lower.known member.field, member_type member)) members);
                  };
              ]
          | _ -> []
        in
        let aliases =
          List.concat_map alias recorded
          @ (match node with Record _ -> [] | node -> [ Declaration.Alias { doc = Some ("What " ^ tool.call ^ " answers."); name = Upper.known top; body = elm_type node } ])
        in
        let fed result = Build.arrows [ encode_value; Type.Function (Build.named "Feed" [ Build.named top [] ], message) ] (Build.named result [ message ]) in
        let live =
          defined
            ~doc:("What " ^ tool.call ^ " answers, as a Feed that arrives again whenever it changes.")
            ~annotation:(fed "Sub") (tool.call ^ "Live") [ "typedArguments"; "typedToMsg" ]
            (Build.apply
               (Build.variable (tool.call ^ "Feed"))
               [
                 Build.variable "typedArguments";
                 lambda "typedValue" (Build.apply (Build.variable "typedToMsg") [ Build.apply (Build.value "Feed" "decode") [ Build.variable (decoder tool.call); Build.variable "typedValue" ] ]);
               ])
        and once =
          defined
            ~doc:("Calls " ^ tool.call ^ " once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.")
            ~annotation:(fed "Cmd") (tool.call ^ "Once") [ "typedArguments"; "typedToMsg" ]
            (Build.apply (Build.value "Live" "attempt")
               [
                 lambda "typedAnswer" (Build.apply (Build.variable "typedToMsg") [ Build.apply (Build.value "Feed" "answered") [ Build.variable (decoder tool.call); Build.variable "typedAnswer" ] ]);
                 Build.apply (Build.variable tool.call) [ Build.variable "typedArguments" ];
               ])
        in
        let calls = match tool.access with Reads -> [ live; once ] | Changes -> [ once ] in
        let record_coders = function
          | Record { name; members } ->
              let names = List.mapi (fun index _ -> Printf.sprintf "typedV%d" index) members in
              let decoding_member member =
                match (member.need, member.node) with
                | Required, node -> Build.apply (Build.value "Decode" "field") [ String member.key; decoding ~top:top_record node ]
                | Optional, (Nullable node | node) -> Build.apply (Build.variable "optionalTypedField") [ String member.key; decoding ~top:top_record node ]
              in
              let encoding_member member =
                let reached = Expr.Field (Lower.known "typedRecord", Lower.known member.field) in
                match (member.need, member.node) with
                | Required, node -> Build.apply (Build.constructor "Just") [ Tuple (String member.key, encoding 1 node reached, None) ]
                | Optional, (Nullable node | node) ->
                    Build.apply (Build.value "Maybe" "map") [ lambda "typedPresent" (Tuple (String member.key, encoding 1 node (Build.variable "typedPresent"), None)); reached ]
              in
              let decoder_name = record_decoder ~top:top_record name in
              let built = Expr.Record (List.map2 (fun member value -> (Lower.known member.field, Build.variable value)) members names) in
              [
                defined ~annotation:(decoder_of (Build.named name [])) decoder_name []
                  (match (names, members) with
                  | first :: rest, member :: others ->
                      Pipe
                        ( Build.apply (Build.value "Decode" "succeed") [ Lambda (Build.bound first, List.map Build.bound rest, built) ],
                          Build.apply (Build.variable "andTypedField") [ decoding_member member ],
                          List.map (fun member -> Build.apply (Build.variable "andTypedField") [ decoding_member member ]) others )
                  | [], _ | _, [] -> Build.apply (Build.value "Decode" "succeed") [ built ]);
                defined ~annotation:(Type.Function (Build.named name [], encode_value)) ("encode" ^ name) [ "typedRecord" ]
                  (Build.apply (Build.value "Encode" "object") [ Build.apply (Build.value "List" "filterMap") [ Build.variable "identity"; List (List.map encoding_member members) ] ]);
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
                defined ~annotation:(decoder_of (Build.named top [])) (decoder tool.call) [] (decoding ~top:None node);
                defined ~annotation:(Type.Function (Build.named top [], encode_value)) ("encode" ^ top) [ "typedValue" ] (encoding 1 node (Build.variable "typedValue"));
              ]
        in
        ( List.filter_map (function Record { name; _ } -> Some (Exposing.Type (Upper.known name)) | _ -> None) recorded
          @ (match node with Record _ -> [] | _ -> [ Exposing.Type (Upper.known top) ])
          @ List.map
              (fun name -> Exposing.Value (Lower.known name))
              ([ decoder tool.call; "encode" ^ top ] @ List.map (fun suffix -> tool.call ^ suffix) (match tool.access with Reads -> [ "Live"; "Once" ] | Changes -> [ "Once" ])),
          aliases @ calls,
          coders ))
      named
  in
  let helpers =
    let a = Type.Variable (Lower.known "a") and b = Type.Variable (Lower.known "b") in
    match named with
    | [] -> []
    | _ :: _ ->
        [
          defined
            ~annotation:(Build.arrows [ decoder_of a; decoder_of (Type.Function (a, b)) ] (decoder_of b))
            "andTypedField" [ "typedNext"; "typedDecoder" ]
            (Build.apply (Build.value "Decode" "map2")
               [
                 Lambda (Build.bound "typedApply", [ Build.bound "typedArgument" ], Build.apply (Build.variable "typedApply") [ Build.variable "typedArgument" ]);
                 Build.variable "typedDecoder";
                 Build.variable "typedNext";
               ]);
          defined
            ~annotation:(Build.arrows [ Build.named "String" []; decoder_of a ] (decoder_of (Build.named "Maybe" [ a ])))
            "optionalTypedField" [ "typedKey"; "typedDecoder" ]
            (Pipe
               ( Build.value "Decode" "value",
                 Build.apply (Build.value "Decode" "andThen")
                   [
                     lambda "typedObject"
                       (Case
                          ( Build.apply (Build.value "Decode" "decodeValue") [ Build.apply (Build.value "Decode" "field") [ Build.variable "typedKey"; Build.value "Decode" "value" ]; Build.variable "typedObject" ],
                            ( Build.matching "Ok" [ Anything ],
                              Build.apply (Build.value "Decode" "field") [ Build.variable "typedKey"; Build.apply (Build.value "Decode" "nullable") [ Build.variable "typedDecoder" ] ] ),
                            [ (Build.matching "Err" [ Anything ], Build.apply (Build.value "Decode" "succeed") [ Build.constructor "Nothing" ]) ]
                          ));
                   ],
                 [] ));
        ]
  in
  {
    exposed = List.concat_map (fun (exposed, _, _) -> exposed) declarations;
    outline = List.concat_map (fun (_, outline, _) -> outline) declarations;
    coders =
      (match declarations with [] -> [] | _ :: _ -> [ Declaration.Comment coders_said ])
      @ List.concat_map (fun (_, _, coders) -> coders) declarations
      @ helpers;
  }
