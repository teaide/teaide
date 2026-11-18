type host

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  state : (Js.Json.t -> unit[@u]);
}

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external watch : host -> (unit -> unit) -> unit = "watch" [@@mel.module "@teaide/facades/controlled"]
external hold : host -> bool -> unit = "hold" [@@mel.module "@teaide/facades/controlled"]

(** The state the model holds for the toggle inside; a click shows it until the model changes it. *)
module Switch = struct
  type t = On | Off

  let of_json json =
    Option.bind (Js.Json.decodeString json) (function "On" -> Some On | "Off" -> Some Off | _ -> None)

  let shown = function On -> true | Off -> false
end

let () =
  define "x-controlled" [| "state" |] (fun host ->
      let held = ref None in
      let apply () = Option.iter (fun state -> hold host (Switch.shown state)) !held in
      watch host apply;
      {
        connected = (fun [@u] () -> apply ());
        disconnected = (fun [@u] () -> ());
        state =
          (fun [@u] json ->
            held := Switch.of_json json;
            apply ());
      })
