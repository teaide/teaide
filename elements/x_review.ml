type host
type watching

(** Callbacks one element instance gives to [define.js]. *)
type instance = { connected : (unit -> unit[@u]); disconnected : (unit -> unit[@u]) }

external define : string -> string array -> (host -> instance) -> unit = "define" [@@mel.module "@teaide/facades/define"]
external watch : host -> watching = "watch" [@@mel.module "@teaide/facades/review"]
external stop : host -> watching -> unit = "stop" [@@mel.module "@teaide/facades/review"]

(** Whether the element follows its review's changes. *)
type state = Idle | Watching of watching

let () =
  define "x-review" [||] (fun host ->
      let state = ref Idle in
      {
        connected =
          (fun [@u] () ->
            match !state with
            | Watching _ -> ()
            | Idle -> state := Watching (watch host));
        disconnected =
          (fun [@u] () ->
            match !state with
            | Idle -> ()
            | Watching watching ->
                stop host watching;
                state := Idle);
      })
