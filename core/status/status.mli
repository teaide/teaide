(** An HTTP status, read once where a response comes in, and the status line a server of ours writes. *)

(** A status TeaIDE acts on or answers with, by its number and its reason phrase. *)
type named =
  | Switching_protocols
  | Success
  | Created
  | Accepted
  | No_content
  | Partial_content
  | Found
  | Not_modified
  | Bad_request
  | Unauthorized
  | Forbidden
  | Not_found
  | Method_not_allowed
  | Gone
  | Misdirected
  | Too_many_requests
  | Internal_error
  | Bad_gateway
  | Unavailable

(** What a status says, by its hundred. *)
type kind = Informational | Successful | Redirection | Client_error | Server_error | Nonstandard

type t = private
  | Named of named
  | Unnamed of int  (** A status of no name here, such as 418, or 0 from a peer that sent none. *)

val of_code : int -> t
val of_named : named -> t
val of_line : string -> t option
val code : t -> int
val kind : t -> kind
val line : named -> string
