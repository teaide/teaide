(** Which agent wrote a pull request, read from what the pull request says about itself: the author's account,
    [Co-authored-by] trailers of its commits, markers in its body, the apps of its check runs, its labels and its
    branch. Every combination of these yields exactly one attribution: the strongest kind of signal that names an
    agent wins (in that order), a tie inside one kind goes to the vendor listed first in [vendors] (Claude Code,
    Codex, Cursor, Copilot, Devin), and with no signal the author's account decides between a person and some other
    bot. [names] tells the agent one signal names, [label] a vendor's name as people read it. *)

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

val vendors : Protocol.vendor list

val detect : metadata -> Protocol.attribution

val names : Protocol.signal -> Protocol.vendor option

val label : Protocol.vendor -> string
