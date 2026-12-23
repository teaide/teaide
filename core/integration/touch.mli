(** What a call of a tool the core serves opens of the person's files. Every such tool declares it from its arguments
    ({!Hub.typed}), and the hub checks it in one place before the tool runs: a private read waits for the person's yes
    (docs/decisions.md, "Home reads that ask"). *)

type t =
  | Nothing  (** It answers from TeaIDE's own state, the network or its arguments, and opens no file of the person's. *)
  | Project  (** Files of the open project, its checkouts and its mounts only, kept inside them by the tool. *)
  | Contents of string list  (** The contents of these files, as the call names them; [~] is the home folder. *)
  | Names of string list  (** The names inside these folders. *)
  | Tree of string list  (** All that lies under these folders, as a search reads it. *)
  | Root of string list  (** Folders opened as projects, whose files the project's own tools then read. *)
  | Script of string  (** A shell line run on this computer with the person's rights. *)
  | Ssh_aliases  (** The Host aliases of [~/.ssh/config]: the names ssh connects by, never where they lead. *)
  | Ssh_hosts  (** Where each Host of [~/.ssh/config] leads: the owner's own, asked of anyone else. *)
  | Host_place of string  (** A connected host's folders and whose Claude it holds: the owner's own, as {!Ssh_hosts}. *)
  | Named of string list
      (** The strings of a call an integration's own server answers, which TeaIDE cannot declare for it: each is
          placed both as a path and as a shell line. *)
  | Page of string  (** An address the browser opens: a [file:] one shows the file it names. *)
  | Sealed of { folder : string; line : string }
      (** A line a sealed shell runs in its own copy of [folder], with an environment of its own: what it reads beyond
          the copy is placed. *)

(** The card a call waits on: its question, and whether it runs a line or opens files. *)
type asked = {
  question : string;
  reading : Protocol.private_reading;
  command : string option;  (** The line the question asks to run, shown as code. *)
}

(** The person's answer to the card. *)
type answer = Allowed | Declined

(** Every string a server's call carries, as {!Named}. *)
val named : Yojson.Safe.t -> t

(** The card this call needs before it runs, or none when what it opens is the person's to share. *)
val asked : Shell_reach.ground -> t -> asked option
