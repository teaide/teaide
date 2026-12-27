(** A pull request as a person or a model names it: by its link, or by its number in the project's own repository. *)

(** A repository on a GitHub server. *)
module Repository : sig
  type t = private { host : string; owner : string; name : string }

  (** The repository a git remote's address leads to: https, ssh or [user@host:owner/name]. *)
  val of_remote : string -> t option

  (** Whether two addresses lead to one repository; a host may go by an alias of ssh's configuration. *)
  val same : t -> t -> [ `Same | `Same_by_alias | `Another ]

  (** [owner/name]. *)
  val path : t -> string

  (** [host/owner/name], as gh takes it. *)
  val full : t -> string
end

type t = Linked of { repository : Repository.t; number : int } | Numbered of int

val of_string : string -> (t, [> `Pull_link of string ]) result
