(** The organization's workspace checkout ([<config>/org/]) as onboarding reads it: its members ([people.json]), and
    in its policy ([policy.json], beside the settings locks the workspace program reads) the capabilities a member
    asks access to, who approves each and how a grant turns it on, and the grants made so far. *)

type member = { handle : string; name : string; email : string; team : string; title : string }

(** How a granted integration runs for the person: on its made-up demo data, or live. *)
type side = Demo | Live

type capability = { capability : string; title : string; approvers : string list; side : side }
type grant = { person : string; capability : string; by : string; access : string }

type t = private { folder : string; members : member list; capabilities : capability list; grants : grant list }

(** Evidence that a member approves a capability. *)
type approver

type error = Unwritable of { path : string; report : string }

val read : folder:string -> t
val member : t -> string -> member option
val name : t -> string -> string
val capability : t -> string -> capability option
val approver : t -> person:string -> capability:string -> approver option
val approving : approver -> string
val granted : t -> person:string -> capability:string -> grant option
val grant : t -> approver -> person:string -> access:string -> (t, [> `Org of error ]) result
