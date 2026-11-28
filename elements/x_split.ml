type host
type watching

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = { connected : (unit -> unit[@u]); disconnected : (unit -> unit[@u]); layout : (Js.Json.t -> unit[@u]) }

external define : string -> string array -> (host -> instance) -> unit = "define" [@@mel.module "@teaide/facades/define"]
external emit : host -> string -> Js.Json.t -> unit = "emit" [@@mel.module "@teaide/facades/define"]
external frame : host -> string -> string array -> unit = "frame" [@@mel.module "@teaide/facades/split"]
external extent : host -> int = "extent" [@@mel.module "@teaide/facades/split"]
external place : host -> int array -> unit = "place" [@@mel.module "@teaide/facades/split"]

external watch : host -> (unit -> unit[@u]) -> (int -> int -> int -> unit[@u]) -> watching = "watch"
[@@mel.module "@teaide/facades/split"]

external unwatch : host -> watching -> unit = "unwatch" [@@mel.module "@teaide/facades/split"]

(** A split as the shell describes it: its key, its axis, its panes, and the sizes the person kept. *)
module Layout : sig
  type t = private { key : string; axis : string; panes : Geometry.Split.pane list; kept : Geometry.Split.sizes }

  val of_json : Js.Json.t -> t option
  val keeping : Geometry.Split.sizes -> t -> t
end = struct
  type t = { key : string; axis : string; panes : Geometry.Split.pane list; kept : Geometry.Split.sizes }

  let of_json json =
    Option.bind (Js.Json.decodeObject json) (fun fields ->
        let text fields name = Option.bind (Js.Dict.get fields name) Js.Json.decodeString in
        let whole fields name = Option.map int_of_float (Option.bind (Js.Dict.get fields name) Js.Json.decodeNumber) in
        let pane json : Geometry.Split.pane option =
          Option.bind (Js.Json.decodeObject json) (fun fields ->
              Option.map
                (fun key : Geometry.Split.pane ->
                  {
                    key;
                    extent =
                      Option.fold
                        ~none:(Geometry.Split.Share (Option.value ~default:1 (whole fields "share")))
                        ~some:(fun pixels -> Geometry.Split.Pixels pixels)
                        (whole fields "pixels");
                    least = Option.value ~default:0 (whole fields "least");
                    ceiling = Option.fold ~none:Geometry.Split.Unbounded ~some:(fun top -> Geometry.Split.Bounded top) (whole fields "most");
                    fold = (match text fields "fold" with Some "shut" -> Shut | Some _ | None -> Open);
                  })
                (text fields "key"))
        in
        Option.map
          (fun key ->
            {
              key;
              axis = Option.value ~default:"across" (text fields "axis");
              panes = Option.fold ~none:[] ~some:(fun panes -> List.filter_map pane (Array.to_list panes)) (Option.bind (Js.Dict.get fields "panes") Js.Json.decodeArray);
              kept =
                Option.fold ~none:[]
                  ~some:(fun kept ->
                    List.filter_map
                      (fun (pane, size) -> Option.map (fun size -> (pane, int_of_float size)) (Js.Json.decodeNumber size))
                      (Array.to_list (Js.Dict.entries kept)))
                  (Option.bind (Js.Dict.get fields "kept") Js.Json.decodeObject);
            })
          (text fields "key"))

  let keeping sizes t = { t with kept = sizes @ List.filter (fun (pane, _) -> not (List.mem_assoc pane sizes)) t.kept }
end

