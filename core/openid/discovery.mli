(** An OpenID provider's discovery document, [<issuer>/.well-known/openid-configuration]: where to send a person and
    where to trade the code. *)

type t = { issuer : string; authorization : string; token : string }

val url : issuer:string -> string
val of_body : string -> t option
