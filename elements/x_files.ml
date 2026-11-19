type host

(** Callbacks one element instance gives to [define.js]. *)
type instance = { connected : (unit -> unit[@u]); disconnected : (unit -> unit[@u]) }

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external emit : host -> string -> string -> unit = "emit" [@@mel.module "@teaide/facades/define"]
external follow : host -> (string -> unit) -> (string -> unit) -> unit = "follow" [@@mel.module "@teaide/facades/files"]

(** Whether the element listens to drags over its tree yet; it starts once and keeps listening. *)
type state = Idle | Following

let () =
  define "x-files" [||] (fun host ->
      let state = ref Idle in
      {
        connected =
          (fun [@u] () ->
            match !state with
            | Following -> ()
            | Idle ->
                state := Following;
                follow host (fun branch -> emit host "files-drag" branch) (fun branch -> emit host "files-drop" branch));
        disconnected = (fun [@u] () -> ());
      })
