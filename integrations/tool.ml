open Jsonkit.Primitives

(** Whether a call only reads, or changes something outside; MCP's [readOnlyHint]. *)
type access = Reads | Changes

(** Why a call failed: a stable code, the id it concerns, and a short English text. *)
type failure = { code : string; id : Yojson.Basic.t; text : string }

(** A failure as a client reads it: its text goes beside it. *)
type coded = { code : string; id : Derived.Foreign.t } [@@deriving to_json]

(** One tool a server offers: the schemas of what it takes and answers, and what it does. *)
type t = {
  name : string;
  about : string;
  access : access;
  schema : Yojson.Basic.t;
  answer : Yojson.Basic.t option;
  run : Yojson.Safe.t -> (Yojson.Basic.t, failure) result;
}

let typed ?answer ~name ~about access (arguments : _ Derived.arguments) to_json run =
  let refused given (`Arguments why) =
    Option.fold
      ~none:{ code = "malformed_arguments"; id = `String name; text = name ^ ": " ^ why }
      ~some:(fun key -> { code = "missing_argument"; id = `String key; text = "Missing argument " ^ key })
      (Derived.missing arguments given)
  in
  {
    name;
    about;
    access;
    schema = arguments.schema;
    answer;
    run = (fun given -> Result.map to_json (Result.bind (Result.map_error (refused given) (Derived.given arguments given)) run));
  }

let coded ({ code; id; _ } : failure) = coded_to_json { code; id = Derived.Foreign.of_json id }

let unknown thing (id : [ `String of string | `Int of int ]) =
  {
    code = "unknown_" ^ thing;
    id = (id :> Yojson.Basic.t);
    text = Printf.sprintf "No %s %s" thing (match id with `String name -> name | `Int number -> string_of_int number);
  }
