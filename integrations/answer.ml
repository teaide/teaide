(** The shape of what a tool answers, sent to MCP clients as the tool's [outputSchema] (JSON Schema). *)
type t =
  | Text
  | Whole
  | Fraction
  | Truth
  | Choice of string list  (** One of these strings. *)
  | Many of t
  | Fields of field list
  | Maybe of t  (** The value or [null]. *)
  | Any  (** Any JSON. *)

(** A member of an object, and whether every answer has it. *)
and field = { key : string; need : [ `Required | `Optional ]; shape : t }

let required key shape = { key; need = `Required; shape }
let optional key shape = { key; need = `Optional; shape }

let rec json = function
  | Text -> `Assoc [ ("type", `String "string") ]
  | Whole -> `Assoc [ ("type", `String "integer") ]
  | Fraction -> `Assoc [ ("type", `String "number") ]
  | Truth -> `Assoc [ ("type", `String "boolean") ]
  | Choice names -> `Assoc [ ("type", `String "string"); ("enum", `List (List.map (fun name -> `String name) names)) ]
  | Many shape -> `Assoc [ ("type", `String "array"); ("items", json shape) ]
  | Fields fields ->
      `Assoc
        [
          ("type", `String "object");
          ("properties", `Assoc (List.map (fun field -> (field.key, json field.shape)) fields));
          ("required", `List (List.filter_map (fun field -> if field.need = `Required then Some (`String field.key) else None) fields));
        ]
  | Maybe shape -> `Assoc [ ("anyOf", `List [ json shape; `Assoc [ ("type", `String "null") ] ]) ]
  | Any -> `Assoc []
