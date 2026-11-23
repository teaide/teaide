(** The pull requests in the review queue, folded from the log. One item per pull request, whatever order
    refreshes saw it in: the newest snapshot wins (by its update time, then its revision, then the whole snapshot),
    rulings accumulate, and an ended pull request stays ended. [merge] is a join: idempotent, commutative and
    associative, so refreshes that race or repeat land on the same queue. [items] lists them by pull request id;
    [news] answers the snapshot when landing it changes the queue (a pull request it does not hold, or a newer
    snapshot of one that has not ended); [row] is an item as widgets and the [queue] integration read it. *)

(** The person's ruling on one revision, as GitHub took it. *)
type ruled = { revision : string; ruling : Protocol.pull_ruling; by : Protocol.person_id; name : string; review : string }

(** Where an item stands. *)
type standing =
  | Waiting  (** No ruling on its current revision. *)
  | Ruled of ruled  (** Approved or sent back on its current revision; a comment leaves it waiting. *)
  | Ended of Protocol.pull_ending

type item = { snapshot : Protocol.pull_snapshot; rulings : ruled list; ending : Protocol.pull_ending option }

type t

val empty : t
val add : Protocol.pull_snapshot -> t -> t
val rule : Protocol.pull_id -> ruled -> t -> t
val end_ : Protocol.pull_id -> Protocol.pull_ending -> t -> t
val merge : t -> t -> t
val of_events : Protocol.event list -> t

val items : t -> item list

val find : t -> Protocol.pull_id -> item option
val standing : item -> standing

val news : t -> Protocol.pull_snapshot -> Protocol.pull_snapshot option

val row : item -> Yojson.Safe.t
