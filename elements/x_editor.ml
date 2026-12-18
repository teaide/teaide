type host
type editor

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  doc : (Js.Json.t -> unit[@u]);
  mode : (Js.Json.t -> unit[@u]);
  assist : (Js.Json.t -> unit[@u]);
  reveal : (Js.Json.t -> unit[@u]);
  edits : (Js.Json.t -> unit[@u]);
  base : (Js.Json.t -> unit[@u]);
  command : (Js.Json.t -> unit[@u]);
  debug : (Js.Json.t -> unit[@u]);
  blame : (Js.Json.t -> unit[@u]);
  diff : (Js.Json.t -> unit[@u]);
}

external define : string -> string array -> (host -> instance) -> unit = "define"
[@@mel.module "@teaide/facades/define"]

external emit : host -> string -> string -> unit = "emit" [@@mel.module "@teaide/facades/define"]

external create : host -> (string -> unit) -> (string -> unit) -> Document_save.t -> (string -> unit) -> editor = "create"
[@@mel.module "@teaide/facades/editor"]

external compare : editor -> host -> string -> string -> unit = "compare" [@@mel.module "@teaide/facades/diff"]
external uncompare : editor -> unit = "uncompare" [@@mel.module "@teaide/facades/diff"]

external show : editor -> string -> string -> string -> string -> unit = "show"
[@@mel.module "@teaide/facades/collab-editor"]

external release : editor -> unit = "release" [@@mel.module "@teaide/facades/collab-editor"]
external read : editor -> unit = "read" [@@mel.module "@teaide/facades/editor"]
external edit : editor -> unit = "edit" [@@mel.module "@teaide/facades/editor"]
external destroy : editor -> unit = "destroy" [@@mel.module "@teaide/facades/editor"]
external saved : editor -> unit = "saved" [@@mel.module "@teaide/facades/editor"]
external move : editor -> int -> int -> unit = "reveal" [@@mel.module "@teaide/facades/editor"]
external apply : editor -> Js.Json.t array -> unit = "apply" [@@mel.module "@teaide/facades/editor"]
external enable : editor -> host -> unit = "enable" [@@mel.module "@teaide/facades/assist"]
external disable : editor -> unit = "disable" [@@mel.module "@teaide/facades/assist"]
external run : editor -> string -> unit = "run" [@@mel.module "@teaide/facades/editor"]
external mark : editor -> Js.Json.t -> unit = "mark" [@@mel.module "@teaide/facades/debug"]
external blamed : editor -> string -> unit = "shown" [@@mel.module "@teaide/facades/git"]

(** The file the element shows, as the core sent it; an empty language means by the path. *)
module Doc : sig
  type t = private { path : string; text : string; version : string; language : string }

  val of_json : Js.Json.t -> t option
  val same : t -> t -> t option
end = struct
  type t = { path : string; text : string; version : string; language : string }

  let of_json json =
    Option.bind (Js.Json.decodeObject json) (fun fields ->
        let field name = Option.bind (Js.Dict.get fields name) Js.Json.decodeString in
        Option.bind (field "path") (fun path ->
            Option.bind (field "text") (fun text ->
                Option.map
                  (fun version -> { path; text; version; language = Option.value ~default:"" (field "language") })
                  (field "version"))))

  let same a b = if a.path = b.path && a.version = b.version then Some b else None
end

(** Whether the human may type into the file. *)
module Mode : sig
  type t = Reading | Editing

  val of_json : Js.Json.t -> t
end = struct
  type t = Reading | Editing

  let of_json json =
    match Js.Json.decodeString json with Some "edit" -> Editing | Some _ | None -> Reading
end

(** Whether a language server assists the editor: completion, hover, diagnostics and navigation. *)
module Assist : sig
  type t = Plain | Language

  val of_json : Js.Json.t -> t
end = struct
  type t = Plain | Language

  let of_json json =
    match Js.Json.decodeString json with Some "language" -> Language | Some _ | None -> Plain
end

(** Whether the editor shows who last changed the current line. *)
module Blame : sig
  type t = Hidden | Shown

  val of_json : Js.Json.t -> t
