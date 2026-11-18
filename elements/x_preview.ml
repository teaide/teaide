type host
type view

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  page : (Js.Json.t -> unit[@u]);
}

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external create : host -> (string -> unit) -> (string -> unit) -> (int -> unit) -> view = "create"
[@@mel.module "@teaide/facades/preview"]

external frame : view -> string -> string -> unit = "frame" [@@mel.module "@teaide/facades/preview"]
external refuse : view -> string -> unit = "refuse" [@@mel.module "@teaide/facades/preview"]
external reload : view -> string -> unit = "reload" [@@mel.module "@teaide/facades/preview"]
external back : unit -> unit = "back" [@@mel.module "@teaide/facades/preview"]
external forward : unit -> unit = "forward" [@@mel.module "@teaide/facades/preview"]
external launch : string -> unit = "launch" [@@mel.module "@teaide/facades/preview"]

external allow : view -> [ `back | `forward | `reload | `launch ] -> [ `enabled | `disabled ] -> unit = "allow"
[@@mel.module "@teaide/facades/preview"]

external destroy : view -> unit = "destroy" [@@mel.module "@teaide/facades/preview"]
external origin : unit -> string = "origin" [@@mel.module "@teaide/facades/preview"]
external depth : unit -> int = "depth" [@@mel.module "@teaide/facades/preview"]

(** The page a widget asks for: its address as written and its title. *)
module Page : sig
  type t

  val of_json : Js.Json.t -> t option
  val url : t -> string
  val title : t -> string
  val moved : t -> t -> t option
end = struct
  type t = { url : string; title : string }

  let of_json json =
    Option.bind (Js.Json.decodeObject json) (fun fields ->
        let text name = Option.bind (Js.Dict.get fields name) Js.Json.decodeString in
        Option.bind (text "url") (fun url -> Option.map (fun title -> { url; title }) (text "title")))

  let url t = t.url
  let title t = t.title
  let moved before after = if before.url = after.url then None else Some after
end

