(** What a machine offers a person who has just connected to it: the folders inside one of its folders, and the Claude
    Code its chats would use. *)

(** The Claude Code on this machine's PATH, and whose sign-in it holds. *)
type claude =
  | Signed_in of { account : string option }
  | Signed_out
  | Not_installed
  | Unsure  (** It did not say in time, or not in words this version reads. *)

type kind = Repository | Plain
type folder = { name : string; path : string; kind : kind }
type t = { path : string; folders : folder list; claude : claude }
type error = Unreadable of string

(** [~] and a relative path start at the home folder. *)
val read : under:string -> (t, [> `Surroundings of error ]) result Lwt.t

val claude_of_status : string -> claude
val to_json : t -> Yojson.Basic.t
