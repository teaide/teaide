(** Access requests in the organization's workspace: one sheet per request, [<org>/access/<id>.jsonl], so the
    requester's core and every approver's core read the same requests whatever order the lines arrive in. A request
    is settled by its earliest answer; answers after it change nothing. *)

type change =
  | Requested of { person : string; capability : string; reason : string }
  | Allowed of { by : string }
  | Denied of { by : string; note : string }

type event = { id : Chat.Ulid.t; request : Chat.Ulid.t; stamp : Chat.Stamp.t; change : change }

(** Where a request stands. *)
type state = Waiting | Granted of { by : string } | Refused of { by : string; note : string }

type request = { id : Chat.Ulid.t; person : string; capability : string; reason : string; asked : Chat.Stamp.t; state : state }

(** Why a line is not an access event. *)
type refusal = Not_object | Missing of string | Bad_id of string | Unknown_change of string

type error = Unreadable of refusal | Unwritable of { path : string; report : string }

val requests : event list -> request list
val compare : event -> event -> int
val to_json : event -> Yojson.Safe.t
val of_json : Yojson.Safe.t -> (event, [> `Access of error ]) result
val read : folder:string -> request list
val append : folder:string -> event -> (unit, [> `Access of error ]) result
