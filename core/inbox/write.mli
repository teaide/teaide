(** What a ruling writes to GitHub: one [pull_request_review_write] review on the revision the person read.
    Accept approves, Ask for changes requests changes with the note, a note alone comments. The mapping is
    one-to-one: [ruling] reads the ruling back from a write, and [of_arguments] the write from its arguments. *)

(** The review's verdict, as GitHub names it. *)
type event = Approve | Request_changes | Comment

type t = private { owner : string; repo : string; number : int; commit : string; event : event; body : string }

type error = Misshaped of string  (** The arguments as JSON. *)

val tool : string
val of_ruling : Protocol.pull_snapshot -> Protocol.pull_ruling -> t
val ruling : t -> Protocol.pull_ruling
val arguments : t -> Yojson.Safe.t
val of_arguments : Yojson.Safe.t -> (t, [> `Write of error ]) result
