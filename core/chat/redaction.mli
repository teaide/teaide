(** What stands between a conversation and git, or a guest: secret values the core knows are replaced wherever they
    occur in an event's text, also split across lines or written JSON-escaped, and an event that still holds anything
    shaped like a token is refused. For a guest every token shape is replaced as well ([hidden]). *)

(** A secret value the core knows: an integration token from the Keychain or a token from the environment. *)
type secret

(** Why an event cannot be published. *)
type refusal =
  | Token_shaped of string  (** Something that looks like a token of this kind remains, such as [github_token]. *)
  | Secret_remains  (** A known secret still occurs after redaction, rebuilt around the marker. *)

(** A kind of secret told by its shape alone. *)
type shape =
  | Github_token
  | Gitlab_token
  | Slack_token
  | Anthropic_key
  | Openai_key  (** [sk-…], OpenAI's and any OpenAI-style key. *)
  | Stripe_key
  | Aws_key
  | Google_key
  | Npm_token
  | Bearer_token  (** The token after [Bearer ]. *)
  | Jwt
  | Private_key  (** A PEM private key block, to its end line or the end of the text. *)
  | Named_secret  (** The value given to a name like a secret's ([API_KEY=…], ["client_secret": "…"]). *)

(** Where a secret stands in a text: its first and last byte. *)
type span = { first : int; last : int; shape : shape }

val secret : string -> secret option
val scrub : secret list -> string -> string
val spans : string -> span list
val shapes : string -> string list

val hidden : secret list -> string -> string
(** The text with every known secret and every span replaced by [[redacted]], until nothing more is found. *)

val published : secret list -> Event.t -> (Event.t, [> `Redaction of refusal ]) result
