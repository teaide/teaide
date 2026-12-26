(** A company of the cloud (docs/cloud.md, "Companies"): whoever signs in with a work account at its proven domain is in
    it, and what colleagues share is for them alone unless they choose otherwise. *)

module Id : Ident.S

(** Whom colleagues may share with. *)
type rule =
  | Unless_chosen  (** A new link is for the company; a colleague may open it to anyone. *)
  | Only_company  (** No link opens outside the company. *)

type t = { id : Id.t; name : Name.t; domain : Domain.t; since : float; rule : rule }

(** An admin: someone signed in, or an address that becomes one when its person signs in. *)
type admin = You of Name.t | Person of Name.t | Awaited of Email.t

(** What a person of the company sees of running it. *)
type seat = Admin of admin list | Colleague

(** What the last look for the domain's record found. *)
type looked = Not_yet | Missing

(** How an account stands with companies. *)
type standing =
  | Outside
  | Proving of { name : Name.t; email : Email.t; record : string  (** The TXT record the domain must hold. *); looked : looked }
  | Inside of { company : t; seat : seat }

(** What sets a company up. *)
type founding = { name : Name.t; email : Email.t }

val rule_to_string : rule -> string
val rule_of_string : string -> rule option

val standing_to_json : standing -> Yojson.Safe.t
val standing_of_json : Yojson.Safe.t -> (standing, [> `Cloud_wire of Decode.error ]) result
val founding_to_json : founding -> Yojson.Safe.t
val founding_of_json : Yojson.Safe.t -> (founding, [> `Cloud_wire of Decode.error ]) result
val rule_to_json : rule -> Yojson.Safe.t
val rule_of_json : Yojson.Safe.t -> (rule, [> `Cloud_wire of Decode.error ]) result
val admin_to_json : Email.t -> Yojson.Safe.t
val admin_of_json : Yojson.Safe.t -> (Email.t, [> `Cloud_wire of Decode.error ]) result
