type host
type observer

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  key : (Js.Json.t -> unit[@u]);
  sight : (Js.Json.t -> unit[@u]);
}

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external emit : host -> string -> string -> unit = "emit" [@@mel.module "@teaide/facades/define"]
external watch : host -> (unit -> unit) -> observer = "watch" [@@mel.module "@teaide/facades/lazy"]
external reserve : host -> string -> unit = "reserve" [@@mel.module "@teaide/facades/lazy"]
external measure : host -> string -> observer = "measure" [@@mel.module "@teaide/facades/lazy"]
external stop : observer -> unit = "stop" [@@mel.module "@teaide/facades/lazy"]

(** What the shell draws inside: a placeholder until the card comes near the viewport, then the widget. *)
module Sight = struct
  type t = Unseen | Seen

  let of_json json =
    Option.bind (Js.Json.decodeString json) (function "unseen" -> Some Unseen | "seen" -> Some Seen | _ -> None)
end

(** What the element does: nothing while detached, waits to come near the viewport, or remembers its height. *)
type state = Detached | Attached | Waiting of observer | Measuring of observer

let () =
  define "x-lazy" [| "key"; "sight" |] (fun host ->
      let state = ref Detached in
      let key = ref None in
      let sight = ref None in
      let release () = match !state with Waiting observer | Measuring observer -> stop observer | Detached | Attached -> () in
      let settle () =
        release ();
        state :=
          Option.value ~default:Attached
            (Option.bind !key (fun name ->
                 Option.map
                   (function
                     | Sight.Unseen ->
                         reserve host name;
                         Waiting (watch host (fun () -> emit host "lazy-visible" name))
                     | Sight.Seen -> Measuring (measure host name))
                   !sight))
      in
      let changed () = match !state with Detached -> () | Attached | Waiting _ | Measuring _ -> settle () in
      {
        connected = (fun [@u] () -> settle ());
        disconnected =
          (fun [@u] () ->
            release ();
            state := Detached);
        key =
          (fun [@u] json ->
            key := Js.Json.decodeString json;
            changed ());
        sight =
          (fun [@u] json ->
            sight := Sight.of_json json;
            changed ());
      })