end = struct
  type t = Hidden | Shown

  let of_json json =
    match Js.Json.decodeString json with Some "on" -> Shown | Some _ | None -> Hidden
end

(** Whether the element compares the file with a committed or staged version, which one, and side by side or inline. *)
module Diff : sig
  type base = Head | Index
  type layout = Split | Inline
  type t = Plain | Against of base * layout

  val of_json : Js.Json.t -> t
end = struct
  type base = Head | Index
  type layout = Split | Inline
  type t = Plain | Against of base * layout

  let of_json json =
    Option.value ~default:Plain
      (Option.bind (Js.Json.decodeObject json) (fun fields ->
           let text name = Option.bind (Js.Dict.get fields name) Js.Json.decodeString in
           Option.map
             (fun base -> Against (base, match text "layout" with Some "inline" -> Inline | Some _ | None -> Split))
             (match text "against" with Some "head" -> Some Head | Some "index" -> Some Index | Some _ | None -> None)))
end

(** A request the shell makes once per stamp, so that asking for the same thing again does it again. *)
module Stamped : sig
  type 'a t

  val of_json : (Js.Json.t Js.Dict.t -> 'a option) -> Js.Json.t -> 'a t option
  val value : 'a t -> 'a
  val fresh : 'a t option -> 'a t -> 'a t option
end = struct
  type 'a t = { stamp : float; value : 'a }

  let of_json read json =
    Option.bind (Js.Json.decodeObject json) (fun fields ->
        Option.bind (Option.bind (Js.Dict.get fields "stamp") Js.Json.decodeNumber) (fun stamp ->
            Option.map (fun value -> { stamp; value }) (read fields)))

  let value t = t.value
  let fresh before after = Option.fold ~none:(Some after) ~some:(fun before -> if before.stamp = after.stamp then None else Some after) before
end

(** A line and a column, from 1, the column in characters. *)
type place = { line : int; column : int }

