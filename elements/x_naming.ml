type host

(** Callbacks one element instance gives to [define.js]. *)
type instance = { connected : (unit -> unit[@u]); disconnected : (unit -> unit[@u]) }

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external emit : host -> string -> string -> unit = "emit" [@@mel.module "@teaide/facades/define"]
external watch : host -> (string -> unit) -> (unit -> unit) -> unit = "watch" [@@mel.module "@teaide/facades/naming"]
external focus : host -> unit = "focus" [@@mel.module "@teaide/facades/naming"]

(** Whether the person still types the name, or already gave or dropped it; only the first ending counts. *)
type state = Typing | Settled

let () =
  define "x-naming" [||] (fun host ->
      let state = ref Typing in
      let settle name value =
        match !state with
        | Settled -> ()
        | Typing ->
            state := Settled;
            emit host name value
      in
      watch host (fun value -> settle "naming-done" value) (fun () -> settle "naming-cancel" "");
      { connected = (fun [@u] () -> focus host); disconnected = (fun [@u] () -> ()) })
