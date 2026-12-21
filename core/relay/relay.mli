(** Chats of other projects in one window: a page's commands and thread sources for a chat of another project go to
    that project's core over one loopback socket per page and project, and its answers come back to the page. *)

(** A source of another project's core, as the page names it: [relay:{"project":…,"source":…}]. *)
module Source : sig
  type t = private { project : string; source : string; named : string }  (** [named] is the page's own words for it. *)

  val make : project:string -> string -> t
  val of_string : string -> t option
  val to_string : t -> string
end

(** A chat command another project's core runs: the closed set a chat needs, with the reads of its checkout and the
    shared browser of its project. *)
module Command : sig
  type t

  val of_protocol : Protocol.command -> t option
  val to_protocol : t -> Protocol.command
end

(** A socket to another core: what it posts, when it has ended, and how to end it. *)
type socket = { post : Yojson.Safe.t -> unit Lwt.t; closed : unit Lwt.t; close : unit -> unit Lwt.t }

val wire : Projects.Core.t -> heard:(Protocol.reply -> unit) -> (socket, Node.Wire.error) result Lwt.t

(** One page's relays. *)
type t

val opened :
  reach:(string -> (Projects.Core.route, Protocol.problem) result Lwt.t) ->
  ready:(string -> unit Lwt.t) ->
  connect:(Projects.Core.t -> heard:(Protocol.reply -> unit) -> (socket, Node.Wire.error) result Lwt.t) ->
  here:(Protocol.command -> unit Lwt.t) ->
  reply:(Protocol.reply -> unit Lwt.t) ->
  t

val watch : t -> Source.t list -> unit Lwt.t
val send : t -> project:string -> Command.t -> unit Lwt.t
val close : t -> unit Lwt.t
