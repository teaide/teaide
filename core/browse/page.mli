(** The shared browser of one project: one Chrome, started when someone or an agent first opens a page, with one tab laid out at its [Viewport] at scale 1. People watch it as a JPEG screencast that runs only while
    someone looked in the last 3 seconds, drive it with their pointer and keys, point at its elements and pin them to
    a chat. An agent drives it through the [browser] integration ([Tools]); while a person drives, the agent waits
    until they hand it back. Who drives, the pins and their resolution are journaled; frames, outlines and logs are
    replies to the one who asked. *)

type t

(** An agent's way to name an element: a ref of the page's accessibility snapshot ([e12]), or a CSS selector. *)
type aim = Ref of int | Selector of string

(** What an agent's action did, as its step reads in the chat ("Clicked New post"), the page it was on, and what it
    read. *)
type done_ = { step : string; url : string; output : string }

(** [profile]: the folder of the Chrome profile, kept so the person stays signed in. [console]: the file the page's
    console lines are written to. [journal] appends an event of the browser. [past]: the journal so far, for the pins. *)
val create : profile:string -> console:string -> journal:(Protocol.body -> unit) -> past:Protocol.body list -> t

val look : t -> by:Protocol.steerer -> after:int -> (Protocol.reply, Protocol.problem) result Lwt.t
val fit : t -> width:int -> height:int -> (unit, Protocol.problem) result Lwt.t
val opened : t -> by:Protocol.steerer -> string -> (unit, Protocol.problem) result Lwt.t
val input : t -> by:Protocol.steerer -> Protocol.browser_input -> (unit, Protocol.problem) result Lwt.t

(** The text selected on the page once it has taken all the hand did; a password is never read. *)
val copied : t -> by:Protocol.steerer -> Protocol.browser_take -> (Protocol.reply, Protocol.problem) result Lwt.t

val went : t -> by:Protocol.steerer -> Protocol.browser_go -> (unit, Protocol.problem) result Lwt.t
val hand_back : t -> by:Protocol.steerer -> unit
val hover : t -> by:Protocol.steerer -> x:float -> y:float -> Protocol.browser_aim -> (Protocol.reply, Protocol.problem) result Lwt.t
val pick : t -> by:Protocol.steerer -> Protocol.browser_at -> (Protocol.reply, Protocol.problem) result Lwt.t
val logs : t -> (Protocol.reply, Protocol.problem) result Lwt.t
val forget : t -> string option -> (unit, Protocol.problem) result Lwt.t

(** Pins what [by] picked last: journals the pin and answers the files to attach to the chat message that carries it,
    [pin-N.json] with the parts kept and [pin-N.png] with the crop when it is kept. [keep] stores the crop as a chat
    attachment, so the pin names it. *)
val pin :
  t ->
  by:Protocol.steerer ->
  words:string ->
  parts:Protocol.browser_part list ->
  session:Protocol.session_ref ->
  keep:(Protocol.chat_upload -> (Protocol.chat_attachment, string) result) ->
  (Protocol.page_pin * Protocol.chat_upload list, Protocol.problem) result

(** Resolves a pin: a person only their own, an agent any. *)
val resolve : t -> by:Protocol.pin_resolver -> int -> (unit, string) result

val failed : string -> string -> Protocol.problem

(** The agent's side. Each waits while a person drives, then drives itself. *)

val agent_open : t -> agent:string -> string -> (done_, string) result Lwt.t
val agent_read : t -> agent:string -> (done_, string) result Lwt.t
val agent_click : t -> agent:string -> aim -> (done_, string) result Lwt.t
val agent_type : t -> agent:string -> aim -> text:string -> submit:[ `Submit | `Stay ] -> (done_, string) result Lwt.t

(** The page as a JPEG, base64. *)
val agent_screenshot : t -> agent:string -> (done_ * string, string) result Lwt.t

val agent_console : t -> (done_, string) result Lwt.t
val agent_network : t -> (done_, string) result Lwt.t

val pinned : t -> Protocol.reply

(** The pins not yet resolved. *)
val pins : t -> Protocol.page_pin list
