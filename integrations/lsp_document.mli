(** A document as a language server holds it, and what a new text for it means. *)

(** Where a text sent to the server comes from. *)
type revision =
  | Stamped of int  (** An editor's buffer, stamped when that state of the buffer was made. *)
  | Unstamped  (** The file on disk, or a caller that keeps no order. *)
  | Reviewing  (** A change under review: its text answers this call, and whoever held the document still holds it. *)

(** Who wrote the text the server holds. *)
type holder =
  | Disk  (** The file on disk or an unordered caller; any text replaces it. *)
  | Editor of int  (** An editor's buffer at this stamp; only a newer stamp replaces it. *)

(** The version last sent, its text, and who wrote it. *)
type t = private { version : int; text : Lsp_text.t; holder : holder }

(** What a new text for a document asks to tell the server. *)
type step =
  | Kept of t  (** Nothing: the server holds this text already, or a newer one an editor wrote. *)
  | Opened of t  (** [textDocument/didOpen] with this document. *)
  | Changed of { before : Lsp_text.t; after : t }  (** [textDocument/didChange] from [before] to [after]. *)

(** What an editor letting go of a document asks to tell the server. *)
type release =
  | Closed  (** [textDocument/didClose]: an editor wrote the text, at this stamp or before. *)
  | Untouched  (** Nothing: no document, the disk's text, or a newer editor's. *)

val step : t option -> revision -> string -> step
val held : step -> t
val release : t option -> int -> release
