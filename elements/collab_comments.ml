type host
type notes

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  target : (Js.Json.t -> unit[@u]);
}

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external create : host -> notes = "notes" [@@mel.module "@teaide/facades/collab-people"]
external aim : notes -> Js.Json.t -> unit = "aim" [@@mel.module "@teaide/facades/collab-people"]
external resume : notes -> unit = "resume" [@@mel.module "@teaide/facades/collab-people"]
external pause : notes -> unit = "pause" [@@mel.module "@teaide/facades/collab-people"]

(** What the comments are on: [widget:<id>] or [node:<surface>/<cell>], as the shell names it. *)
module Target : sig
  type t

  val of_json : Js.Json.t -> t option
  val to_json : t -> Js.Json.t
end = struct
  type t = Widget of string | Node of string

  let of_json json =
    let after prefix name =
      if String.length name > String.length prefix && String.sub name 0 (String.length prefix) = prefix then
        Some (String.sub name (String.length prefix) (String.length name - String.length prefix))
      else None
    in
    Option.bind (Js.Json.decodeString json) (fun name ->
        match (after "widget:" name, after "node:" name) with
        | Some widget, _ -> Some (Widget widget)
        | None, Some node -> Some (Node node)
        | None, None -> None)

  let to_json t =
    Js.Json.object_
      (Js.Dict.fromList
         (match t with
         | Widget widget -> [ ("tag", Js.Json.string "widget"); ("widget", Js.Json.string widget) ]
         | Node node -> [ ("tag", Js.Json.string "node"); ("node", Js.Json.string node) ]))
end

(** The facade exists once the element was first connected; the target survives detaching. *)
type state = Waiting of Target.t option | Showing of { notes : notes; target : Target.t option }

let () =
  define "x-comments" [| "target" |] (fun host ->
      let state = ref (Waiting None) in
      let shown notes = Option.iter (fun target -> aim notes (Target.to_json target)) in
      {
        connected =
          (fun [@u] () ->
            match !state with
            | Showing { notes; _ } -> resume notes
            | Waiting target ->
                let notes = create host in
                shown notes target;
                resume notes;
                state := Showing { notes; target });
        disconnected = (fun [@u] () -> match !state with Showing { notes; _ } -> pause notes | Waiting _ -> ());
        target =
          (fun [@u] json ->
            let target = Target.of_json json in
            match !state with
            | Waiting _ -> state := Waiting target
            | Showing { notes; _ } ->
                shown notes target;
                state := Showing { notes; target });
      })
