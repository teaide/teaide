(** Who runs this core in the organization: [<config>/profile.json], [{"person": "sam-okafor", "role": "Backend",
    "team": "web"}], written when the person accepts the organization's invite. The role names the role layer
    ([<config>/org/roles/<Role>.elm]) the workspace program applies. *)

type t = private { person : string; role : string; team : string }

type error =
  | No_profile  (** The file does not exist: the person has not joined an organization. *)
  | Unreadable of string
  | Incomplete of string  (** The field that is missing or not text. *)

val read : config:string -> (t, [> `Profile of error ]) result
