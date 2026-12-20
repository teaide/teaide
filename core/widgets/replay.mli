(** An app's replay test, [tests/replay.json]: what a person does to its entry and what it shows after each step, run
    in teagent with no integration and no person (a call answers only what an [answer] step says), every view checked as the display channel checks it (a canvas's
    shaders compiled). *)

type step =
  | Shows of string  (** Some text of the view holds this. *)
  | Hides of string  (** No text of the view holds this. *)
  | Press of string  (** The button with this label. *)
  | Key of string  (** A key bound with [Widget.keys], named as the browser names it; a swipe is an arrow key. *)
  | Submit of { field : string; text : string }  (** The field with this placeholder, given this text. *)
  | Pointer of { press : Canvas.press; x : float; y : float }  (** On the first canvas with a pointer handler. *)
  | Ticks of int  (** At most this many ticks of the view's clock ([Widget.onFrame], [Widget.every]), fewer when it stops. *)
  | Feed of { source : string; data : Yojson.Safe.t }  (** A source the program listens to answers this. *)
  | Answer of { call : string; answer : (Yojson.Safe.t, string) result }
      (** From now on the call of this name, such as [people.invite], answers this data, or fails with these words. *)

type t = private { entry : string; steps : step * step list }

(** Why a replay did not pass. *)
type failure =
  | Unreadable of string  (** The replay file is not one. *)
  | Unbuilt of string  (** The program does not compile, start or draw. *)
  | Failed of { step : int; report : string }  (** Step [step], counted from 1, could not be taken or did not hold. *)

val of_json : Yojson.Safe.t -> (t, [> `Replay of failure ]) result
val parse : string -> (t, [> `Replay of failure ]) result
val run : (string * string) list -> t -> (unit, [> `Replay of failure ]) result Lwt.t
val explained : failure -> string
