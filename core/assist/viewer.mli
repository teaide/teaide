(** What one viewer of the shell chose, folded from [viewer.set]: which kinds of notice reach them, whether the
    command line asks or starts goals, and how far they read the notices. *)

type t = private { mode : Protocol.command_mode; muted : Protocol.notice_kind list; seen : int }

val fold : viewer:string -> Protocol.event list -> t
val wanted : t -> Protocol.notice_kind -> Protocol.notify
val unread : t -> Notice.t list -> Notice.t list
val to_json : t -> Yojson.Basic.t