(** What the element should show, whether or not CodeMirror exists yet. *)
type shown = {
  file : Doc.t option;
  mode : Mode.t;
  assist : Assist.t;
  reveal : place Stamped.t option;
  edits : Js.Json.t array Stamped.t option;
  base : string option;
  command : string Stamped.t option;
  marks : Js.Json.t option;  (** The debugger's breakpoints and paused line in this file. *)
  blame : Blame.t;
  diff : Diff.t;
}

type state = Detached of shown | Attached of { editor : editor; shown : shown }

let () =
  define "x-editor" [| "doc"; "mode"; "assist"; "reveal"; "edits"; "base"; "command"; "debug"; "blame"; "diff" |] (fun host ->
      let state =
        ref
          (Detached
             {
               file = None;
               mode = Mode.Reading;
               assist = Assist.Plain;
               reveal = None;
               edits = None;
               base = None;
               command = None;
               marks = None;
               blame = Blame.Hidden;
               diff = Diff.Plain;
             })
      in
      let pending = ref None in
      let changed text =
        emit host "editor-changed" "";
        Option.iter Js.Global.clearTimeout !pending;
        pending :=
          Some
            (Js.Global.setTimeout
               ~f:(fun () ->
                 pending := None;
                 emit host "editor-input" text)
               400)
      in
      let apply_mode editor (mode : Mode.t) = match mode with Reading -> read editor | Editing -> edit editor in
      let apply_blame editor (blame : Blame.t) = blamed editor (match blame with Shown -> "on" | Hidden -> "off") in
      let apply_assist editor shown =
        match shown.assist with
        | Assist.Plain -> disable editor
        | Language ->
            enable editor host;
            Option.iter (mark editor) shown.marks;
            apply_blame editor shown.blame
      in
      let apply_diff editor (diff : Diff.t) =
        match diff with
        | Plain -> uncompare editor
        | Against (base, layout) ->
            compare editor host (match base with Head -> "head" | Index -> "index") (match layout with Split -> "split" | Inline -> "inline")
      in
      let apply_file editor =
        Option.iter (fun ({ path; text; version; language } : Doc.t) -> show editor path text version language)
      in
      let apply_reveal editor = Option.iter (fun reveal -> move editor (Stamped.value reveal).line (Stamped.value reveal).column) in
      let updated change =
        match !state with
        | Detached shown -> state := Detached (change shown)
        | Attached { editor; shown } -> state := Attached { editor; shown = change shown }
      in
      let attached act = match !state with Detached _ -> () | Attached { editor; shown } -> act editor shown in
      let number fields name = Option.map int_of_float (Option.bind (Js.Dict.get fields name) Js.Json.decodeNumber) in
      {
        connected =
          (fun [@u] () ->
            match !state with
            | Attached _ -> ()
            | Detached shown ->
                let editor =
                  create host
                    (fun text -> emit host "editor-save" text)
                    changed
                    (Document_save.create (fun dirty -> emit host "editor-dirty" dirty))
                    (fun line -> emit host "editor-cursor" line)
                in
                apply_file editor shown.file;
                apply_diff editor shown.diff;
                apply_mode editor shown.mode;
                apply_assist editor shown;
                apply_reveal editor shown.reveal;
                state := Attached { editor; shown });
        disconnected =
          (fun [@u] () ->
            match !state with
            | Detached _ -> ()
            | Attached { editor; shown } ->
                release editor;
                destroy editor;
                state := Detached shown);
        doc =
          (fun [@u] json ->
            let file = Doc.of_json json in
            attached (fun editor shown ->
                if Option.is_none (Option.bind shown.file (fun before -> Option.bind file (Doc.same before))) then begin
                  apply_file editor file;
                  apply_diff editor shown.diff
                end);
            updated (fun shown -> { shown with file }));
        mode =
          (fun [@u] json ->
            let mode = Mode.of_json json in
            attached (fun editor shown ->
                match (shown.mode, mode) with
                | Reading, Editing | Editing, Reading -> apply_mode editor mode
                | Reading, Reading | Editing, Editing -> ());
            updated (fun shown -> { shown with mode }));
        assist =
          (fun [@u] json ->
            let assist = Assist.of_json json in
            attached (fun editor shown ->
                match (shown.assist, assist) with
                | Plain, Language | Language, Plain -> apply_assist editor { shown with assist }
                | Plain, Plain | Language, Language -> ());
            updated (fun shown -> { shown with assist }));
        reveal =
          (fun [@u] json ->
            Option.iter
              (fun reveal ->
                attached (fun editor shown -> apply_reveal editor (Stamped.fresh shown.reveal reveal));
                updated (fun shown -> { shown with reveal = Some reveal }))
              (Stamped.of_json
                 (fun fields -> Option.bind (number fields "line") (fun line -> Option.map (fun column -> { line; column }) (number fields "column")))
                 json));
        edits =
          (fun [@u] json ->
            Option.iter
              (fun edits ->
                attached (fun editor shown -> Option.iter (fun edits -> apply editor (Stamped.value edits)) (Stamped.fresh shown.edits edits));
                updated (fun shown -> { shown with edits = Some edits }))
              (Stamped.of_json (fun fields -> Option.bind (Js.Dict.get fields "edits") Js.Json.decodeArray) json));
        base =
          (fun [@u] json ->
            let base = Js.Json.decodeString json in
            attached (fun editor shown ->
                match (shown.base, base) with
                | Some before, Some after when before <> after -> saved editor
                | Some _, Some _ | None, _ | Some _, None -> ());
            updated (fun shown -> { shown with base }));
        command =
          (fun [@u] json ->
            Option.iter
              (fun command ->
                attached (fun editor shown -> Option.iter (fun command -> run editor (Stamped.value command)) (Stamped.fresh shown.command command));
                updated (fun shown -> { shown with command = Some command }))
              (Stamped.of_json (fun fields -> Option.bind (Js.Dict.get fields "name") Js.Json.decodeString) json));
        debug =
          (fun [@u] json ->
            attached (fun editor _ -> mark editor json);
            updated (fun shown -> { shown with marks = Some json }));
        blame =
          (fun [@u] json ->
            let blame = Blame.of_json json in
            attached (fun editor _ -> apply_blame editor blame);
            updated (fun shown -> { shown with blame }));
        diff =
          (fun [@u] json ->
            let diff = Diff.of_json json in
            attached (fun editor shown -> if shown.diff <> diff then apply_diff editor diff);
            updated (fun shown -> { shown with diff }));
      })
