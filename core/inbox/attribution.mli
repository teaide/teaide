(** Which agent wrote a pull request, read from what the pull request says about itself: the author's account,
    [Co-authored-by] trailers of its commits, markers in its body, the apps of its check runs, its labels and its
    branch. Every combination of these yields exactly one attribution: the strongest kind of signal that names an
    agent wins (in that order), a tie inside one kind goes to the vendor listed first in [vendors], and with no
    signal the author's account decides between a person and some other bot. *)

(** Whether the author's account is a person's or an app's. *)
type account = Person | App

(** What a pull request offers for attribution. *)
type metadata = {
  author : string;  (** The login that opened it. *)
  account : account;
  branch : string;  (** The head branch. *)
  body : string;
  labels : string list;
  messages : string list;  (** Its commits' full messages. *)
  apps : string list;  (** The apps (slugs) of its check runs. *)
}

(** The agents TeaIDE knows, in the order that breaks a tie. *)
val vendors : Protocol.vendor list

val detect : metadata -> Protocol.attribution

(** The agent a signal names, or [None] for an author login that names none (a person or another bot). *)
val names : Protocol.signal -> Protocol.vendor option

(** The vendor's name as people read it, such as ["Claude Code"]. *)
val label : Protocol.vendor -> string
