(** The places the person's own ssh knows, proposed when words name no machine (docs/collaboration.md, "Machines"):
    machines connected before, from the journal; [Host] aliases of [~/.ssh/config] with what they reach and jump
    through; plain names of [~/.ssh/known_hosts]; the project's git remotes over ssh, but for GitHub, GitLab and
    Bitbucket, which run no TeaIDE. Each is an alias and host names only: never a user, a key, a path or any other line
    of those files. *)

(** Where a place was found. *)
type source = Connected_before | Ssh_config | Known_hosts | Git_remote

(** One place: what to connect to, the host it reaches when that differs, the host it jumps through, and where it was found. *)
type t = private { alias : string; host : string option; jump : string option; sources : source list }

val gathered : home:string -> project:string -> connected:(string * string) list -> t list
val label : t -> string
val to_json : t -> Yojson.Basic.t
