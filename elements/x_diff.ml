type host
type view

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  doc : (Js.Json.t -> unit[@u]);
}

external define : string -> string array -> (host -> instance) -> unit
  = "define"
[@@mel.module "@teaide/facades/define"]

external create : host -> string -> view = "create"
[@@mel.module "@teaide/facades/merge"]

external show : view -> string -> string -> string -> string -> unit = "show"
[@@mel.module "@teaide/facades/merge"]

external destroy : view -> unit = "destroy" [@@mel.module "@teaide/facades/merge"]

(** Both sides of the change the element shows, the file whose language colours them, and whether they stand side by
    side or in one column (always one when a side is empty: an added or a deleted file). *)
module Doc : sig
  type layout = Split | Unified
  type t = private { path : string; language : string; before : string; after : string; layout : layout }

  val of_json : Js.Json.t -> t option
  val equal : t -> t -> bool
  val layout_name : layout -> string
end = struct
  type layout = Split | Unified
  type t = { path : string; language : string; before : string; after : string; layout : layout }

  let equal a b =
    String.equal a.path b.path && String.equal a.language b.language && String.equal a.before b.before
    && String.equal a.after b.after && a.layout = b.layout

  let layout_name = function Split -> "split" | Unified -> "unified"

  let of_json json =
    Option.bind (Js.Json.decodeObject json) (fun fields ->
        let text name =
          Option.bind (Js.Dict.get fields name) Js.Json.decodeString
        in
        Option.bind (text "before") (fun before ->
            Option.map
              (fun after ->
                {
                  path = Option.value ~default:"" (text "path");
                  language = Option.value ~default:"" (text "language");
                  before;
                  after;
                  layout =
                    (match (before, after, text "layout") with
                    | "", _, _ | _, "", _ | _, _, Some "unified" -> Unified
                    | _, _, (Some _ | None) -> Split);
                })
              (text "after")))
end

(** Whether the CodeMirror view exists, in which layout; the last doc survives detaching. *)
type state =
  | Detached of Doc.t option
  | Attached of { view : view; layout : Doc.layout; doc : Doc.t option }

let () =
  define "x-diff" [| "doc" |] (fun host ->
      let state = ref (Detached None) in
      let shown view =
        Option.iter (fun ({ path; language; before; after; _ } : Doc.t) -> show view path language before after)
      in
      let layout_of = Option.fold ~none:Doc.Split ~some:(fun (doc : Doc.t) -> doc.layout) in
      let attached doc =
        let layout = layout_of doc in
        let view = create host (Doc.layout_name layout) in
        shown view doc;
        state := Attached { view; layout; doc }
      in
      {
        connected =
          (fun [@u] () ->
            match !state with
            | Attached _ -> ()
            | Detached doc -> attached doc);
        disconnected =
          (fun [@u] () ->
            match !state with
            | Detached _ -> ()
            | Attached { view; doc; _ } ->
                destroy view;
                state := Detached doc);
        doc =
          (fun [@u] json ->
            let doc = Doc.of_json json in
            match !state with
            | Detached _ -> state := Detached doc
            | Attached { view; layout; _ } when layout <> layout_of doc ->
                destroy view;
                attached doc
            | Attached { view; layout; doc = before } ->
                if not (Option.equal Doc.equal before doc) then shown view doc;
                state := Attached { view; layout; doc });
      })
