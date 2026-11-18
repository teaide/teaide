type host
type canvas

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  scene : (Js.Json.t -> unit[@u]);
}

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external create : host -> canvas = "create" [@@mel.module "@teaide/facades/canvas"]

external draw : canvas -> Js.Json.t array -> Js.Json.t array -> unit = "draw"
[@@mel.module "@teaide/facades/canvas"]

(** Nodes and edges as the shell sent them; a new stamp, or a new record when there is none, means a new scene. *)
module Scene : sig
  type t

  val of_json : Js.Json.t -> t option
  val nodes : t -> Js.Json.t array
  val edges : t -> Js.Json.t array
  val changed : t option -> t -> t option
end = struct
  (** What tells two scenes apart without comparing their content. *)
  type identity = Stamped of string | Record of Js.Json.t

  type t = { nodes : Js.Json.t array; edges : Js.Json.t array; identity : identity }

  let of_json json =
    Option.bind (Js.Json.decodeObject json) (fun fields ->
        let list name = Option.bind (Js.Dict.get fields name) Js.Json.decodeArray in
        let identity =
          Option.fold ~none:(Record json) ~some:(fun stamp -> Stamped stamp)
            (Option.bind (Js.Dict.get fields "stamp") Js.Json.decodeString)
        in
        Option.bind (list "nodes") (fun nodes -> Option.map (fun edges -> { nodes; edges; identity }) (list "edges")))

  let nodes t = t.nodes
  let edges t = t.edges

  let changed before after =
    Option.fold ~none:(Some after)
      ~some:(fun before ->
        match (before.identity, after.identity) with
        | Stamped a, Stamped b when String.equal a b -> None
        | Record a, Record b when a == b -> None
        | (Stamped _ | Record _), (Stamped _ | Record _) -> Some after)
      before
end

(** The X6 graph exists once the element was first connected; the scene survives detaching. *)
type state = Waiting of Scene.t option | Drawing of { canvas : canvas; shown : Scene.t option }

let () =
  define "x-canvas" [| "scene" |] (fun host ->
      let state = ref (Waiting None) in
      let paint canvas scene = draw canvas (Scene.nodes scene) (Scene.edges scene) in
      {
        connected =
          (fun [@u] () ->
            match !state with
            | Drawing _ -> ()
            | Waiting scene ->
                let canvas = create host in
                Option.iter (paint canvas) scene;
                state := Drawing { canvas; shown = scene });
        disconnected = (fun [@u] () -> ());
        scene =
          (fun [@u] json ->
            Option.iter
              (fun scene ->
                match !state with
                | Waiting _ -> state := Waiting (Some scene)
                | Drawing { canvas; shown } ->
                    Option.iter
                      (fun fresh ->
                        paint canvas fresh;
                        state := Drawing { canvas; shown = Some fresh })
                      (Scene.changed shown scene))
              (Scene.of_json json));
      })