(** Where a sash's gesture stands, as the page reports it. *)
type phase = Started | Moving | Released

(** A drag of a sash: nothing, or the sash (among the shown panes) and the sizes when it started. *)
type drag = Still | Dragging of { handle : int; start : Geometry.Split.sizes }

(** Whether the element is in the page and follows its box and its sashes. *)
type attachment = Detached | Attached of watching

type state = { layout : Layout.t option; sizes : Geometry.Split.sizes; drag : drag; attachment : attachment }

let () =
  define "x-split" [| "layout" |] (fun host ->
      let state = ref { layout = None; sizes = []; drag = Still; attachment = Detached } in
      let shown (layout : Layout.t) = List.filter (fun (pane : Geometry.Split.pane) -> pane.fold = Open) layout.panes in
      let placed (layout : Layout.t) sizes =
        place host (Array.of_list (List.map (fun (pane : Geometry.Split.pane) -> Option.value ~default:0 (List.assoc_opt pane.key sizes)) layout.panes))
      in
      let settle () =
        Option.iter
          (fun (layout : Layout.t) ->
            match (!state.drag, !state.attachment) with
            | Dragging _, _ | _, Detached -> ()
            | Still, Attached _ ->
                let length = extent host - max 0 (List.length (shown layout) - 1) in
                if length > 0 then begin
                  let held = List.filter (fun (pane, size) -> size > 0 && not (List.mem_assoc pane layout.kept)) !state.sizes in
                  let current =
                    Option.fold ~none:held
                      ~some:(fun _ ->
                        List.filter
                          (fun (key, _) ->
                            List.exists
                              (fun (pane : Geometry.Split.pane) ->
                                pane.key = key && match pane.extent with Pixels _ -> true | Share _ -> false)
                              layout.panes)
                          held)
                      (List.find_opt
                         (fun (pane : Geometry.Split.pane) ->
                           pane.fold = Open && not (List.exists (fun (key, size) -> key = pane.key && size > 0) !state.sizes))
                         layout.panes)
                  in
                  let sizes = Geometry.Split.solve ~length layout.panes ~kept:(layout.kept @ current) in
                  state := { !state with sizes };
                  placed layout sizes
                end)
          !state.layout
      in
      let dragged =
       fun [@u] handle by code ->
        let phase = match code with 0 -> Started | 1 -> Moving | _ -> Released in
        Option.iter
          (fun (layout : Layout.t) ->
            let visible = shown layout in
            let among =
              List.length (List.filter (fun (pane : Geometry.Split.pane) -> pane.fold = Open) (List.filteri (fun index _ -> index <= handle) layout.panes)) - 1
            in
            match (phase, !state.drag) with
            | Started, _ -> state := { !state with drag = Dragging { handle = among; start = !state.sizes } }
            | _, Still -> ()
            | _, Dragging { handle; start } ->
                let sizes = Geometry.Split.drag layout.panes start ~handle ~by in
                placed layout sizes;
                if phase = Released then begin
                  let open_ = List.filter (fun (pane, _) -> List.exists (fun (shown : Geometry.Split.pane) -> shown.key = pane) visible) sizes in
                  state := { !state with sizes; drag = Still; layout = Some (Layout.keeping open_ layout) };
                  emit host "split-resized"
                    (Js.Json.object_
                       (Js.Dict.fromList
                          [
                            ("key", Js.Json.string layout.key);
                            ("sizes", Js.Json.string (String.concat "," (List.map (fun (pane, size) -> pane ^ "=" ^ string_of_int size) open_)));
                          ]))
                end
                else state := { !state with sizes })
          !state.layout
      in
      {
        connected =
          (fun [@u] () ->
            match !state.attachment with
            | Attached _ -> ()
            | Detached ->
                Option.iter (fun (layout : Layout.t) -> frame host layout.axis (Array.of_list (List.map (fun (pane : Geometry.Split.pane) -> pane.key) layout.panes))) !state.layout;
                state := { !state with attachment = Attached (watch host (fun [@u] () -> settle ()) dragged) };
                settle ());
        disconnected =
          (fun [@u] () ->
            match !state.attachment with
            | Detached -> ()
            | Attached watching ->
                unwatch host watching;
                state := { !state with attachment = Detached; drag = Still });
        layout =
          (fun [@u] json ->
            Option.iter
              (fun (layout : Layout.t) ->
                frame host layout.axis (Array.of_list (List.map (fun (pane : Geometry.Split.pane) -> pane.key) layout.panes));
                state := { !state with layout = Some layout };
                settle ())
              (Layout.of_json json));
      })
