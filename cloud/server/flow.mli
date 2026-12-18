(** Sending a person to the provider they picked, and reading who came back: GitHub's OAuth web flow, OpenID Connect
    for Google, Microsoft and a company's issuer, and Sign in with Apple. Every request goes to the provider over
    HTTPS from this server; tokens never reach the browser or the core. *)

(** Whom a way of signing in goes to. *)
type target = Provider of Config.provider | Company of Config.company

val target : Config.t -> Cloud_wire.Pending.way -> (target, [> `Problem of Cloud_wire.Problem.t ]) result

val authorize : Config.t -> Cloud_wire.Pending.way -> target -> Sign_ins.sent -> (string, string) result Lwt.t

val identify :
  Config.t ->
  Cloud_wire.Pending.way ->
  target ->
  Sign_ins.sent ->
  code:string ->
  apple_user:string option ->
  now:float ->
  (Cloud_wire.Identity.t * Cloud_wire.Name.t, string) result Lwt.t
