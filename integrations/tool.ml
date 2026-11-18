(** What a tool takes, as MCP describes it with JSON Schema. *)
type field = { key : string; kind : [ `String | `Integer | `Object ]; about : string; need : [ `Required | `Optional ] }

(** Whether a call only reads, or changes something outside; MCP's [readOnlyHint]. *)
type access = Reads | Changes

(** One tool a server offers: its schema and what it does with arguments, failing with ['failure]. *)
type 'failure t = { name : string; about : string; access : access; fields : field list; run : Yojson.Safe.t -> (Yojson.Safe.t, 'failure) result }

(** Why a call failed: a stable code, the id it concerns, and a short English text. *)
type failure = { code : string; id : Yojson.Safe.t; text : string }

let required key kind about = { key; kind; about; need = `Required }
let optional key kind about = { key; kind; about; need = `Optional }

let listed (tool : _ t) =
  `Assoc
    [
      ("name", `String tool.name);
      ("description", `String tool.about);
      ("annotations", `Assoc [ ("readOnlyHint", `Bool (tool.access = Reads)) ]);
      ( "inputSchema",
        `Assoc
          [
            ("type", `String "object");
            ( "properties",
              `Assoc
                (List.map
                   (fun field ->
                     ( field.key,
                       `Assoc
                         [
                           ( "type",
                             `String (match field.kind with `String -> "string" | `Integer -> "integer" | `Object -> "object") );
                           ("description", `String field.about);
                         ] ))
                   tool.fields) );
            ( "required",
              `List (List.filter_map (fun f -> if f.need = `Required then Some (`String f.key) else None) tool.fields) );
          ] );
    ]

let text arguments key = Yojson.Safe.Util.(to_string_option (member key arguments))
let number arguments key ~default = Option.value ~default (Yojson.Safe.Util.to_int_option (Yojson.Safe.Util.member key arguments))
let needed arguments key = Option.to_result ~none:("Нужен аргумент " ^ key) (text arguments key)

let given arguments key =
  Option.to_result ~none:{ code = "missing_argument"; id = `String key; text = "Missing argument " ^ key } (text arguments key)

let given_number arguments key =
  Option.to_result
    ~none:{ code = "missing_argument"; id = `String key; text = "Missing numeric argument " ^ key }
    (match Yojson.Safe.Util.member key arguments with `Int n -> Some n | `String s -> int_of_string_opt s | _ -> None)

let unknown thing (id : [ `String of string | `Int of int ]) =
  {
    code = "unknown_" ^ thing;
    id = (id :> Yojson.Safe.t);
    text = Printf.sprintf "No %s %s" thing (match id with `String name -> name | `Int number -> string_of_int number);
  }
