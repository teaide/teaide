(** The project's append-only event log; [seq] is the 1-based position. *)

type t

(** Why a complete line of the log does not load. *)
type damage =
  | Not_json of string  (** The JSON parser's report. *)
  | Not_event of Protocol.fault  (** JSON, but not an event. *)
  | Out_of_order of int  (** An event whose [seq] does not follow the line before; that [seq]. *)

type error =
  | Unreadable of string  (** The log file could not be opened or read; the system's report. *)
  | Corrupt of { line : int; damage : damage }  (** A complete line that does not decode. *)

(** What opening the log mended: the copy of the file kept before, and the lines dropped from it, each a stray whose
    [seq] an earlier line already holds (a second core appending alongside). *)
type mend = { backup : string; lines : int list }

val open_ : dir:string -> (t, [> `Log of error ]) result
val mended : t -> mend option

val append : t -> session:Protocol.session_id -> Protocol.body -> Protocol.event
val last : t -> int
val since : t -> int -> Protocol.event list
val after : t -> int -> Protocol.event list Lwt.t
val awaited : t -> from:int -> (Protocol.body -> 'a option) -> 'a Lwt.t
