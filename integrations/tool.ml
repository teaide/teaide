(** What a tool takes, as MCP describes it with JSON Schema. *)
type field = {
  key : string;
  kind : [ `String | `Integer | `Boolean | `Strings | `Object | `Objects | `Choice of string list ];
  about : string;
  need : [ `Required | `Optional ];
}

(** Whether a call only reads, or changes something outside; MCP's [readOnlyHint]. *)
type access = Reads | Changes

(** Why a call failed: a stable code, the id it concerns, and a short English text. *)
type failure = { code : string; id : Yojson.Safe.t; text : string }

(** One tool a server offers: its schema and what it does with arguments. *)
type t = { name : string; about : string; access : access; fields : field list; run : Yojson.Safe.t -> (Yojson.Safe.t, failure) result }

let required key kind about = { key; kind; about; need = `Required }
let optional key kind about = { key; kind; about; need = `Optional }
let coded failure = `Assoc [ ("code", `String failure.code); ("id", failure.id) ]
let text arguments key = Yojson.Safe.Util.(to_string_option (member key arguments))
let number arguments key ~default = Option.value ~default (Yojson.Safe.Util.to_int_option (Yojson.Safe.Util.member key arguments))

let given arguments key =
  Option.to_result ~none:{ code = "missing_argument"; id = `String key; text = "Missing argument " ^ key } (text arguments key)

let flag arguments key ~set ~unset =
  match Yojson.Safe.Util.member key arguments with `Bool true | `String "true" -> set | _ -> unset

let argument arguments key = Result.map_error (fun failure -> `Tool failure) (given arguments key)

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
