(** Sending a person to their provider, and reading who came back. *)

(** Whom a way of signing in goes to. *)
type target = Provider of Config.provider | Company of Config.company

(** Who came back from a provider, and the address they came with. *)
type identified = { identity : Cloud_wire.Identity.t; name : Cloud_wire.Name.t; mail : Mail.t option }

val target : Config.t -> Cloud_wire.Pending.way -> (target, [> `Problem of Cloud_wire.Problem.t ]) result

(** The page the browser goes to; [hint] is the address the person typed, so the provider starts from it. *)
val authorize : Config.t -> hint:Cloud_wire.Email.t option -> Cloud_wire.Pending.way -> target -> Sign_ins.sent -> (string, string) result Lwt.t

val identify :
  Config.t ->
  Cloud_wire.Pending.way ->
  target ->
  Sign_ins.sent ->
  code:string ->
  apple_user:string option ->
  now:float ->
  (identified, string) result Lwt.t
