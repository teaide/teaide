(** The organization's review policy: the ["review"] list of [<org>/policy.json]. With none, every item needs one
    approval.

    {v
    "review": [
      {"approvals": 1},
      {"owned_by": "@dream/web", "approvals": 2},
      {"independent": true}
    ]
    v} *)

type rule =
  | Approvals of int  (** Every item needs this many approvals. *)
  | Owned of { owner : string; approvals : int }
      (** An item touching a path CODEOWNERS gives to [owner] needs this many approvals, one of them by [owner]. *)
  | Independent  (** Whoever asked for the work (an agent's goal, a person's diff or pull request) does not count as its approver. *)

type t = private rule list
type error = Unreadable of string

val default : t
val make : rule list -> t
val of_json : Yojson.Safe.t -> (t, [> `Policy of error ]) result
val read : folder:string -> (t, [> `Policy of error ]) result

(** What is known about an item: the paths it touches and who asked for it. *)
type facts = { paths : string list; asker : Handle.t option }

(** What an item needs: how many approvals, the owners who must be among the approvers, and who does not count. *)
type need = private { approvals : int; owners : string list; excluded : Handle.t option }

val need : t -> owners_of:(string -> string list) -> facts -> need

type standing =
  | Approved of Handle.t list
  | Changes_asked of Handle.t list
  | Waiting of { have : Handle.t list; need : int; owners : string list  (** Owners none of the approvers stands for yet. *) }

val stand : need -> stands_for:(Handle.t -> string list -> string list) -> Review.ruling list -> standing
val to_protocol : standing -> Protocol.review_standing
