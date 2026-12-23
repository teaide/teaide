(** The daemon's protocol: a JSON request and a JSON answer per line, same id; [host] sends a request on to that host's daemon. *)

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
  | Files of { folder : string; asked : Scheme.request }  (** A request of the scheme protocol, answered from a folder of the machine. *)
  | Surroundings of { under : string }  (** The folders inside one of the machine's, and whose Claude Code it holds. *)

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
