type host
type observer

(** Callbacks one element instance gives to [define.js]. *)
type instance = { connected : (unit -> unit[@u]); disconnected : (unit -> unit[@u]) }

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external emit : host -> string -> string -> unit = "emit" [@@mel.module "@teaide/facades/define"]
external watch : host -> (unit -> unit) -> observer = "watch" [@@mel.module "@teaide/facades/lazy"]
external stop : observer -> unit = "stop" [@@mel.module "@teaide/facades/lazy"]

(** Whether the element waits to come near the viewport; it tells the shell once. *)
type state = Idle | Watching of observer

let () =
  define "x-lazy" [||] (fun host ->
      let state = ref Idle in
      {
        connected =
          (fun [@u] () ->
            match !state with
            | Watching _ -> ()
            | Idle -> state := Watching (watch host (fun () -> emit host "lazy-visible" "")));
        disconnected =
          (fun [@u] () ->
            match !state with
            | Idle -> ()
            | Watching observer ->
                stop observer;
                state := Idle);
      })
