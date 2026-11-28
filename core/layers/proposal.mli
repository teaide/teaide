(** Proposed changes to a layer of the workspace program (docs/os.md §2.6), folded from the log: [layer.proposed]
    puts one in the review queue with its preview and capability diff, and only the person settles it. Accepting
    writes the layer's file, which the core then reloads; declining leaves the file as it was. Proposing a source
    that already waits for the same file adds nothing ([waiting]). *)

type pending = { proposal : Protocol.proposal_id; path : string; source : string }

type error =
  | Unknown of Protocol.proposal_id
  | Settled of Protocol.proposal_id
  | Unwritten of { path : string; report : string }

val next : Log.t -> Protocol.proposal_id

val waiting : Log.t -> path:string -> source:string -> Protocol.proposal_id option

(** Writes the proposal's program, only as an [.elm] file inside one of [within] (the layer folders); a logged
    path anywhere else (a log that came with the folder) is [Unwritten]. *)
val accept : Log.t -> session:Protocol.session_id -> within:string list -> Protocol.proposal_id -> (pending, [> `Proposal of error ]) result
val decline : Log.t -> session:Protocol.session_id -> Protocol.proposal_id -> (pending, [> `Proposal of error ]) result
