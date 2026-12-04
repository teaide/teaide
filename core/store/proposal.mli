(** An install or an update as it would be done, before the person agrees to it (docs/store.md, "Install, update,
    uninstall"): the package, what its seal comes to, where it is from, and what the person is asked. A first
    install asks for every right; an update whose rights grow asks for only the new ones; one that keeps or narrows
    them asks nothing. *)

(** What an install names: a package file, an https address, or an app in a store, [snake] or [store/snake]. *)
type target = File of string | Address of string | Listed of string

type step =
  | Fresh of string * string list  (** Every right, as the card lists it. *)
  | Grown of { from : Installed.t; grown : string * string list }
  | Narrowed of Installed.t

type t = private { package : Package.t; verdict : Verdict.t; source : string; step : step }

type error =
  | Not_listed of string
  | Up_to_date of string
  | Unfetched of string
  | Not_a_package of Package.error
  | Refused of Verdict.mismatch
  | Already of string

val target : string -> target

val install : config:string -> Catalog.t -> target -> (t, [> `Proposal of error ]) result Lwt.t

(** The update an installed app has in the store it came from, if any. *)
val update : config:string -> Catalog.t -> Installed.t -> (t, [> `Proposal of error ]) result Lwt.t

(** The consent card that asks for it; none for an update that does not grow the app's rights. *)
val card : t -> Protocol.consent_call option

(** Whether the person agreed to the card, or no one was asked (an install with [--yes], an update that grows
    nothing keeps the app's grant). *)
type answer = Agreed | Not_asked

(** Does it and gives the journal's line. *)
val carried : config:string -> t -> answer -> (Installed.t * Protocol.body, [> `Installed of Installed.error ]) result

val explained : error -> string
