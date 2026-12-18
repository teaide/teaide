(** The sign-ins under way on this server, in memory (a restart forgets them; the core starts again). Each starts at a
    core, is shown on its page, is sent to a provider, comes back verified or not, and is collected by the core with
    its poll secret: once, within 15 minutes of its start. A value; every step returns the next one. *)

(** The page's own secret, in its URL: [in_] and 32 hex digits. *)
module Page : Cloud_wire.Ident.S

(** What the provider must send back: the OAuth state, the OpenID nonce and the PKCE verifier. *)
type sent = { state : string; nonce : string; pkce : Openid.Pkce.t }

(** Where a sign-in stands. *)
type step =
  | Shown  (** Started; its page has not sent the person on yet. *)
  | Sent of sent
  | Signed of Cloud_wire.Sign_in.answer  (** Verified; waits for its core. *)
  | Failed of string

type pending = { page : Page.t; code : Cloud_wire.User_code.t; way : Cloud_wire.Pending.way; step : step; until : float }

type t

val empty : t

val start : t -> now:float -> random:(int -> string) -> Cloud_wire.Pending.way -> t * pending * Cloud_wire.Pending.Poll.t

val shown : t -> now:float -> Page.t -> (pending, [> `Problem of Cloud_wire.Problem.t ]) result

val send : t -> now:float -> random:(int -> string) -> Page.t -> (t * pending * sent, [> `Problem of Cloud_wire.Problem.t ]) result

val returned : t -> now:float -> state:string -> (t * pending * sent, [> `Problem of Cloud_wire.Problem.t ]) result

val settle : t -> Page.t -> step -> t

val poll : t -> now:float -> Cloud_wire.Pending.Poll.t -> t * (Cloud_wire.Pending.polled, [> `Problem of Cloud_wire.Problem.t ]) result

val cancel : t -> Cloud_wire.Pending.Poll.t -> t
