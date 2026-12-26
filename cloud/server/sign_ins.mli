(** The sign-ins under way on this server, in memory and never more than [most] alive at once: started, shown, sent to a provider, settled, collected once. *)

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

type pending = {
  page : Page.t;
  code : Cloud_wire.User_code.t;
  way : Cloud_wire.Pending.way;
  hint : Cloud_wire.Email.t option;  (** The work address typed for a company whose people sign in with [way]. *)
  back : Cloud_wire.Pending.back;
  step : step;
  until : float;
}

type t

val empty : most:int -> t

val start :
  t -> now:float -> random:(int -> string) -> ?back:Cloud_wire.Pending.back -> ?hint:Cloud_wire.Email.t -> Cloud_wire.Pending.way -> (t * pending * Cloud_wire.Pending.Poll.t, [> `Problem of Cloud_wire.Problem.t ]) result

val held : t -> pending list

val shown : t -> now:float -> Page.t -> (pending, [> `Problem of Cloud_wire.Problem.t ]) result

val send : t -> now:float -> random:(int -> string) -> Page.t -> (t * pending * sent, [> `Problem of Cloud_wire.Problem.t ]) result

val returned : t -> now:float -> state:string -> (t * pending * sent, [> `Problem of Cloud_wire.Problem.t ]) result

val settle : t -> Page.t -> step -> t

val poll : t -> now:float -> Cloud_wire.Pending.Poll.t -> t * (Cloud_wire.Pending.polled, [> `Problem of Cloud_wire.Problem.t ]) result

val cancel : t -> Cloud_wire.Pending.Poll.t -> t
