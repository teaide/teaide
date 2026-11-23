(** A person of the organization: who they are, and the seat and role that say what they may do. The seat always
    holds the role. *)

(** Who they are, apart from their rights. *)
type profile = {
  handle : Handle.t;
  name : string;
  email : string;
  team : string;
  title : string;
  layer : string option;  (** The role layer of the workspace program they get ([<org>/roles/<Layer>.elm]). *)
  github : string option;  (** Their GitHub login, which CODEOWNERS and pull requests name. *)
}

type t = private { profile : profile; seat : Seat.t; role : Role.t }
type error = Seat_too_low of { seat : Seat.t; role : Role.t }

val make : profile -> seat:Seat.t -> role:Role.t -> (t, [> `Member of error ]) result

(** The same person in the cheapest seat that holds the role. *)
val seated : profile -> Role.t -> t

(** The names CODEOWNERS may use for them: [@handle], [@login], their email, and [@<org>/<team>] for any org. *)
val owns_as : t -> string -> bool
