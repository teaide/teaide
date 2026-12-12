(** [teaide cloud connect]: a loopback port here that carries each connection to another core of the account, direct
    when one of its candidates answers, else through the relay. That core still asks for its token or device cookie. *)

type t = { port : int; peer : Cloud_wire.Peer.t }

type error = Unseen of Cloud_wire.Name.t  (** No core of the account by that name came online in time. *)

val start : Credentials.t -> peer:Cloud_wire.Name.t -> route:Node.Cli.route -> say:(string -> unit) -> (t, [> `Forward of error ]) result Lwt.t
