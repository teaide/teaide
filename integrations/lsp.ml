open Jsonkit.Primitives

(** Where a language's server is in its life. *)
type state = Idle | Running of Lsp_session.t | Broken of Lsp_session.error

(** Why an lsp call failed. *)
type error =
  | Unsupported of { server : string; meth : string }  (** The server lacks the capability for this method. *)
  | No_file of string  (** No file at the path, and no text was given. *)
  | No_server_fits  (** No language server fits the project yet. *)
  | Every_server_failed of
      [ `Tool of Tool.failure | `Files of Files.error | `Language of Lsp_language.error | `Session of Lsp_session.error | `Lsp of error ] list

(** A file as its language server holds it after a tool touched it. *)
type opened = { session : Lsp_session.t; uri : string; document : Lsp_text.t }

(** How to read the text a tool is given. *)
type reading = Review [@name "review"] [@@deriving of_json, jsonschema] [@@compact_variants]

(** A file, and the text an editor holds of it. *)
type file = {
  path : string; [@description "Path from the project root"]
  text : string option; [@option] [@description "The file's current unsaved text; without it the file on disk is read"]
  revision : Derived.Number.t option; [@option] [@description "The editor's stamp for that text; an older stamp never replaces a newer text"]
}
[@@deriving of_json, jsonschema]

(** A place in a file. *)
type point = {
  path : string; [@description "Path from the project root"]
  line : Derived.Number.t; [@description "Line, from 1"]
  column : Derived.Number.t; [@description "Column in characters, from 1"]
  text : string option; [@option] [@description "The file's current unsaved text; without it the file on disk is read"]
  revision : Derived.Number.t option; [@option] [@description "The editor's stamp for that text; an older stamp never replaces a newer text"]
  reading : reading option;
      [@option] [@description "review: the text is a change under review; it answers this call, and an editor holding the file keeps it"]
}
[@@deriving of_json, jsonschema]

(** Lines of a file. *)
type lines = {
  path : string; [@description "Path from the project root"]
  text : string option; [@option] [@description "The file's current unsaved text; without it the file on disk is read"]
  revision : Derived.Number.t option; [@option] [@description "The editor's stamp for that text; an older stamp never replaces a newer text"]
  from_line : Derived.Number.t option; [@key "fromLine"] [@option] [@description "First line to cover, from 1; the whole file by default"]
  to_line : Derived.Number.t option; [@key "toLine"] [@option] [@description "Last line to cover"]
}
[@@deriving of_json, jsonschema]

(** Which calls of a function. *)
type calls_way = Incoming [@name "incoming"] | Outgoing [@name "outgoing"] [@@deriving of_json, jsonschema] [@@compact_variants]

type calling = {
  path : string; [@description "Path from the project root"]
  line : Derived.Number.t; [@description "Line, from 1"]
  column : Derived.Number.t; [@description "Column in characters, from 1"]
  direction : calls_way option; [@option] [@description "incoming or outgoing"]
  text : string option; [@option] [@description "The file's current unsaved text; without it the file on disk is read"]
  revision : Derived.Number.t option; [@option] [@description "The editor's stamp for that text; an older stamp never replaces a newer text"]
}
[@@deriving of_json, jsonschema]

(** Which types around a type. *)
type types_way = Supertypes [@name "supertypes"] | Subtypes [@name "subtypes"] [@@deriving of_json, jsonschema] [@@compact_variants]

type typing = {
  path : string; [@description "Path from the project root"]
  line : Derived.Number.t; [@description "Line, from 1"]
  column : Derived.Number.t; [@description "Column in characters, from 1"]
  direction : types_way option; [@option] [@description "supertypes or subtypes"]
  text : string option; [@option] [@description "The file's current unsaved text; without it the file on disk is read"]
  revision : Derived.Number.t option; [@option] [@description "The editor's stamp for that text; an older stamp never replaces a newer text"]
}
[@@deriving of_json, jsonschema]

(** A name to give what stands at a place. *)
type renaming = {
  path : string; [@description "Path from the project root"]
  line : Derived.Number.t; [@description "Line, from 1"]
  column : Derived.Number.t; [@description "Column in characters, from 1"]
  new_name : string; [@key "newName"] [@description "The new name"]
  text : string option; [@option] [@description "The file's current unsaved text; without it the file on disk is read"]
  revision : Derived.Number.t option; [@option] [@description "The editor's stamp for that text; an older stamp never replaces a newer text"]
}
[@@deriving of_json, jsonschema]

type paths = { paths : Derived.Texts.t [@description "Paths from the project root, at most 100"] } [@@deriving of_json, jsonschema]
type query = { query : string [@description "Part of the name"] } [@@deriving of_json, jsonschema]
type located = { path : string [@description "Path from the project root"] } [@@deriving of_json, jsonschema]

(** An editor's buffer to hand over. *)
type synced = {
  path : string; [@description "Path from the project root"]
  text : string; [@description "The file's current unsaved text"]
  revision : Derived.Number.t option; [@option] [@description "The editor's stamp for that text; an older stamp never replaces a newer text"]
}
[@@deriving of_json, jsonschema]

(** A buffer an editor let go. *)
type released = {
  path : string; [@description "Path from the project root"]
  revision : Derived.Number.t; [@description "The stamp when the editor let go; a buffer stamped later stays"]
}
[@@deriving of_json, jsonschema]

(** A stretch of a file as editors show it, from 1. *)
type span = { line : int; column : int; end_line : int; [@key "endLine"] end_column : int [@key "endColumn"] } [@@deriving to_json]

(** How bad a problem is. *)
type severity = Severe [@name "error"] | Warned [@name "warning"] | Informed [@name "info"] | Hinted [@name "hint"]
[@@deriving to_json] [@@compact_variants]

type problem = {
  line : int;
  column : int;
  end_line : int; [@key "endLine"]
  end_column : int; [@key "endColumn"]
  severity : severity;
  message : string;
  source : string;
}
[@@deriving to_json]

(** Whether the problems are the server's answer for this text. *)
type freshness = Fresh [@name "fresh"] | Pending [@name "pending"] [@@deriving to_json] [@@compact_variants]

type problems = { state : freshness; diagnostics : problem list } [@@deriving to_json]
type hovered = { contents : string; range : span option [@option] [@drop_default] } [@@deriving to_json]

(** Whether a list of completions holds all there are. *)
type completeness = Incomplete [@name "incomplete"] | Complete [@name "complete"] [@@deriving to_json] [@@compact_variants]

type suggestion = { label : string; kind : string; detail : string; insert_text : string [@key "insertText"] } [@@deriving to_json]
type suggestions = { list : completeness; items : suggestion list } [@@deriving to_json]
type signed = { label : string; documentation : string; active_parameter : int option [@key "activeParameter"] } [@@deriving to_json]
type signatures = { signatures : signed list } [@@deriving to_json]

(** A place a location answer names, with its line's text and the stretch it was asked from. *)
type place = { path : string; line : int; column : int; text : string; origin : span option [@option] [@drop_default] } [@@deriving to_json]

type places = { locations : place list } [@@deriving to_json]

(** A definition in a file's outline, nested [depth] deep. *)
type outline = {
  name : string;
  kind : string;
  detail : string;
  line : int;
  column : int;
  end_line : int; [@key "endLine"]
  end_column : int; [@key "endColumn"]
  depth : int;
}
[@@deriving to_json]

type outlined = { symbols : outline list } [@@deriving to_json]

(** A file's symbols, or why none were read. *)
type file_symbols = {
  path : string;
  skipped : string option; [@option] [@drop_default]
  server : string option; [@option] [@drop_default]
  symbols : outline list option; [@option] [@drop_default]
}
[@@deriving to_json]

type files = { files : file_symbols list } [@@deriving to_json]
type found = { name : string; kind : string; path : string; line : int; column : int } [@@deriving to_json]
type founds = { symbols : found list } [@@deriving to_json]

(** A replacement in a file. *)
type edit = { path : string; line : int; column : int; end_line : int; [@key "endLine"] end_column : int; [@key "endColumn"] new_text : string [@key "newText"] }
[@@deriving to_json]

type edits = { edits : edit list } [@@deriving to_json]
type formatted = { text : string } [@@deriving to_json]
type action = { title : string; kind : string; edits : edit list } [@@deriving to_json]
type actions = { actions : action list } [@@deriving to_json]

(** How a symbol is used where it occurs. *)
type use = Reading [@name "read"] | Writing [@name "write"] | Plain [@name "text"] [@@deriving to_json] [@@compact_variants]

type highlighted = { line : int; column : int; end_line : int; [@key "endLine"] end_column : int; [@key "endColumn"] kind : use } [@@deriving to_json]
type highlights = { highlights : highlighted list } [@@deriving to_json]

(** What an inlay hint shows. *)
type hint_kind = Typed [@name "type"] | Parameter [@name "parameter"] | Other [@name "other"] [@@deriving to_json] [@@compact_variants]

type hint = { line : int; column : int; label : string; kind : hint_kind } [@@deriving to_json]
type hints = { hints : hint list } [@@deriving to_json]

type token = { line : int; column : int; end_column : int; [@key "endColumn"] type_ : string; [@key "type"] modifiers : string list } [@@deriving to_json]
type tokens = { tokens : token list } [@@deriving to_json]

(** A function or a type in a hierarchy, where it is defined. *)
type described = { name : string; kind : string; detail : string; path : string; line : int; column : int } [@@deriving to_json]

type spot = { line : int; column : int } [@@deriving to_json]

(** A call: the other function, and where the calls are. *)
type call = { name : string; kind : string; detail : string; path : string; line : int; column : int; at : spot list } [@@deriving to_json]

type calls = { item : described option; calls : call list } [@@deriving to_json]
type types = { item : described option; types : described list } [@@deriving to_json]

(** Whether a file is there. *)
type existence = Exists [@name "exists"] | Absent [@name "missing"] [@@deriving to_json] [@@compact_variants]

type counterpart = { path : string; state : existence } [@@deriving to_json]
type counterparts = { paths : counterpart list } [@@deriving to_json]
type enclosed = { type_ : string; [@key "type"] line : int; column : int; end_line : int; [@key "endLine"] end_column : int [@key "endColumn"] } [@@deriving to_json]
type enclosings = { enclosings : enclosed list } [@@deriving to_json]
type held = { path : string } [@@deriving to_json]

(** How long a method's answers took. *)
type timing = { meth : string; [@key "method"] count : int; median_ms : int; [@key "medianMs"] p95_ms : int; [@key "p95Ms"] last_ms : int [@key "lastMs"] }
[@@deriving to_json]

(** Where a language's server is. *)
type phase = Serving [@name "running"] | Halted [@name "stopped"] | Uninstalled [@name "missing"] | Waiting [@name "idle"]
[@@deriving to_json] [@@compact_variants]

type server = {
  language : string;
  command : string;
  path : string;
  state : phase;
  server : string option option; [@option] [@drop_default]
  reason : Derived.Foreign.t option; [@option] [@drop_default]
  tried : string list option; [@option] [@drop_default]
  needs : string option; [@option] [@drop_default]
  install : string option; [@option] [@drop_default]
  latency : timing list option; [@option] [@drop_default]
}
[@@deriving to_json]

type toolchain = {
  source : Toolchain.source option; [@option] [@drop_default]
  prefix : string option option; [@option] [@drop_default]
  problem : Derived.Foreign.t option; [@option] [@drop_default]
}
[@@deriving to_json]

type status = { servers : server list; toolchain : toolchain } [@@deriving to_json]

(** A method a server cannot do. *)
type unsupported = { server : string; meth : string [@key "method"] } [@@deriving to_json]

let ask (session : Lsp_session.t) provider meth params =
  match Option.value ~default:Lsp_json.Withheld provider with
  | Withheld -> Error (`Lsp (Unsupported { server = session.name; meth }))
  | Offered -> Lsp_session.request session meth params

let spanned text (range : Lsp_json.range) =
  let start = Lsp_text.place text range.start and finish = Lsp_text.place text range.end_ in
  { line = start.line; column = start.column; end_line = finish.line; end_column = finish.column }

let named names kind = Option.fold ~none:"" ~some:(fun kind -> if kind >= 1 && kind <= Array.length names then names.(kind - 1) else "") kind

let symbol_kinds =
  [|
    "file"; "module"; "namespace"; "package"; "class"; "method"; "property"; "field"; "constructor"; "enum"; "interface"; "function";
    "variable"; "constant"; "string"; "number"; "boolean"; "array"; "object"; "key"; "null"; "enumMember"; "struct"; "event";
    "operator"; "typeParameter";
  |]

let lsp () =
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  let root = Sys.getcwd () in
  let states = List.map (fun language -> (language, ref Idle)) Lsp_language.all in
  at_exit (fun () ->
      List.iter (fun (_, state) -> match !state with Running session -> Lsp_session.stop session | Idle | Broken _ -> ()) states);
  let guards = List.map (fun language -> (language, Mutex.create ())) Lsp_language.all in
  let session language =
    Mutex.protect (List.assoc language guards) @@ fun () ->
    let state = List.assoc language states in
    let launch () =
      match Lsp_language.command ~root language with
      | Lsp_language.Absent { absence; _ } -> Error (`Language (Lsp_language.Unavailable { language; absence }))
      | Lsp_language.Found invocation -> (
          match Lsp_session.start ~root ~name:(Lsp_language.name language) ~options:(Lsp_language.options language) ~settings:(Lsp_language.settings language) invocation with
          | Ok started ->
              state := Running started;
              Ok started
          | Error (`Session error) ->
              state := Broken error;
              Error (`Session error))
    in
    match !state with
    | Running running -> (
        match Lsp_session.health running with
        | Lsp_session.Alive -> Ok running
        | Lsp_session.Down _ ->
            Lsp_session.stop running;
            launch ())
    | Idle | Broken _ -> launch ()
  in
  let shown uri =
    let prefix = root ^ "/" in
    Option.fold ~none:uri
      ~some:(fun path ->
        if String.starts_with ~prefix path then String.sub path (String.length prefix) (String.length path - String.length prefix) else path)
      (Lsp_uri.to_path uri)
  in
  let reader session =
    let cache = Hashtbl.create 8 in
    fun uri ->
      match Hashtbl.find_opt cache uri with
      | Some text -> text
      | None ->
          let text =
            match Lsp_session.text session uri with
            | Some text -> text
            | None ->
                Lsp_text.of_string
                  (Option.fold ~none:""
                     ~some:(fun path -> try In_channel.with_open_bin path In_channel.input_all with Sys_error _ -> "")
                     (Lsp_uri.to_path uri))
          in
          Hashtbl.add cache uri text;
          text
  in
  let toolchain = Toolchain.detect root in
  let located path =
    Result.fold (Files.inside path)
      ~ok:(fun inside -> Ok (Filename.concat root inside))
      ~error:(fun refused -> Option.to_result ~none:refused (Option.bind (Result.to_option toolchain) (fun found -> Toolchain.holds found path)))
  in
  let touch ?reading ?revision ?text path =
    Result.bind (located path) (fun file ->
        Result.bind (Lsp_language.of_path path) (fun (language, id) ->
            Result.bind
              (Option.fold
                 ~none:(match In_channel.with_open_bin file In_channel.input_all with exception Sys_error _ -> Error (`Lsp (No_file path)) | text -> Ok text)
                 ~some:Result.ok text)
              (fun text ->
                Result.bind (session language) (fun session ->
                    let uri = Lsp_uri.of_path file in
                    Result.map
                      (fun document -> { session; uri; document })
                      (Lsp_session.sync session ~uri ~language:id
                         ~revision:
                           (match reading with
                           | Some Review -> Lsp_document.Reviewing
                           | None -> Option.fold ~none:Lsp_document.Unstamped ~some:(fun (Derived.Number.Number stamp) -> Lsp_document.Stamped stamp) revision)
                         text)))))
  in
  let identified opened = { Lsp_json.uri = opened.uri } in
  let pointed ?reading ?revision ?text path (Derived.Number.Number line) (Derived.Number.Number column) =
    Result.map
      (fun opened ->
        let place = { Lsp_text.line; column } in
        (opened, place, Lsp_text.position opened.document place))
      (touch ?reading ?revision ?text path)
  in
  let read reader ~empty reply = Result.value ~default:empty (Derived.Foreign.read reader reply) in
  let locations opened reply =
    let read_text = reader opened.session in
    let (Lsp_json.Many links) = read (Lsp_json.many_of_json Lsp_json.location_of_json) ~empty:(Lsp_json.Many []) reply in
    {
      locations =
        List.map
          (fun ({ uri; range; target_uri; target_selection_range; origin_selection_range } : Lsp_json.location) ->
            let uri = Option.value ~default:"" (match target_uri with Some _ -> target_uri | None -> uri) in
            let range = Option.value ~default:Lsp_json.nowhere (match target_selection_range with Some _ -> target_selection_range | None -> range) in
            let start = Lsp_text.place (read_text uri) range.start in
            {
              path = shown uri;
              line = start.line;
              column = start.column;
              text = Lsp_text.line (read_text uri) start.line;
              origin = Option.map (spanned opened.document) origin_selection_range;
            })
          links;
    }
  in
  let flattened read_text (edit : Lsp_json.workspace_edit option) =
    let changed =
      Option.fold ~none:[]
        ~some:(fun ({ changes; document_changes } : Lsp_json.workspace_edit) ->
          Option.fold ~none:[] ~some:(fun (Derived.Keyed.Keyed changes) -> List.map (fun (uri, Derived.Sifted.Sifted edits) -> (uri, edits)) changes) changes
          @ Option.fold ~none:[]
              ~some:(fun (Derived.Sifted.Sifted changes) ->
                List.filter_map
                  (fun ({ text_document; edits = Sifted edits } : Lsp_json.document_change) ->
                    Option.map (fun ({ uri } : Lsp_json.identifier) -> (uri, edits)) text_document)
                  changes)
              document_changes)
        edit
    in
    List.concat_map
      (fun (uri, edits) ->
        List.map
          (fun ({ range; new_text } : Lsp_json.text_edit) ->
            let ({ line; column; end_line; end_column } : span) = spanned (read_text uri) range in
            ({ path = shown uri; line; column; end_line; end_column; new_text = Option.value ~default:"" new_text } : edit))
          edits)
      changed
  in
  let spanning opened from_line to_line =
    let lines = Array.length opened.document.Lsp_text.starts in
    let first = max 1 (Derived.Number.value ~default:1 from_line) and last = min lines (Derived.Number.value ~default:lines to_line) in
    {
      Lsp_json.start = Lsp_text.position opened.document { line = first; column = 1 };
      end_ = Lsp_text.position opened.document { line = last; column = String.length (Lsp_text.line opened.document last) + 1 };
    }
  in
  let blank : Lsp_json.hierarchy_item = { name = None; kind = None; detail = None; uri = None; range = Lsp_json.nowhere; selection_range = None } in
  let described read_text ({ name; kind; detail; uri; range; selection_range } : Lsp_json.hierarchy_item) : described =
    let uri = Option.value ~default:"" uri in
    let start = Lsp_text.place (read_text uri) (Option.value ~default:range selection_range).start in
    {
      name = Option.value ~default:"" name;
      kind = named symbol_kinds kind;
      detail = Option.value ~default:"" detail;
      path = shown uri;
      line = start.line;
      column = start.column;
    }
  in
  let outlined document reply =
    let rec flatten depth ({ name; kind; detail; range; selection_range; location; children = Sifted children } : Lsp_json.symbol) =
      let name = Option.value ~default:"" name in
      if String.starts_with ~prefix:"__ppx" name then []
      else
        let whole = Option.fold ~none:Lsp_json.nowhere ~some:(fun ({ range; _ } : Lsp_json.located) -> range) location in
        let start = Lsp_text.place document (Option.value ~default:whole selection_range).start in
        let finish = Lsp_text.place document (Option.value ~default:whole range).end_ in
        {
          name;
          kind = named symbol_kinds kind;
          detail = Option.value ~default:"" detail;
          line = start.line;
          column = start.column;
          end_line = finish.line;
          end_column = finish.column;
          depth;
        }
        :: List.concat_map (flatten (depth + 1)) children
    in
    let (Lsp_json.Many symbols) = read (Lsp_json.many_of_json Lsp_json.symbol_of_json) ~empty:(Lsp_json.Many []) reply in
    List.concat_map (flatten 0) symbols
  in
  let rec failure = function
    | (`Tool _ | `Files _) as wrong -> Files.failure wrong
    | `Language error -> Lsp_language.failure error
    | `Session error -> Lsp_session.failure error
    | `Lsp (Unsupported { server; meth }) ->
        { Tool.code = "unsupported"; id = Tool.Described (unsupported_to_json { server; meth }); text = Printf.sprintf "The %s language server cannot do %s" server meth }
    | `Lsp (No_file path) -> { Tool.code = "no_file"; id = Tool.Named path; text = "No file " ^ path }
    | `Lsp No_server_fits -> { Tool.code = "no_server_fits"; id = Tool.Nothing; text = "No language server fits the project yet: open a file first" }
    | `Lsp (Every_server_failed errors) ->
        let failures = List.map failure errors in
        {
          Tool.code = "every_server_failed";
          id = Tool.Described (list_to_json Tool.coded failures);
          text = String.concat "; " (List.map (fun (failed : Tool.failure) -> failed.text) failures);
        }
  in
  let extended opened =
    Option.bind opened.session.capabilities.experimental (fun given ->
        Option.bind (Result.to_option (Derived.Foreign.read Lsp_json.experimental_of_json given)) (fun ({ ocamllsp } : Lsp_json.experimental) -> ocamllsp))
  in
  let at_point = { Derived.schema = point_jsonschema; of_json = point_of_json } in
  let locating ~name ~about provider meth =
    Tool.typed ~name ~about Reads at_point places_to_json (fun ({ path; line; column; text; revision; reading } : point) ->
        Result.map_error failure
          (Result.bind (pointed ?reading ?revision ?text path line column) (fun (opened, _, position) ->
               Result.map (locations opened)
                 (ask opened.session (provider opened.session.capabilities) meth (Lsp_json.pointed_to_json { text_document = identified opened; position })))))
  in
  [
    Tool.typed ~name:"lsp_diagnostics"
      ~about:
        "The language server's errors and warnings for a file; state is pending, with the last ones it published, while it has not \
         answered for this text yet."
      Reads { schema = file_jsonschema; of_json = file_of_json } problems_to_json (fun ({ path; text; revision } : file) ->
        Result.map_error failure
          (Result.map
             (fun opened ->
               let state, found =
                 match Lsp_session.diagnostics opened.session opened.uri ~seconds:3. with Current found -> (Fresh, found) | Earlier found -> (Pending, found)
               in
               {
                 state;
                 diagnostics =
                   List.filter_map
                     (fun diagnostic ->
                       Result.to_option
                         (Result.map
                            (fun ({ range; severity; message; source } : Lsp_json.diagnostic) ->
                              let ({ line; column; end_line; end_column } : span) = spanned opened.document range in
                              ({
                                 line;
                                 column;
                                 end_line;
                                 end_column;
                                 severity = (match severity with Some 2 -> Warned | Some 3 -> Informed | Some 4 -> Hinted | Some _ | None -> Severe);
                                 message = Option.value ~default:"" message;
                                 source = Option.value ~default:"" source;
                               }
                                : problem))
                            (Derived.Foreign.read Lsp_json.diagnostic_of_json diagnostic)))
                     found;
               })
             (touch ?revision ?text path)));
    Tool.typed ~name:"lsp_hover" ~about:"The type and documentation of what stands at the position." Reads at_point hovered_to_json
      (fun ({ path; line; column; text; revision; reading } : point) ->
        Result.map_error failure
          (Result.bind (pointed ?reading ?revision ?text path line column) (fun (opened, _, position) ->
               Result.map
                 (fun reply ->
                   let ({ contents = Markup contents; range } : Lsp_json.hover) =
                     read Lsp_json.hover_of_json ~empty:{ contents = Lsp_json.unmarked; range = None } reply
                   in
                   { contents = String.trim contents; range = Option.map (spanned opened.document) range })
                 (ask opened.session opened.session.capabilities.hover "textDocument/hover"
                    (Lsp_json.pointed_to_json { text_document = identified opened; position })))));
    Tool.typed ~name:"lsp_completion"
      ~about:"Completions at the position, at most 100; list is incomplete when more matched or the server wants to be asked again as you type." Reads
      at_point suggestions_to_json (fun ({ path; line; column; text; revision; reading } : point) ->
        Result.map_error failure
          (Result.bind (pointed ?reading ?revision ?text path line column) (fun (opened, place, position) ->
               Result.map
                 (fun reply ->
                   let kinds =
                     [|
                       "text"; "method"; "function"; "constructor"; "field"; "variable"; "class"; "interface"; "module"; "property"; "unit";
                       "value"; "enum"; "keyword"; "snippet"; "color"; "file"; "reference"; "folder"; "enumMember"; "constant"; "struct";
                       "event"; "operator"; "typeParameter";
                     |]
                   in
                   let before = Lsp_text.before opened.document place in
                   let rec back i =
                     if i = 0 then 0
                     else match before.[i - 1] with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '\'' | '$' | '\128' .. '\255' -> back (i - 1) | _ -> i
                   in
                   let start = back (String.length before) in
                   let prefix = String.lowercase_ascii (String.sub before start (String.length before - start)) in
                   let label (item : Lsp_json.completion) = Option.value ~default:"" item.label in
                   let keyed given (item : Lsp_json.completion) = Option.value ~default:(label item) given in
                   let inserted (item : Lsp_json.completion) =
                     Option.fold ~none:(keyed item.insert_text item)
                       ~some:(fun ((edit : Lsp_json.completion_edit), (range : Lsp_json.range)) ->
                         let text = Option.value ~default:"" edit.new_text in
                         let from = Lsp_text.place opened.document range.start in
                         let reach = String.length (Lsp_text.before opened.document from) in
                         if from.line <> place.line || reach > String.length before then text
                         else if reach > start then String.sub before start (reach - start) ^ text
                         else
                           let extra = String.sub before reach (start - reach) in
                           if String.starts_with ~prefix:extra text then String.sub text (String.length extra) (String.length text - String.length extra) else text)
                       (Option.bind item.text_edit (fun (edit : Lsp_json.completion_edit) ->
                            Option.map (fun range -> (edit, range)) (match edit.range with Some _ -> edit.range | None -> edit.insert)))
                   in
                   let (Completed { incomplete; items }) = read Lsp_json.completed_of_json ~empty:(Completed { incomplete = None; items = [] }) reply in
                   let items =
                     List.stable_sort
                       (fun (a : Lsp_json.completion) (b : Lsp_json.completion) -> compare (keyed a.sort_text a) (keyed b.sort_text b))
                       (List.filter (fun (item : Lsp_json.completion) -> String.starts_with ~prefix (String.lowercase_ascii (keyed item.filter_text item))) items)
                   in
                   {
                     list = (match (incomplete, List.length items > 100) with Some On, _ | _, true -> Incomplete | (Some Off | None), false -> Complete);
                     items =
                       List.filteri
                         (fun index _ -> index < 100)
                         (List.map
                            (fun (item : Lsp_json.completion) ->
                              {
                                label = String.trim (label item);
                                kind = named kinds item.kind;
                                detail = Option.value ~default:"" item.detail;
                                insert_text = inserted item;
                              })
                            items);
                   })
                 (ask opened.session opened.session.capabilities.completion "textDocument/completion"
                    (Lsp_json.completing_to_json { text_document = identified opened; position; context = { trigger_kind = 1 } })))));
    Tool.typed ~name:"lsp_signature_help" ~about:"The signature of the called function and the current parameter." Reads at_point signatures_to_json
      (fun ({ path; line; column; text; revision; reading } : point) ->
        Result.map_error failure
          (Result.bind (pointed ?reading ?revision ?text path line column) (fun (opened, _, position) ->
               Result.map
                 (fun reply ->
                   let ({ signatures = Sifted signatures; active_parameter = active } : Lsp_json.signatures) =
                     read Lsp_json.signatures_of_json ~empty:{ signatures = Sifted []; active_parameter = None } reply
                   in
                   {
                     signatures =
                       List.map
                         (fun ({ label; documentation = Markup documentation; active_parameter } : Lsp_json.signature) ->
                           { label = Option.value ~default:"" label; documentation; active_parameter = (match active_parameter with Some _ -> active_parameter | None -> active) })
                         signatures;
                   })
                 (ask opened.session opened.session.capabilities.signature_help "textDocument/signatureHelp"
                    (Lsp_json.pointed_to_json { text_document = identified opened; position })))));
    locating ~name:"lsp_definition" ~about:"Where what stands at the position is defined." (fun capabilities -> capabilities.definition) "textDocument/definition";
    Tool.typed ~name:"lsp_references" ~about:"Every place that uses what stands at the position, with its definition." Reads at_point places_to_json
      (fun ({ path; line; column; text; revision; reading } : point) ->
        Result.map_error failure
          (Result.bind (pointed ?reading ?revision ?text path line column) (fun (opened, _, position) ->
               Result.map (locations opened)
                 (ask opened.session opened.session.capabilities.references "textDocument/references"
                    (Lsp_json.referring_to_json { text_document = identified opened; position; context = { include_declaration = true } })))));
    Tool.typed ~name:"lsp_document_symbols" ~about:"The file's outline: its definitions in order, each with its depth and the range it spans." Reads
      { schema = file_jsonschema; of_json = file_of_json } outlined_to_json (fun ({ path; text; revision } : file) ->
        Result.map_error failure
          (Result.bind (touch ?revision ?text path) (fun opened ->
               Result.map
                 (fun reply -> ({ symbols = outlined opened.document reply } : outlined))
                 (ask opened.session opened.session.capabilities.document_symbol "textDocument/documentSymbol"
                    (Lsp_json.documented_to_json { text_document = identified opened })))));
    Tool.typed ~name:"lsp_file_symbols"
      ~about:
        "The definitions of up to 100 files at once, for the code index: each file's symbols (name, kind, detail, line, \
         depth) and the server that read them, or why none did. Only a server that runs, or one installed for its \
         language (not through npx), reads a file; a file this call opened is closed again."
      Reads { schema = paths_jsonschema; of_json = paths_of_json } files_to_json (fun { paths = Texts paths } ->
        let skipped path code = { path; skipped = Some code; server = None; symbols = None } in
        let read_file path =
          match Lsp_language.of_path path with
          | Error _ -> skipped path "no_language"
          | Ok (language, _) -> (
              let state = List.assoc language states in
              let startable =
                match (!state, Lsp_language.command ~root language) with
                | Running _, _ -> `Serves
                | Idle, Lsp_language.Found { program; _ } when Filename.basename program <> "npx" -> `Serves
                | Idle, (Lsp_language.Found _ | Lsp_language.Absent _) | Broken _, _ -> `Declines
              in
              match (startable, located path) with
              | `Declines, _ -> skipped path "no_server"
              | `Serves, Error _ -> skipped path "outside"
              | `Serves, Ok file -> (
                  let uri = Lsp_uri.of_path file in
                  let held = match !state with Running running -> Lsp_session.text running uri | Idle | Broken _ -> None in
                  match touch path with
                  | Error wrong -> skipped path (failure wrong).code
                  | Ok opened ->
                      let answer =
                        ask opened.session opened.session.capabilities.document_symbol "textDocument/documentSymbol"
                          (Lsp_json.documented_to_json { text_document = identified opened })
                      in
                      ignore (Option.fold ~none:(Lsp_session.forget opened.session ~uri:opened.uri) ~some:(fun _ -> Ok ()) held);
                      let server = Option.fold ~none:(Lsp_language.name language) ~some:(fun named -> List.hd (String.split_on_char ' ' named)) opened.session.server in
                      Result.fold
                        ~ok:(fun reply -> { path; skipped = None; server = Some server; symbols = Some (outlined opened.document reply) })
                        ~error:(fun wrong -> skipped path (failure wrong).code)
                        answer))
        in
        Ok { files = List.map read_file (List.filteri (fun at _ -> at < 100) paths) });
    Tool.typed ~name:"lsp_workspace_symbols" ~about:"Definitions across the project by part of their name." Reads
      { schema = query_jsonschema; of_json = query_of_json } founds_to_json (fun { query } ->
        Result.map_error failure
          (let answers =
             List.map
               (fun language ->
                 Result.bind (session language) (fun session ->
                     Result.map
                       (fun reply ->
                         let read_text = reader session in
                         let (Lsp_json.Many symbols) = read (Lsp_json.many_of_json Lsp_json.symbol_of_json) ~empty:(Lsp_json.Many []) reply in
                         List.map
                           (fun ({ name; kind; location; _ } : Lsp_json.symbol) ->
                             let ({ uri; range } : Lsp_json.located) = Option.value ~default:{ Lsp_json.uri = None; range = Lsp_json.nowhere } location in
                             let uri = Option.value ~default:"" uri in
                             let start = Lsp_text.place (read_text uri) range.start in
                             ({ name = Option.value ~default:"" name; kind = named symbol_kinds kind; path = shown uri; line = start.line; column = start.column } : found))
                           symbols)
                       (ask session session.capabilities.workspace_symbol "workspace/symbol" (Lsp_json.query_to_json { query }))))
               (List.filter_map
                  (fun (language, state) ->
                    match !state with
                    | Running _ -> Some language
                    | Idle | Broken _ ->
                        Option.map (fun _ -> language) (List.find_opt (fun marker -> Sys.file_exists (Filename.concat root marker)) (Lsp_language.markers language)))
                  states)
           in
           match List.partition_map (function Ok symbols -> Either.Left symbols | Error reason -> Either.Right reason) answers with
           | [], [] -> Error (`Lsp No_server_fits)
           | [], errors -> Error (`Lsp (Every_server_failed errors))
           | found, _ -> Ok ({ symbols = List.filteri (fun index _ -> index < 200) (List.concat found) } : founds)));
    Tool.typed ~name:"lsp_rename" ~about:"The edits that would rename what stands at the position; the edits are not applied." Reads
      { schema = renaming_jsonschema; of_json = renaming_of_json } edits_to_json (fun ({ path; line; column; new_name; text; revision } : renaming) ->
        Result.map_error failure
          (Result.bind (pointed ?revision ?text path line column) (fun (opened, _, position) ->
               Result.map
                 (fun reply -> { edits = flattened (reader opened.session) (read (Jsonkit.Of_json.option Lsp_json.workspace_edit_of_json) ~empty:None reply) })
                 (ask opened.session opened.session.capabilities.rename "textDocument/rename"
                    (Lsp_json.renaming_to_json { text_document = identified opened; position; new_name })))));
    Tool.typed ~name:"lsp_format" ~about:"The file's text as the language server formats it; the file is not changed." Reads
      { schema = file_jsonschema; of_json = file_of_json } formatted_to_json (fun ({ path; text; revision } : file) ->
        Result.map_error failure
          (Result.bind (touch ?revision ?text path) (fun opened ->
               Result.map
                 (fun reply ->
                   let (Lsp_json.Many edits) = read (Lsp_json.many_of_json Lsp_json.text_edit_of_json) ~empty:(Lsp_json.Many []) reply in
                   ({ text = Lsp_text.apply opened.document edits } : formatted))
                 (ask opened.session opened.session.capabilities.formatting "textDocument/formatting"
                    (Lsp_json.formatting_to_json { text_document = identified opened; options = { tab_size = 2; insert_spaces = true } })))));
    Tool.typed ~name:"lsp_code_actions" ~about:"Quick fixes and refactorings available at the position, with the edits of those that carry them." Reads
      at_point actions_to_json (fun ({ path; line; column; text; revision; reading } : point) ->
        Result.map_error failure
          (Result.bind (pointed ?reading ?revision ?text path line column) (fun (opened, place, position) ->
               let near =
                 List.filter
                   (fun diagnostic ->
                     Result.fold ~error:(fun (`Derived _) -> false)
                       ~ok:(fun ({ range; _ } : Lsp_json.diagnostic) -> range.start.line <= place.line - 1 && place.line - 1 <= range.end_.line)
                       (Derived.Foreign.read Lsp_json.diagnostic_of_json diagnostic))
                   (match Lsp_session.diagnostics opened.session opened.uri ~seconds:3. with Current found | Earlier found -> found)
               in
               Result.map
                 (fun reply ->
                   let read_text = reader opened.session in
                   let (Lsp_json.Many found) = read (Lsp_json.many_of_json Lsp_json.action_of_json) ~empty:(Lsp_json.Many []) reply in
                   {
                     actions =
                       List.map
                         (fun ({ title; kind; edit } : Lsp_json.action) ->
                           { title = Option.value ~default:"" title; kind = Option.value ~default:"" kind; edits = flattened read_text edit })
                         found;
                   })
                 (ask opened.session opened.session.capabilities.code_action "textDocument/codeAction"
                    (Lsp_json.code_actions_to_json
                       { text_document = identified opened; range = { start = position; end_ = position }; context = { diagnostics = near; trigger_kind = 1 } })))));
    locating ~name:"lsp_type_definition" ~about:"Where the type of what stands at the position is defined."
      (fun capabilities -> capabilities.type_definition)
      "textDocument/typeDefinition";
    locating ~name:"lsp_implementation" ~about:"The implementations of the interface, abstract member or type at the position."
      (fun capabilities -> capabilities.implementation)
      "textDocument/implementation";
    Tool.typed ~name:"lsp_document_highlight" ~about:"The occurrences in the file of the symbol at the position; kind is read, write or text." Reads at_point
      highlights_to_json (fun ({ path; line; column; text; revision; reading } : point) ->
        Result.map_error failure
          (Result.bind (pointed ?reading ?revision ?text path line column) (fun (opened, _, position) ->
               Result.map
                 (fun reply ->
                   let (Lsp_json.Many found) = read (Lsp_json.many_of_json Lsp_json.highlight_of_json) ~empty:(Lsp_json.Many []) reply in
                   {
                     highlights =
                       List.map
                         (fun ({ range; kind } : Lsp_json.highlight) ->
                           let ({ line; column; end_line; end_column } : span) = spanned opened.document range in
                           ({ line; column; end_line; end_column; kind = (match kind with Some 2 -> Reading | Some 3 -> Writing | Some _ | None -> Plain) } : highlighted))
                         found;
                   })
                 (ask opened.session opened.session.capabilities.document_highlight "textDocument/documentHighlight"
                    (Lsp_json.pointed_to_json { text_document = identified opened; position })))));
    Tool.typed ~name:"lsp_inlay_hints"
      ~about:
        "Hints the language server shows inside the code, inferred types and parameter names, each at the place it goes; kind is type, \
         parameter or other."
      Reads { schema = lines_jsonschema; of_json = lines_of_json } hints_to_json (fun ({ path; text; revision; from_line; to_line } : lines) ->
        Result.map_error failure
          (Result.bind (touch ?revision ?text path) (fun opened ->
               Result.map
                 (fun reply ->
                   let (Lsp_json.Many found) = read (Lsp_json.many_of_json Lsp_json.hint_of_json) ~empty:(Lsp_json.Many []) reply in
                   {
                     hints =
                       List.map
                         (fun ({ position; label = Label label; kind; padding_left; padding_right } : Lsp_json.hint) ->
                           let place = Lsp_text.place opened.document position in
                           let padded = Derived.Flag.fold ~on:" " ~off:"" in
                           ({
                              line = place.line;
                              column = place.column;
                              label = padded padding_left ^ label ^ padded padding_right;
                              kind = (match kind with Some 1 -> Typed | Some 2 -> Parameter | Some _ | None -> Other);
                            }
                             : hint))
                         found;
                   })
                 (ask opened.session opened.session.capabilities.inlay_hint "textDocument/inlayHint"
                    (Lsp_json.spanned_to_json { text_document = identified opened; range = spanning opened from_line to_line })))));
    Tool.typed ~name:"lsp_semantic_tokens"
      ~about:
        "What the language server knows each name to be, for highlighting: its type (class, function, parameter, property…) and \
         modifiers (readonly, declaration…), with its line and columns."
      Reads { schema = lines_jsonschema; of_json = lines_of_json } tokens_to_json (fun ({ path; text; revision; from_line; to_line } : lines) ->
        Result.map_error failure
          (Result.bind (touch ?revision ?text path) (fun opened ->
               let given = opened.session.capabilities.semantic_tokens in
               let provider = Option.bind given (fun given -> Result.to_option (Derived.Foreign.read Lsp_json.semantic_of_json given)) in
               let ({ token_types = Sifted types; token_modifiers = Sifted modifiers } : Lsp_json.legend) =
                 Option.value ~default:{ Lsp_json.token_types = Sifted []; token_modifiers = Sifted [] }
                   (Option.bind provider (fun (provider : Lsp_json.semantic) -> provider.legend))
               in
               let types = Array.of_list types and modifiers = Array.of_list modifiers in
               let first = Derived.Number.value ~default:1 from_line and last = Derived.Number.value ~default:max_int to_line in
               let offered = Option.map (fun (Derived.Foreign.Foreign given) -> Lsp_json.provider_of_json given) given in
               Result.map
                 (fun reply ->
                   let rec decoded row character found = function
                     | delta_line :: delta_start :: length :: kind :: bits :: rest ->
                         let row = row + delta_line in
                         let character = if delta_line = 0 then character + delta_start else delta_start in
                         let at offset = Lsp_text.place opened.document { Lsp_json.line = row; character = offset } in
                         decoded row character
                           (if row + 1 < first || row + 1 > last then found
                            else
                              ({
                                 line = row + 1;
                                 column = (at character).column;
                                 end_column = (at (character + length)).column;
                                 type_ = (if kind >= 0 && kind < Array.length types then types.(kind) else "");
                                 modifiers =
                                   List.filter_map (fun index -> if bits land (1 lsl index) <> 0 then Some modifiers.(index) else None) (List.init (Array.length modifiers) Fun.id);
                               }
                                : token)
                              :: found)
                           rest
                     | _ -> List.rev found
                   in
                   let ({ data = Sifted data } : Lsp_json.tokens) = read Lsp_json.tokens_of_json ~empty:{ data = Sifted [] } reply in
                   { tokens = decoded 0 0 [] data })
                 (match Option.bind provider (fun (provider : Lsp_json.semantic) -> provider.range) with
                 | Some Offered ->
                     ask opened.session offered "textDocument/semanticTokens/range"
                       (Lsp_json.spanned_to_json { text_document = identified opened; range = spanning opened from_line to_line })
                 | Some Withheld | None ->
                     ask opened.session offered "textDocument/semanticTokens/full" (Lsp_json.documented_to_json { text_document = identified opened })))));
    Tool.typed ~name:"lsp_call_hierarchy"
      ~about:
        "The function at the position and its callers (incoming, the default) or the functions it calls (outgoing), each with where it \
         is defined and where the calls are."
      Reads { schema = calling_jsonschema; of_json = calling_of_json } calls_to_json (fun ({ path; line; column; direction; text; revision } : calling) ->
        Result.map_error failure
          (Result.bind (pointed ?revision ?text path line column) (fun (opened, _, position) ->
               Result.bind
                 (ask opened.session opened.session.capabilities.call_hierarchy "textDocument/prepareCallHierarchy"
                    (Lsp_json.pointed_to_json { text_document = identified opened; position }))
                 (fun prepared ->
                   let read_text = reader opened.session in
                   let (Lsp_json.Many items) = read (Lsp_json.many_of_json Derived.Foreign.of_json) ~empty:(Lsp_json.Many []) prepared in
                   Option.fold
                     ~none:(Ok { item = None; calls = [] })
                     ~some:(fun raw ->
                       let item = read Lsp_json.hierarchy_item_of_json ~empty:blank raw in
                       let meth = match direction with Some Incoming | None -> "callHierarchy/incomingCalls" | Some Outgoing -> "callHierarchy/outgoingCalls" in
                       Result.map
                         (fun reply ->
                           let (Lsp_json.Many found) = read (Lsp_json.many_of_json Lsp_json.call_of_json) ~empty:(Lsp_json.Many []) reply in
                           {
                             item = Some (described read_text item);
                             calls =
                               List.map
                                 (fun ({ from; to_; from_ranges = Sifted ranges } : Lsp_json.call) ->
                                   let other = Option.value ~default:blank (match direction with Some Incoming | None -> from | Some Outgoing -> to_) in
                                   let file = read_text (Option.value ~default:"" (match direction with Some Incoming | None -> other.uri | Some Outgoing -> item.uri)) in
                                   let ({ name; kind; detail; path; line; column } : described) = described read_text other in
                                   {
                                     name;
                                     kind;
                                     detail;
                                     path;
                                     line;
                                     column;
                                     at =
                                       List.map
                                         (fun (range : Lsp_json.range) ->
                                           let start = Lsp_text.place file range.start in
                                           { line = start.line; column = start.column })
                                         ranges;
                                   })
                                 found;
                           })
                         (Lsp_session.request opened.session meth (Lsp_json.hierarchy_to_json { item = raw })))
                     (List.nth_opt items 0)))));
    Tool.typed ~name:"lsp_type_hierarchy" ~about:"The type at the position and its supertypes (the default) or subtypes, each with where it is defined." Reads
      { schema = typing_jsonschema; of_json = typing_of_json } types_to_json (fun ({ path; line; column; direction; text; revision } : typing) ->
        let meth = match direction with Some Supertypes | None -> "typeHierarchy/supertypes" | Some Subtypes -> "typeHierarchy/subtypes" in
        Result.map_error failure
          (Result.bind (pointed ?revision ?text path line column) (fun (opened, _, position) ->
               Result.bind
                 (ask opened.session opened.session.capabilities.type_hierarchy "textDocument/prepareTypeHierarchy"
                    (Lsp_json.pointed_to_json { text_document = identified opened; position }))
                 (fun prepared ->
                   let read_text = reader opened.session in
                   let (Lsp_json.Many items) = read (Lsp_json.many_of_json Derived.Foreign.of_json) ~empty:(Lsp_json.Many []) prepared in
                   Option.fold
                     ~none:(Ok ({ item = None; types = [] } : types))
                     ~some:(fun raw ->
                       Result.map
                         (fun reply ->
                           let (Lsp_json.Many found) = read (Lsp_json.many_of_json Lsp_json.hierarchy_item_of_json) ~empty:(Lsp_json.Many []) reply in
                           ({ item = Some (described read_text (read Lsp_json.hierarchy_item_of_json ~empty:blank raw)); types = List.map (described read_text) found } : types))
                         (Lsp_session.request opened.session meth (Lsp_json.hierarchy_to_json { item = raw })))
                     (List.nth_opt items 0)))));
    Tool.typed ~name:"lsp_switch_file"
      ~about:
        "The file's counterparts, such as an OCaml implementation's interface and back (.ml and .mli): what the language server \
         names, else the files beside it with the paired extension; state is exists or missing."
      Reads { schema = located_jsonschema; of_json = located_of_json } counterparts_to_json (fun ({ path } : located) ->
        Result.map_error failure
          (Result.map
             (fun file ->
               let paired =
                 List.concat_map
                   (fun (from, into) -> if Filename.check_suffix file from then [ Filename.chop_suffix file from ^ into ] else [])
                   [ (".ml", ".mli"); (".mli", ".ml"); (".re", ".rei"); (".rei", ".re"); (".c", ".h"); (".h", ".c"); (".cpp", ".hpp"); (".hpp", ".cpp") ]
               in
               let named =
                 Result.fold ~error:(fun _ -> paired)
                   ~ok:(fun opened ->
                     match Option.bind (extended opened) (fun (ocamllsp : Lsp_json.ocamllsp) -> ocamllsp.switch_impl_intf) with
                     | Some On ->
                         Result.fold ~error:(fun _ -> paired)
                           ~ok:(fun reply ->
                             let (Derived.Sifted.Sifted uris) = read (Derived.Sifted.of_json string_of_json) ~empty:(Derived.Sifted.Sifted []) reply in
                             List.filter_map Lsp_uri.to_path uris)
                           (Lsp_session.request opened.session "ocamllsp/switchImplIntf" (list_to_json string_to_json [ opened.uri ]))
                     | Some Off | None -> paired)
                   (touch path)
               in
               {
                 paths =
                   List.map
                     (fun found -> { path = shown (Lsp_uri.of_path found); state = (if Sys.file_exists found then Exists else Absent) })
                     (List.sort_uniq compare (List.filter (fun found -> found <> file) named));
               })
             (located path)));
    Tool.typed ~name:"lsp_type_enclosing"
      ~about:
        "The types of the expressions around the position, innermost first, each with the range it spans (OCaml's \
         ocamllsp/typeEnclosing); at most eight."
      Reads at_point enclosings_to_json (fun ({ path; line; column; text; revision; reading } : point) ->
        Result.map_error failure
          (Result.bind (pointed ?reading ?revision ?text path line column) (fun (opened, _, position) ->
               match Option.bind (extended opened) (fun (ocamllsp : Lsp_json.ocamllsp) -> ocamllsp.type_enclosing) with
               | Some On ->
                   let asked index =
                     Result.map
                       (read Lsp_json.enclosing_of_json ~empty:{ enclosings = Sifted []; type_ = None })
                       (Lsp_session.request opened.session "ocamllsp/typeEnclosing"
                          (Lsp_json.enclosing_at_to_json { uri = opened.uri; at = position; index; verbosity = 0 }))
                   in
                   Result.bind (asked 0) (fun first ->
                       let (Sifted ranges) = first.enclosings in
                       let ranges = List.filteri (fun index _ -> index < 8) ranges in
                       Result.map
                         (fun typed ->
                           {
                             enclosings =
                               List.rev
                                 (List.fold_left
                                    (fun kept found -> match kept with previous :: _ when previous = found -> kept | _ -> found :: kept)
                                    []
                                    (List.map2
                                       (fun range kind ->
                                         let ({ line; column; end_line; end_column } : span) = spanned opened.document range in
                                         { type_ = kind; line; column; end_line; end_column })
                                       ranges typed));
                           })
                         (List.fold_right
                            (fun index rest ->
                              Result.bind rest (fun rest ->
                                  Result.map
                                    (fun (reply : Lsp_json.enclosing) -> Option.value ~default:"" reply.type_ :: rest)
                                    (if index = 0 then Ok first else asked index)))
                            (List.init (List.length ranges) Fun.id)
                            (Ok [])))
               | Some Off | None -> Error (`Lsp (Unsupported { server = opened.session.name; meth = "ocamllsp/typeEnclosing" })))));
    Tool.typed ~name:"lsp_sync"
      ~about:
        "Hands an editor's buffer to the file's language server before a request about another file, so that the request sees \
         it; an older stamp than the server holds changes nothing."
      Reads { schema = synced_jsonschema; of_json = synced_of_json } held_to_json (fun ({ path; text; revision } : synced) ->
        Result.map_error failure (Result.map (fun opened -> ({ path = shown opened.uri } : held)) (touch ?revision ~text path)));
    Tool.typed ~name:"lsp_release" ~about:"An editor no longer holds the file: its language server drops the buffer and reads the file on disk again." Reads
      { schema = released_jsonschema; of_json = released_of_json } held_to_json (fun ({ path; revision = Number stamp } : released) ->
        Result.map_error failure
          (Result.bind (located path) (fun file ->
               Result.bind (Lsp_language.of_path path) (fun (language, _) ->
                   Result.map
                     (fun () -> ({ path } : held))
                     (match !(List.assoc language states) with
                     | Running session -> Lsp_session.release session ~uri:(Lsp_uri.of_path file) ~stamp
                     | Idle | Broken _ -> Ok ())))));
    Tool.typed ~name:"lsp_status" ~about:"Language servers: which run (with their version and round trips per method), which are not installed, and the project's toolchain."
      Reads Derived.nothing status_to_json (fun () ->
        Ok
          {
            servers =
              List.map
                (fun (language, state) ->
                  let wanted = Lsp_language.command ~root language in
                  let invocation = match wanted with Lsp_language.Found invocation | Lsp_language.Absent { wanted = invocation; _ } -> invocation in
                  let listed state =
                    {
                      language = Lsp_language.name language;
                      command = String.concat " " (Filename.basename invocation.program :: invocation.arguments);
                      path = invocation.program;
                      state;
                      server = None;
                      reason = None;
                      tried = None;
                      needs = None;
                      install = None;
                      latency = None;
                    }
                  in
                  let stopped error = { (listed Halted) with reason = Some (Derived.Foreign.of_json (Tool.coded (Lsp_session.failure error))) } in
                  let shown =
                    match (!state, wanted) with
                    | Running running, _ -> (
                        match Lsp_session.health running with
                        | Lsp_session.Alive -> { (listed Serving) with server = Some running.server }
                        | Lsp_session.Down { reason; tail } -> stopped (Lsp_session.Stopped { server = running.name; reason; tail }))
                    | (Idle | Broken _), Lsp_language.Absent { absence; _ } ->
                        let ({ tried; needs; install; _ } : Lsp_language.said) = Lsp_language.described absence in
                        { (listed Uninstalled) with tried; needs; install = Some install }
                    | Broken error, Lsp_language.Found _ -> stopped error
                    | Idle, Lsp_language.Found _ -> listed Waiting
                  in
                  match !state with
                  | Running running ->
                      {
                        shown with
                        latency =
                          Some
                            (List.map
                               (fun (meth, taken) ->
                                 let sorted = Array.of_list (List.sort compare taken) in
                                 let at share = sorted.(min (Array.length sorted - 1) (int_of_float (share *. float_of_int (Array.length sorted)))) in
                                 let ms seconds = int_of_float (Float.round (seconds *. 1000.)) in
                                 { meth; count = Array.length sorted; median_ms = ms (at 0.5); p95_ms = ms (at 0.95); last_ms = ms (List.hd taken) })
                               (List.sort compare (List.filter (fun (_, taken) -> taken <> []) (Lsp_session.timings running))));
                      }
                  | Idle | Broken _ -> shown)
                states;
            toolchain =
              Result.fold
                ~ok:(fun (found : Toolchain.t) -> { source = Some found.source; prefix = Some found.prefix; problem = None })
                ~error:(fun (`Toolchain error) -> { source = None; prefix = None; problem = Some (Derived.Foreign.taken (Toolchain.json_of_error error)) })
                toolchain;
          });
  ]

let servers : (string * (unit -> Tool.t list)) list = [ ("lsp", lsp) ]
