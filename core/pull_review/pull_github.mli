(** GitHub through the person's own [gh], with their sign-in; TeaIDE never sees a token. *)

type error =
  | Not_installed
  | Refused of string  (** What gh or GitHub said. *)

(** A pull request as GitHub tells it now, before git has brought it here. *)
type told = { title : string; author : string; base : string; head : string; base_commit : string; url : string; checks : Protocol.pull_checks }

val told : Pull_link.Repository.t -> int -> (told, [> `Github of error ]) result Lwt.t

(** Posts it as one review; the answer is its page. *)
val sent : Pull_review.Outgoing.t -> (string, [> `Github of error ]) result Lwt.t

(** What {!sent} posts. *)
val posted : Pull_review.Outgoing.t -> Yojson.Basic.t

(** Out of the states of GitHub's checks. *)
val checks : string list -> Protocol.pull_checks

val explained : error -> string
