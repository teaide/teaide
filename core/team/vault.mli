(** Where the team's secrets live: the macOS Keychain (service [TeaIDE]), or with [TEAIDE_TEAM_STORE=file] files of
    mode 0600 under [.teaide/team/secrets/] (tests, and machines without a Keychain). Never in the repository or the log.
    Accounts: [sso-client] (the OIDC client secret), [scim] (the bearer token the identity provider deprovisions with),
    [github:<handle>] (a person's GitHub token). *)

type t
type error = Unavailable of string

val of_env : project:string -> t
val find : t -> string -> (string option, [> `Vault of error ]) result Lwt.t
val store : t -> string -> string -> (unit, [> `Vault of error ]) result Lwt.t
