(** An app's page in the Store (board N, docs/store.md "An app's page"): what its author says to sell it, in
    [store.json]'s [page]. It is listed in the signed index, so the Store shows it before anything is installed. *)

(** The colour of a row's dot and pill: a Carbon tag's. *)
module Tone : sig
  type t = Green | Red | Blue | Purple | Gray
end

(** One line of a list the app draws: its dot, its title, a line under it, and a pill or a note at its end. *)
module Row : sig
  (** What stands at a row's end. *)
  type right = Pill of string | Note of string | Bare

  type t = { tone : Tone.t; title : string; under : string option; right : right }

  val of_json : Yojson.Basic.t -> t
  val to_json : t -> Yojson.Basic.t
end

(** One of its screens as the page shows it: a caption over rows. *)
type screen = { caption : string; rows : Row.t list }

(** What asking an agent this does: only read (perhaps naming what), or write after the person's OK. *)
type reach = Reads | Reads_from of string | Writes

type ask = { ask : string; reach : reach }

(** One "Safe by design" fact: a short title and a sentence. *)
type fact = { title : string; says : string }

(** A value the person gives a server that runs on their machine: the variable it fills, a label and a hint. *)
type field = { secret : string; label : string; placeholder : string }

(** How connecting goes, beyond what app.json's server says: a token made on the vendor's site (its name, the page
    that makes one with the right permissions filled in, and a hint of its form), values typed in, or a sign-in the
    person already has on this machine, in words. A server that signs in with OAuth needs none. *)
type connect = Token of { site : string; link : string; placeholder : string } | Fields of field * field list | Own_sign_in of string

(** Exactly three of a kind, in order. *)
type 'a three = 'a * 'a * 'a

type t = private {
  promise : string;  (** What it does, in one line. *)
  by : string;  (** Whose server it is, such as "GitHub's official MCP server". *)
  screens : screen list;
  asks : ask three;
  facts : fact three;
  reach : string list;  (** What it will be able to do, shown before connecting. *)
  feeds : string option;  (** What it brings to Waiting for you, such as "Review requests and failed checks". *)
  connect : connect option;
}

(** Reads [store.json]'s [page], or says what is wrong with it. *)
val read : Yojson.Safe.t -> (t, [> `Page of string ]) result

val of_json : Yojson.Basic.t -> t
val to_json : t -> Yojson.Basic.t
