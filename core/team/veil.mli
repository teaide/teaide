(** What never reaches anyone but the owner (board L, "Invite, secrets check"). The core looks through the project
    for secrets: files of secrets by their names ([.env] and its kin, private keys, credentials), and token shapes and
    values named like secrets in every file. Before an invite link exists, the inviter is told what of it the invite
    would expose ([check]). A guest then never gets a secret: [drawn] is the one function every message bound for a
    guest goes through (their page, their agent and a brought agent's MCP answers), and a file of secrets never opens
    for them ([opens], [command]). *)

(** Who a message is for: the owner sees everything, anyone else gets it drawn. *)
type reader = Owner | Guest

(** A file of secrets, by its name alone: [.env*], a private key ([*.pem], [*.key], [id_rsa]…), a credentials file. *)
module Hidden : sig
  type t

  val of_path : string -> t option
  val path : t -> string
end

type t

val create : folder:string -> t
(** Looks through the folder once. *)

val own : t -> string list -> unit
(** The secrets the core holds itself, such as integrations' tokens: never shown to a guest either. *)

val check : t -> Protocol.event list -> Invite.Scope.t -> Protocol.secret_found list
(** What an invite with this scope would let its guest reach, as the log shows the chat or the project; the folder is
    looked through again when the last look is over 30 seconds old. *)

val warmed : t -> Protocol.event list -> unit Lwt.t
(** Looks through the folder again when the last look is over 30 seconds old, then works out, a few events at a time
    and yielding between them, what each event would let out, so a check after it looks only at events that came since. *)

val drawn : t -> reader -> Yojson.Safe.t -> Yojson.Safe.t
(** The message as the reader gets it: for a guest, every known secret and everything shaped like one, in every
    string, reads [[redacted]]. *)

val opens : t -> reader -> string -> (string, Protocol.problem) result
(** The path, when the reader may open that file: never a file of secrets or one a secret was found in, for a guest. *)

val command : reader -> Protocol.command -> (Protocol.command, Protocol.problem) result
(** The command, unless it would open a file of secrets for a guest. *)
