(** The daemon's protocol: one JSON request per line and one answer per line with the same id, over the daemon's Unix
    socket and over the ssh channel between two daemons. A request with [host] goes on to that host's daemon. *)

type request =
  | Status
  | Projects
  | Open of { folder : string }
  | Close of { project : string }  (** A project id or folder. *)
  | Call of { project : string; integration : string; tool : string; arguments : Yojson.Safe.t }
  | Command of { project : string; command : Yojson.Safe.t }  (** A protocol command, such as [consent.answer]. *)
  | Hosts
  | Connect of Cli.remote
  | Disconnect of { host : string }
  | Stop of Cli.cores

type envelope = { id : string; host : string option; request : request }

(** An answer: the result, or an error as [{"code": …, …}]. *)
type answer = { answered : string; outcome : (Yojson.Safe.t, Yojson.Safe.t) result }

type error = Malformed of string

(** The version of this protocol; two daemons that differ in it do not talk. *)
val version : int

val envelope_to_json : envelope -> Yojson.Safe.t
val envelope_of_json : Yojson.Safe.t -> (envelope, [> `Control of error ]) result
val answer_to_json : answer -> Yojson.Safe.t
val answer_of_json : Yojson.Safe.t -> (answer, [> `Control of error ]) result
val failure : string -> (string * Yojson.Safe.t) list -> Yojson.Safe.t
val code : Yojson.Safe.t -> string
