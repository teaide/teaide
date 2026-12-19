open Jsonkit.Primitives

(** Whether a call only reads, or changes something outside; MCP's [readOnlyHint]. *)
type access = Reads | Changes

(** What a failure concerns, as a client reads its [id]. *)
type subject =
  | Nothing  (** Nothing in particular: [null]. *)
  | Named of string  (** A thing by its name. *)
  | Numbered of int  (** A thing by its number. *)
  | Described of Yojson.Basic.t  (** A value of its own type, as that type's derived codec writes it. *)

(** Why a call failed: a stable code, what it concerns, and a short English text. *)
type failure = { code : string; id : subject; text : string }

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
      ~none:{ code = "malformed_arguments"; id = Named name; text = name ^ ": " ^ why }
      ~some:(fun key -> { code = "missing_argument"; id = Named key; text = "Missing argument " ^ key })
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

let coded ({ code; id; _ } : failure) =
  let id = match id with Nothing -> unit_to_json () | Named name -> string_to_json name | Numbered number -> int_to_json number | Described json -> json in
  coded_to_json { code; id = Derived.Foreign.of_json id }

let unknown thing id =
  let id, said = match id with `Named name -> (Named name, name) | `Numbered number -> (Numbered number, string_of_int number) in
  { code = "unknown_" ^ thing; id; text = Printf.sprintf "No %s %s" thing said }
