(** The organization's people: [<org>/people.json], the source of truth for who may come in and with what seat and
    role, kept in the organization's workspace (git) beside its layers and policy. An entry reads
    [{"handle", "name", "email", "team", "title", "seat", "role", "layer", "github", "active"}]; a missing role is
    [member], a missing seat the cheapest that holds the role, [active: false] a person deprovisioned. Entries that do
    not read (a bad handle, an unknown role, a seat below the role, a handle twice) are left out and reported. *)

(** Where a person stands. *)
type entry = Active of Member.t | Departed of Member.t

(** An entry left out: its position in the file and why. *)
type problem = { index : int; reason : string }

type refusal = Unknown_person of Handle.t | Departed_person of Handle.t
type error = Unwritable of { path : string; report : string }
type t

val empty : t
val of_json : Yojson.Safe.t -> t
val to_json : t -> Yojson.Safe.t
val read : folder:string -> t
val write : folder:string -> t -> (unit, [> `Roster of error ]) result
val entries : t -> entry list
val problems : t -> problem list
val find : t -> Handle.t -> entry option
val by_email : t -> string -> entry option
val by_login : t -> string -> Member.t option

(** The member behind a handle, when they may come in. *)
val admit : t -> Handle.t -> (Member.t, [> `Roster of refusal ]) result

(** Adds the person, or gives a known one this seat, role and profile (and brings a departed one back). *)
val enrol : t -> Member.t -> t

val depart : t -> Handle.t -> (t, [> `Roster of refusal ]) result
