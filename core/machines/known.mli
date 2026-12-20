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
(** The places as a model is told them: each alias to connect by and where it was found, never the host or jump it
    reaches; a name only [known_hosts] holds is left out, as [~/.ssh] is the person's own (docs/decisions.md, "Home reads
    that ask"). *)
val said : t list -> Yojson.Basic.t

(** A place as anything a model reads is told it: its alias, and where it was found. *)
type said = private { alias : string; from : source list }

(** The places a model may be told of, as {!said} answers them. *)
val told : t list -> said list
