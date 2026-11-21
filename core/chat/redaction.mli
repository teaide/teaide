(** What stands between a conversation and git: secret values the core knows are replaced wherever they occur in an
    event's text, also split across lines or written JSON-escaped, and an event that still holds anything shaped
    like a token is refused. *)

(** A secret value the core knows: an integration token from the Keychain or a token from the environment. *)
type secret

(** Why an event cannot be published. *)
type refusal =
  | Token_shaped of string  (** Something that looks like a token of this kind remains, such as [github_token]. *)
  | Secret_remains  (** A known secret still occurs after redaction, rebuilt around the marker. *)

val secret : string -> secret option
val scrub : secret list -> string -> string
val shapes : string -> string list
val published : secret list -> Event.t -> (Event.t, [> `Redaction of refusal ]) result
