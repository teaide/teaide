type host
type observer

(** Callbacks one element instance gives to [define.js]. *)
type instance = { connected : (unit -> unit[@u]); disconnected : (unit -> unit[@u]) }

(** The rows the Carbon pagination inside shows: the first one's index and how many. *)
type span = < start : int ; size : int > Js.t

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external span : host -> span = "span" [@@mel.module "@teaide/facades/paged"]
external show : host -> int -> int -> unit = "show" [@@mel.module "@teaide/facades/paged"]
external watch : host -> (unit -> unit) -> observer = "watch" [@@mel.module "@teaide/facades/paged"]
external stop : observer -> unit = "stop" [@@mel.module "@teaide/facades/paged"]

(** Whether the element follows its pagination and the rows the shell patches in. *)
type state = Idle | Watching of observer

let () =
  define "x-paged" [||] (fun host ->
      let state = ref Idle in
      let follow () =
        let shown = span host in
        show host shown##start shown##size
      in
      {
        connected =
          (fun [@u] () ->
            match !state with
            | Watching _ -> ()
            | Idle ->
                state := Watching (watch host follow);
                follow ());
        disconnected =
          (fun [@u] () ->
            match !state with
            | Idle -> ()
            | Watching observer ->
                stop observer;
                state := Idle);
      })
