(** Pull requests from GitHub in the review queue, whatever agent or person wrote them. A refresh reads the open
    pull requests of the project's repository (its github.com remote) through the [github] integration (the demo
    server or github.com, the same tools) and logs [pull.landed] for each one an agent wrote, or that asks the
    signed-in person's review, when the queue does not hold it yet or holds an older snapshot of it; drafts wait.
    It logs [pull.ended] for those merged or closed since. A ruling asks the person's consent card, writes one review to
    GitHub under the ruling person's own identity and logs [pull.ruled] with who ruled. The core also answers the [queue] integration: [pulls] lists the
    items, [refresh] reads GitHub now. [run] refreshes when GitHub is connected and then every [TEAIDE_QUEUE_EVERY]
    seconds (120 by default). *)

type t

(** Why a refresh read nothing. *)
type error =
  | No_repository  (** The project has no github.com remote. *)
  | Unreachable of { tool : string; report : string }  (** GitHub, or git for the remotes, did not answer a read. *)
  | Unparsed of { number : int; part : string; found : string }  (** A pull request whose answer is not one. *)

(** What one refresh did. *)
type refreshed = { repository : string; landed : Protocol.pull_id list; ended : Protocol.pull_id list }

val create : Log.t -> session:Protocol.session_id -> Integration.Hub.t -> t
val refresh : t -> (refreshed, [> `Pulls of error ]) result Lwt.t

(** Whose GitHub identity a ruling is written under: the owner's, through the [github] integration as configured, or
    another person's own token. *)
type identity = Owners_integration | Token of string

(** A person's ruling on the pull request's current revision, written to GitHub under [identity]; refused when the
    pull request ended or this person already approved or sent back this revision. *)
val rule :
  t -> by:Protocol.person_id -> name:string -> identity:identity -> Protocol.pull_id -> Protocol.pull_ruling -> (unit, Protocol.problem) result Lwt.t

(** Which pull requests [queue.pulls] lists: where they stand, or all. *)
type wanted = Waiting | Approved | Changes_requested | Merged | Closed | All

(** What it takes: one vendor's only, and the waiting ones unless it says. *)
type listing = { vendor : Queue.Row.vendor option; standing : wanted option }

val listing_of_json : Yojson.Basic.t -> listing
val listing_to_json : listing -> Yojson.Basic.t
val host : t -> (unit, [> `Hub of Integration.Hub.problem ]) result

val run : t -> unit Lwt.t