(** An address the frame may show: http on localhost or 127.0.0.1 with a port, other than the IDE's own origin. *)
module Address : sig
  type t

  val of_string : string -> t option
  val to_string : t -> string
  val fresh : t -> float -> string
end = struct
  type t = string

  let of_string written =
    let trimmed = String.trim written in
    let text =
      if String.starts_with ~prefix:"localhost:" trimmed || String.starts_with ~prefix:"127.0.0.1:" trimmed then "http://" ^ trimmed
      else trimmed
    in
    List.find_map
      (fun host ->
        let prefix = "http://" ^ host ^ ":" in
        if String.starts_with ~prefix text then
          let rest = String.sub text (String.length prefix) (String.length text - String.length prefix) in
          let rec digits i = if i < String.length rest && rest.[i] >= '0' && rest.[i] <= '9' then digits (i + 1) else i in
          let count = digits 0 in
          let path = String.sub rest count (String.length rest - count) in
          match (int_of_string_opt (String.sub rest 0 count), path) with
          | Some port, _ when port < 1 || port > 65535 -> None
          | Some _, _ when String.sub text 0 (String.length prefix + count) = origin () -> None
          | Some _, "" -> Some (text ^ "/")
          | Some _, _ when String.contains "/?#" path.[0] -> Some text
          | Some _, _ | None, _ -> None
        else None)
      [ "localhost"; "127.0.0.1" ]

  let to_string t = t

  let fresh t stamp =
    let base, fragment =
      Option.fold ~none:(t, "") ~some:(fun at -> (String.sub t 0 at, String.sub t at (String.length t - at))) (String.index_opt t '#')
    in
    Printf.sprintf "%s%cteaide-reload=%.0f%s" base (if String.contains base '?' then '&' else '?') stamp fragment
end

(** How far the frame can go back and forward in the tab's history: entries it added, and the history length last seen. *)
module History : sig
  type t

  val fresh : int -> t
  val loaded : t -> int -> t
  val back : t -> t option
  val forward : t -> t option
end = struct
  type t = { behind : int; ahead : int; length : int }

  let fresh length = { behind = 0; ahead = 0; length }
  let loaded t length = if length > t.length then { behind = t.behind + length - t.length; ahead = 0; length } else { t with length }
  let back t = if t.behind > 0 then Some { t with behind = t.behind - 1; ahead = t.ahead + 1 } else None
  let forward t = if t.ahead > 0 then Some { t with behind = t.behind + 1; ahead = t.ahead - 1 } else None
end

(** A toolbar button the person pressed. *)
type command = Back | Forward | Reload | Launch

(** What the frame shows: nothing yet, a local page, or the refusal of an address that is not one. *)
type shown = Blank | Framed of Address.t | Refused of string

(** The toolbar and frame exist while the element is attached; the page survives detaching. *)
type state = Detached of Page.t option | Attached of { view : view; page : Page.t option; shown : shown; history : History.t }

let () =
  define "x-preview" [| "page" |] (fun host ->
      let state = ref (Detached None) in
      let settle view page shown history =
        let framed = match shown with Framed _ -> `enabled | Blank | Refused _ -> `disabled in
        allow view `back (Option.fold ~none:`disabled ~some:(fun _ -> `enabled) (History.back history));
        allow view `forward (Option.fold ~none:`disabled ~some:(fun _ -> `enabled) (History.forward history));
        allow view `reload framed;
        allow view `launch framed;
        state := Attached { view; page; shown; history }
      in
      let shown view title written =
        match Address.of_string written with
        | Some address ->
            frame view (Address.to_string address) title;
            Framed address
        | None ->
            refuse view written;
            Refused written
      in
      let pressed name =
        Option.iter
          (fun command ->
            match (!state, command) with
            | Detached _, _ -> ()
            | Attached { view; page; shown; history }, Back ->
                Option.iter
                  (fun history ->
                    back ();
                    settle view page shown history)
                  (History.back history)
            | Attached { view; page; shown; history }, Forward ->
                Option.iter
                  (fun history ->
                    forward ();
                    settle view page shown history)
                  (History.forward history)
            | Attached { view; shown = Framed address; _ }, Reload -> reload view (Address.fresh address (Js.Date.now ()))
            | Attached { shown = Framed address; _ }, Launch -> launch (Address.to_string address)
            | Attached { shown = Blank | Refused _; _ }, (Reload | Launch) -> ())
          (List.assoc_opt name [ ("back", Back); ("forward", Forward); ("reload", Reload); ("launch", Launch) ])
      in
      let entered written =
        match !state with
        | Detached _ -> ()
        | Attached { view; page; history; _ } ->
            settle view page (shown view (Option.fold ~none:"Preview" ~some:Page.title page) written) history
      in
      let loaded length =
        match !state with
        | Detached _ -> ()
        | Attached { view; page; shown; history } -> settle view page shown (History.loaded history length)
      in
      {
        connected =
          (fun [@u] () ->
            match !state with
            | Attached _ -> ()
            | Detached page ->
                let view = create host pressed entered loaded in
                settle view page
                  (Option.fold ~none:Blank ~some:(fun page -> shown view (Page.title page) (Page.url page)) page)
                  (History.fresh (depth ())));
        disconnected =
          (fun [@u] () ->
            match !state with
            | Detached _ -> ()
            | Attached { view; page; _ } ->
                destroy view;
                state := Detached page);
        page =
          (fun [@u] json ->
            Option.iter
              (fun page ->
                match !state with
                | Detached _ -> state := Detached (Some page)
                | Attached { view; page = before; shown = showing; history } ->
                    settle view (Some page)
                      (Option.fold ~none:showing
                         ~some:(fun page -> shown view (Page.title page) (Page.url page))
                         (Option.fold ~none:(Some page) ~some:(fun before -> Page.moved before page) before))
                      history)
              (Page.of_json json));
      })
