(** The files a person attaches to a chat message: kept with the chat's data, in [.teaide/chat/attachments] of the
    project's main checkout (out of git, never among the person's files), each named by the digest of its bytes. *)

(** What a kept file is, by its media type. *)
type kind =
  | Image
  | Text
  | Pin  (** A pin on the shared browser's page, as JSON. *)
  | Item  (** Something waiting for the person, from an integration they connected, as JSON. *)
  | Sound
  | Document

val item_media : string

type error =
  | Unsupported of string  (** A media type TeaIDE does not keep. *)
  | Undecodable  (** The data is not base64. *)
  | Empty
  | Too_large of int  (** Its bytes, over [most]. *)
  | Unwritable of { path : string; report : string }
  | Missing of string  (** A kept file, by its name, that is no longer there. *)

(** A kept file: its media type, what it is, and where it lies. *)
type found = { media : string; kind : kind; path : string }

val most : int
val folder : project:string -> string

val kept : folder:string -> Protocol.chat_upload -> (Protocol.chat_attachment, [> `Attachment of error ]) result

val found : folder:string -> string -> found option
val carried : from:string -> into:string -> Protocol.chat_attachment -> (unit, [> `Attachment of error ]) result

val explained : error -> string

(** What a model reads for a kept pin, by its name and its JSON: a lead line saying who pinned what on which page,
    then the JSON. *)
val told : name:string -> string -> string

val item : name:string -> string -> string
