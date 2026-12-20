(** A sign-in that finishes in the browser: how it starts, how its core polls, and what the server offers. *)

(** The secret a core asks after its sign-in with, sent only in a request's body. *)
module Poll : sig
  type t

  val fresh : (int -> string) -> t
  val secret : t -> string
  val to_string : t -> string
  val of_string : string -> t option
end

(** How the person asked to sign in. *)
type way = With of Provider.t | At_work of Email.t

(** Where the browser goes once a sign-in is done: the page that says to return to TeaIDE, or the phone app. *)
type back = Core | App

(** What the server answers a start. *)
type started = { code : User_code.t; page : string; poll : Poll.t; left : int  (** Seconds until it expires. *) }

(** What asking after a sign-in finds. *)
type polled = Waiting | Signed of Sign_in.answer

(** Whether a server offers its companies' sign-in by work email. *)
type at_work = Sso_offered | No_sso

(** Whether a server takes the local sign-in by name. *)
type local = Local_offered | No_local

(** The ways a server offers, as [GET /sign-in/providers] says. *)
type offer = { providers : Provider.t list; at_work : at_work; local : local }

val lifetime : float
val way_to_json : way -> Yojson.Safe.t
val way_of_json : Yojson.Safe.t -> (way, [> `Cloud_wire of Decode.error ]) result

(** A start's body: the way, and where the browser goes after; [back] is [core] when absent. *)
val started_way_of_json : Yojson.Safe.t -> (way * back, [> `Cloud_wire of Decode.error ]) result
val started_way_to_json : way * back -> Yojson.Safe.t
val started_to_json : started -> Yojson.Safe.t
val started_of_json : Yojson.Safe.t -> (started, [> `Cloud_wire of Decode.error ]) result
val poll_to_json : Poll.t -> Yojson.Safe.t
val poll_of_json : Yojson.Safe.t -> (Poll.t, [> `Cloud_wire of Decode.error ]) result
val polled_to_json : polled -> Yojson.Safe.t
val polled_of_json : Yojson.Safe.t -> (polled, [> `Cloud_wire of Decode.error ]) result
val offer_to_json : offer -> Yojson.Safe.t
val offer_of_json : Yojson.Safe.t -> (offer, [> `Cloud_wire of Decode.error ]) result
