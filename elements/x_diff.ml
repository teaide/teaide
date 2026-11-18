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

external create : host -> view = "create"
[@@mel.module "@teaide/facades/merge"]

external show : view -> string -> string -> string -> string -> unit = "show"
[@@mel.module "@teaide/facades/merge"]

external destroy : view -> unit = "destroy" [@@mel.module "@teaide/facades/merge"]

(** Both sides of the change the element shows, and the file whose language colours them. *)
module Doc : sig
  type t = private { path : string; language : string; before : string; after : string }

  val of_json : Js.Json.t -> t option
  val equal : t -> t -> bool
end = struct
  type t = { path : string; language : string; before : string; after : string }

  let equal a b =
    String.equal a.path b.path && String.equal a.language b.language && String.equal a.before b.before
    && String.equal a.after b.after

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
                })
              (text "after")))
end

(** Whether the CodeMirror view exists; the last doc survives detaching. *)
type state =
  | Detached of Doc.t option
  | Attached of { view : view; doc : Doc.t option }

let () =
  define "x-diff" [| "doc" |] (fun host ->
      let state = ref (Detached None) in
      let shown view =
        Option.iter (fun ({ path; language; before; after } : Doc.t) -> show view path language before after)
      in
      {
        connected =
          (fun [@u] () ->
            match !state with
            | Attached _ -> ()
            | Detached doc ->
                let view = create host in
                shown view doc;
                state := Attached { view; doc });
        disconnected =
          (fun [@u] () ->
            match !state with
            | Detached _ -> ()
            | Attached { view; doc } ->
                destroy view;
                state := Detached doc);
        doc =
          (fun [@u] json ->
            let doc = Doc.of_json json in
            match !state with
            | Detached _ -> state := Detached doc
            | Attached { view; doc = before } ->
                if not (Option.equal Doc.equal before doc) then shown view doc;
                state := Attached { view; doc });
      })
