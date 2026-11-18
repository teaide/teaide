type host
type watchers

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  item : (Js.Json.t -> unit[@u]);
}

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external create : host -> watchers = "watchers" [@@mel.module "@teaide/facades/collab-people"]
external aim : watchers -> string Js.Nullable.t -> unit = "aim" [@@mel.module "@teaide/facades/collab-people"]
external resume : watchers -> unit = "resume" [@@mel.module "@teaide/facades/collab-people"]
external pause : watchers -> unit = "pause" [@@mel.module "@teaide/facades/collab-people"]

(** A queue item, [decision:<id>] or [diff:<id>], as people's presence names it. *)
module Item : sig
  type t

  val of_json : Js.Json.t -> t option
  val to_string : t -> string
end = struct
  type t = string

  let of_json json = Option.bind (Js.Json.decodeString json) (function "" -> None | item -> Some item)
  let to_string t = t
end

(** The facade exists once the element was first connected; the item survives detaching. *)
type state = Waiting of Item.t option | Showing of { watchers : watchers; item : Item.t option }

let () =
  define "x-watchers" [| "item" |] (fun host ->
      let state = ref (Waiting None) in
      let shown watchers item = aim watchers (Js.Nullable.fromOption (Option.map Item.to_string item)) in
      {
        connected =
          (fun [@u] () ->
            match !state with
            | Showing { watchers; _ } -> resume watchers
            | Waiting item ->
                let watchers = create host in
                shown watchers item;
                resume watchers;
                state := Showing { watchers; item });
        disconnected = (fun [@u] () -> match !state with Showing { watchers; _ } -> pause watchers | Waiting _ -> ());
        item =
          (fun [@u] json ->
            let item = Item.of_json json in
            match !state with
            | Waiting _ -> state := Waiting item
            | Showing { watchers; _ } ->
                shown watchers item;
                state := Showing { watchers; item });
      })
