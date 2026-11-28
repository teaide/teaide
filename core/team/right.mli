(** A right the kernel checks on a command. Each right has a least role that holds it, so a higher role holds every
    right of a lower one. *)

type t =
  | View  (** Read the session: the queue, files, widgets, threads; arrange one's own screen. *)
  | Comment  (** Comment on code, widgets and the canvas. *)
  | Ask  (** Ask the mentor and follow up in Ask threads. *)
  | Start_goal  (** Start goals, make widgets and save files through the queue. *)
  | Steer  (** Answer an agent's question, stop goals and agents, call tools, resolve merges, open terminals and watch this machine's integrations ([node], [terminal]). *)
  | Rule  (** Accept or ask for changes: diffs, layer proposals, access requests, pull requests. *)
  | Answer_consent  (** Allow or deny a consent card. *)
  | Invite  (** Mint and revoke invite links. *)

val all : t list
val to_string : t -> string
val least : t -> Role.t

val held : Role.t -> t list

val needed : Protocol.command -> t
