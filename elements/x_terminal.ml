type host
type view
type pane

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  place : (Js.Json.t -> unit[@u]);
  session : (Js.Json.t -> unit[@u]);
}

(** One tab as the facade draws it: its label and its one or two panes, left to right. *)
type shown = { label : string; panes : pane array }

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external create : host -> (string -> unit) -> (int -> unit) -> view = "create" [@@mel.module "@teaide/facades/terminal"]
external pane : view -> Terminal_colours.t -> (Js.Json.t -> unit) -> pane = "pane" [@@mel.module "@teaide/facades/terminal"]
external paint : pane -> Terminal_colours.t -> unit = "paint" [@@mel.module "@teaide/facades/terminal"]
external fresh : pane -> unit = "fresh" [@@mel.module "@teaide/facades/terminal"]
external join : pane -> string -> unit = "join" [@@mel.module "@teaide/facades/terminal"]
external again : pane -> string option -> unit = "again" [@@mel.module "@teaide/facades/terminal"]
external waits : pane -> string -> unit = "waits" [@@mel.module "@teaide/facades/terminal"]

(** What of an element's looks counts when the browser is asked whether it shows. *)
type looks = { visibilityProperty : bool }

external shows : host -> looks -> bool = "checkVisibility" [@@mel.send]
external emit : host -> string -> unit = "emit" [@@mel.module "@teaide/facades/define"]
external ended : pane -> Js.Json.t -> unit = "ended" [@@mel.module "@teaide/facades/terminal"]
external broken : pane -> string -> unit = "broken" [@@mel.module "@teaide/facades/terminal"]
external finish : pane -> unit = "finish" [@@mel.module "@teaide/facades/terminal"]
external dispose : pane -> unit = "dispose" [@@mel.module "@teaide/facades/terminal"]
external clear : pane -> unit = "clear" [@@mel.module "@teaide/facades/terminal"]
external layout : view -> shown array -> int -> pane -> unit = "layout" [@@mel.module "@teaide/facades/terminal"]
external load : string -> string Js.Nullable.t = "load" [@@mel.module "@teaide/facades/terminal"]
external save : string -> string -> unit = "save" [@@mel.module "@teaide/facades/terminal"]
external destroy : view -> unit = "destroy" [@@mel.module "@teaide/facades/terminal"]

(** What a pane's socket and keys report. *)
module Event : sig
  type t =
    | Attached of { id : string; title : string }
    | Exited of Js.Json.t  (** The exit code, or null when the core did not say. *)
    | Gone  (** The session no longer exists. *)
    | Untrusted  (** The person has not let TeaIDE run code from this project. *)
    | Unreachable of string  (** The terminal server does not answer yet, and what the core said of it. *)
    | Refused of string  (** Any other refusal, in the core's words. *)
    | Lost  (** The socket closed with no exit or refusal: the core went away. *)
    | Typed  (** A key pressed in a pane whose session ended. *)
    | Focused

  val of_json : Js.Json.t -> t option
end = struct
  type t = Attached of { id : string; title : string } | Exited of Js.Json.t | Gone | Untrusted | Unreachable of string | Refused of string | Lost | Typed | Focused

  let of_json json =
    Option.bind (Js.Json.decodeObject json) (fun fields ->
        let text name = Option.bind (Js.Dict.get fields name) Js.Json.decodeString in
        match text "kind" with
        | Some "attached" -> Option.bind (text "id") (fun id -> Option.map (fun title -> Attached { id; title }) (text "title"))
        | Some "exited" -> Some (Exited (Option.value ~default:Js.Json.null (Js.Dict.get fields "code")))
        | Some "refused" ->
            Option.map
              (fun code ->
                let said = Option.value ~default:code (text "said") in
                Option.value ~default:(Refused said)
                  (List.assoc_opt code [ ("unknown_session", Gone); ("untrusted", Untrusted); ("unreachable", Unreachable said) ]))
              (text "code")
        | Some "lost" -> Some Lost
        | Some "typed" -> Some Typed
        | Some "focused" -> Some Focused
        | Some _ | None -> None)
end

(** The sessions an element showed, kept per place in the tab's session storage so a reload reattaches to them. *)
module Kept : sig
  type t = { tabs : string list list; active : int }

  val of_string : string -> t option
  val to_string : t -> string
end = struct
  type t = { tabs : string list list; active : int }

  let of_string text =
    match Js.Json.parseExn text with
    | exception _ -> None
    | json ->
        Option.bind (Js.Json.decodeObject json) (fun fields ->
            Option.map
              (fun tabs ->
                {
                  tabs =
                    List.filter_map
                      (fun tab ->
                        Option.map
                          (fun ids -> List.filter_map Js.Json.decodeString (Array.to_list ids))
                          (Js.Json.decodeArray tab))
                      (Array.to_list tabs);
                  active =
                    Option.fold ~none:0 ~some:int_of_float (Option.bind (Js.Dict.get fields "active") Js.Json.decodeNumber);
                })
              (Option.bind (Js.Dict.get fields "tabs") Js.Json.decodeArray))

  let to_string t =
    Js.Json.stringify
      (Js.Json.object_
         (Js.Dict.fromList
            [
              ( "tabs",
                Js.Json.array
                  (Array.of_list (List.map (fun ids -> Js.Json.array (Array.of_list (List.map Js.Json.string ids))) t.tabs)) );
              ("active", Js.Json.number (float_of_int t.active));
            ]))
end

(** Whether the person was asked since the terminal came on screen: the shell draws it before it is opened. *)
type asking = Offscreen | Asked

(** Why a pane tries its socket again each second. *)
type wait =
  | Unallowed of asking  (** Until the person lets TeaIDE run code from this project. *)
  | Starting of int  (** The terminal server starts; how many times it was tried. *)

(** Where a pane's session stands. *)
type link =
  | Opening  (** A fresh session is being opened. *)
  | Joining of string  (** Attaching, or reattaching, to a session by id. *)
  | Waiting of { session : string option; wait : wait }  (** For a fresh session, or to join one by id. *)
  | Live of { id : string; title : string }
  | Ended of { title : string }
  | Broken  (** The core refused the socket. *)

(** Which side of a split has the keyboard. *)
type side = Left | Right

(** A toolbar button the person pressed: a new tab, a split of the current one, clear, or close the focused session. *)
type command = Add | Divide | Clear | Close

(** A tab: one pane, or two side by side; panes are named by key. *)
type tab = Single of int | Split of { left : int; right : int; focus : side }

(** What a connected element shows: how it follows the theme, its panes by key, its tabs, the active one, and the next key. *)
type model = { view : view; following : Theme.following; place : string; panes : (int * (pane * link)) list; tabs : tab list; active : int; next : int }

(** The element's state: what it waits to show while detached, or what it shows. *)
type state = Detached of { place : string; session : string option } | Shown of model

let () =
  define "x-terminal" [| "place"; "session" |] (fun host ->
      let state = ref (Detached { place = "terminal"; session = None }) in
      let storage place = "teaide-terminal:" ^ place in
      let id_of link = match link with Joining id | Live { id; _ } -> Some id | Waiting { session; _ } -> session | Opening | Ended _ | Broken -> None in
      let keys tab = match tab with Single key -> [ key ] | Split { left; right; _ } -> [ left; right ] in
      let focused tab = match tab with Single key | Split { left = key; focus = Left; _ } | Split { right = key; focus = Right; _ } -> key in
      let rec shown model =
        match (model.tabs, List.nth_opt model.tabs model.active) with
        | [], _ -> opened { model with active = 0 } Opening
        | _ :: _, None -> shown { model with active = List.length model.tabs - 1 }
        | _ :: _, Some tab ->
            let label key =
              Option.fold ~none:"Terminal"
                ~some:(fun (_, link) ->
                  match link with Live { title; _ } -> title | Ended { title } -> title ^ " (ended)" | Opening | Joining _ | Waiting _ | Broken -> "Terminal")
                (List.assoc_opt key model.panes)
            in
            let views tab = Array.of_list (List.filter_map (fun key -> Option.map fst (List.assoc_opt key model.panes)) (keys tab)) in
            Option.iter
              (fun (focus, _) ->
                layout model.view
                  (Array.of_list (List.map (fun tab -> { label = String.concat " | " (List.map label (keys tab)); panes = views tab }) model.tabs))
                  model.active focus)
              (List.assoc_opt (focused tab) model.panes);
            save (storage model.place)
              (Kept.to_string
                 {
                   tabs =
                     List.filter
                       (fun ids -> ids <> [])
                       (List.map (fun tab -> List.filter_map (fun key -> Option.bind (List.assoc_opt key model.panes) (fun (_, link) -> id_of link)) (keys tab)) model.tabs);
                   active = model.active;
                 });
            state := Shown model;
            model
      and added model link =
        let key = model.next in
        let view = pane model.view (Terminal_colours.shown ()) (fun json -> Option.iter (heard key) (Event.of_json json)) in
        (match link with Joining id -> join view id | Opening -> fresh view | Waiting _ | Live _ | Ended _ | Broken -> ());
        ({ model with panes = model.panes @ [ (key, (view, link)) ]; next = key + 1 }, key)
      and opened model link =
        let model, key = added model link in
        shown { model with tabs = model.tabs @ [ Single key ]; active = List.length model.tabs }
      and removed model key =
        let tabs =
          List.filter_map
            (fun tab ->
              match tab with
              | Single other when other = key -> None
              | Split { left; right; _ } when left = key -> Some (Single right)
              | Split { left; right; _ } when right = key -> Some (Single left)
              | Single _ | Split _ -> Some tab)
            model.tabs
        in
        shown { model with panes = List.remove_assoc key model.panes; tabs; active = min model.active (max 0 (List.length tabs - 1)) }
      and relinked model key link =
        shown { model with panes = List.map (fun (other, (view, old)) -> (other, (view, if other = key then link else old))) model.panes }
      and heard key event =
        match (!state, event) with
        | Detached _, _ -> ()
        | Shown model, event -> (
            Option.iter
              (fun (view, link) ->
                match (event, link) with
                | Event.Attached { id; title }, _ -> ignore (relinked model key (Live { id; title }))
                | Event.Exited code, (Live { title; _ }) ->
                    ended view code;
                    ignore (relinked model key (Ended { title }))
                | Event.Exited code, (Opening | Joining _ | Waiting _ | Ended _ | Broken) ->
                    ended view code;
                    ignore (relinked model key (Ended { title = "Terminal" }))
                | Event.Gone, _ ->
                    dispose view;
                    ignore (removed model key)
                | Event.Untrusted, Waiting { session; wait = Unallowed asked } ->
                    let asking = if shows host { visibilityProperty = true } then Asked else Offscreen in
                    (match (asked, asking) with Offscreen, Asked -> emit host "teaide-trust" | Offscreen, Offscreen | Asked, (Asked | Offscreen) -> ());
                    again view session;
                    ignore (relinked model key (Waiting { session; wait = Unallowed asking }))
                | Event.Untrusted, _ ->
                    let session = id_of link in
                    waits view "TeaIDE has not run anything from this project before. The terminal opens once you allow it; press any key to be asked again.";
                    ignore (relinked model key (Waiting { session; wait = Unallowed Offscreen }));
                    heard key Event.Untrusted
                | Event.Unreachable _, Waiting { session; wait = Starting tries } when tries < 20 ->
                    again view session;
                    ignore (relinked model key (Waiting { session; wait = Starting (tries + 1) }))
                | Event.Unreachable _, (Opening | Joining _ | Live _ | Waiting { wait = Unallowed _; _ }) ->
                    let session = id_of link in
                    waits view "The terminal server is starting…";
                    again view session;
                    ignore (relinked model key (Waiting { session; wait = Starting 1 }))
                | (Event.Refused said | Event.Unreachable said), _ ->
                    broken view said;
                    ignore (relinked model key Broken)
                | Event.Lost, Waiting { session; _ } -> again view session
                | Event.Lost, (Live { id; _ } | Joining id) ->
                    again view (Some id);
                    ignore (relinked model key (Joining id))
                | Event.Lost, Opening ->
                    broken view "The core went away.";
                    ignore (relinked model key Broken)
                | Event.Lost, (Ended _ | Broken) -> ()
                | Event.Typed, (Ended _ | Broken | Waiting _) ->
                    dispose view;
                    ignore (removed model key)
                | Event.Typed, (Opening | Joining _ | Live _) -> ()
                | Event.Focused, _ ->
                    ignore
                      (shown
                         {
                           model with
                           tabs =
                             List.map
                               (fun tab ->
                                 match tab with
                                 | Split split when split.left = key -> Split { split with focus = Left }
                                 | Split split when split.right = key -> Split { split with focus = Right }
                                 | Single _ | Split _ -> tab)
                               model.tabs;
                         }))
              (List.assoc_opt key model.panes))
      in
      let pressed name =
        let current model =
          Option.bind (List.nth_opt model.tabs model.active) (fun tab ->
              let key = focused tab in
              Option.map (fun (view, link) -> (key, view, link)) (List.assoc_opt key model.panes))
        in
        match (!state, List.assoc_opt name [ ("new", Add); ("split", Divide); ("clear", Clear); ("close", Close) ]) with
        | Detached _, _ | Shown _, None -> ()
        | Shown model, Some Add -> ignore (opened model Opening)
        | Shown model, Some Clear -> Option.iter (fun (_, view, _) -> clear view) (current model)
        | Shown model, Some Close ->
            Option.iter
              (fun (key, view, link) ->
                (match link with Live _ | Joining _ -> finish view | Opening | Waiting _ | Ended _ | Broken -> dispose view);
                ignore (removed model key))
              (current model)
        | Shown model, Some Divide ->
            Option.iter
              (fun tab ->
                match tab with
                | Single left ->
                    let model, right = added model Opening in
                    ignore
                      (shown
                         { model with tabs = List.mapi (fun at tab -> if at = model.active then Split { left; right; focus = Right } else tab) model.tabs })
                | Split _ -> ())
              (List.nth_opt model.tabs model.active)
      in
      let picked index = match !state with Detached _ -> () | Shown model -> ignore (shown { model with active = index }) in
      let repainted () =
        match !state with Detached _ -> () | Shown model -> List.iter (fun (_, (view, _)) -> paint view (Terminal_colours.shown ())) model.panes
      in
      let attached model session =
        match List.find_opt (fun (_, (_, link)) -> id_of link = Some session) model.panes with
        | Some (key, _) -> shown { model with active = Option.value ~default:model.active (List.find_index (fun tab -> List.mem key (keys tab)) model.tabs) }
        | None -> opened model (Joining session)
      in
      {
        connected =
          (fun [@u] () ->
            match !state with
            | Shown _ -> ()
            | Detached { place; session } ->
                let kept = Option.bind (Js.Nullable.toOption (load (storage place))) Kept.of_string in
                let model =
                  List.fold_left
                    (fun model ids ->
                      match ids with
                      | [ only ] ->
                          let model, key = added model (Joining only) in
                          { model with tabs = model.tabs @ [ Single key ] }
                      | left :: right :: _ ->
                          let model, left = added model (Joining left) in
                          let model, right = added model (Joining right) in
                          { model with tabs = model.tabs @ [ Split { left; right; focus = Left } ] }
                      | [] -> model)
                    { view = create host pressed picked; following = Theme.follow repainted; place; panes = []; tabs = []; active = 0; next = 0 }
                    (Option.fold ~none:[] ~some:(fun (kept : Kept.t) -> kept.tabs) kept)
                in
                let model = { model with active = Option.fold ~none:0 ~some:(fun (kept : Kept.t) -> kept.active) kept } in
                ignore (match session with Some session -> attached model session | None -> shown model));
        disconnected =
          (fun [@u] () ->
            match !state with
            | Detached _ -> ()
            | Shown model ->
                List.iter (fun (_, (view, _)) -> dispose view) model.panes;
                destroy model.view;
                Theme.leave model.following;
                state := Detached { place = model.place; session = None });
        place =
          (fun [@u] json ->
            Option.iter
              (fun place ->
                match !state with
                | Detached waiting -> state := Detached { waiting with place }
                | Shown model -> ignore (shown { model with place }))
              (Js.Json.decodeString json));
        session =
          (fun [@u] json ->
            Option.iter
              (fun session ->
                match !state with
                | Detached waiting -> state := Detached { waiting with session = Some session }
                | Shown model -> ignore (attached model session))
              (Option.bind (Js.Json.decodeString json) (function "" -> None | session -> Some session)));
      })
