(** A runtime's stdio as JSON lines: a process TeaIDE started, or a tape that plays one back. When [TEAIDE_WIRE_RECORD]
    names a folder, every process's lines, both ways, are also written into a tape there. *)

type t

(** A line of a tape: one TeaIDE sends (the fields it must carry), or one the runtime sends. *)
type line = To of Derived.Foreign.t | From of Derived.Foreign.t

(** A runtime started as [program] with [args], in [cwd], with [environment] when given (else the core's). *)
val spawned : ?cwd:string -> ?environment:string array -> name:string -> string -> string list -> t

(** A tape played back: each line TeaIDE sends must carry every field of the next [To] line (JSON-RPC ids are mapped),
    and then the [From] lines up to the next [To] come back. A line that does not fit fails the send. *)
val taped : line list -> t

(** A tape as a file writes it: one JSON object per line, [{"to": …}] or [{"from": …}]; other lines are notes. *)
val tape_of_file : string -> line list

(** The process's id; none for a tape. *)
val pid : t -> int option

val send : t -> Yojson.Basic.t -> unit Lwt.t

(** The runtime's next line; [None] once it closed. *)
val receive : t -> Derived.Foreign.t option Lwt.t

(** How the process ended and what it last said, asked after [receive] gave [None]; one that lingers is terminated. *)
val ended : t -> Problem.ended Lwt.t

(** Closes stdin, ends the process and waits for it. *)
val close : t -> unit Lwt.t

(** Ends every runtime started here, whatever it does now; for when TeaIDE itself ends. *)
val end_all : unit -> unit Lwt.t

(** Every line sent so far to a tape, oldest first; what goes to a process is not kept. *)
val sent : t -> Yojson.Basic.t list
