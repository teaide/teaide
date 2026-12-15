open Jsonkit.Primitives

(** A place in a document as LSP counts it: a 0-based line and a 0-based offset in UTF-16 units. *)
type position = { line : int; [@default 0] character : int [@default 0] } [@@deriving json]

let origin = { line = 0; character = 0 }

(** A stretch of a document, its end excluded. *)
type range = { start : position; [@default origin] end_ : position [@key "end"] [@default origin] } [@@deriving json]

let nowhere = { start = origin; end_ = origin }

(** A replacement of a stretch of a document. *)
type text_edit = { range : range; [@default nowhere] new_text : string option [@key "newText"] [@option] } [@@deriving of_json]

(** A change of a document's text sent to its server: a stretch replaced, or the whole text when it has no range. *)
type change = { range : range option; [@option] [@drop_default] text : string } [@@deriving to_json]

(** A document named by its URI. *)
type identifier = { uri : string } [@@deriving json]

(** A document named by its URI, at a version. *)
type versioned = { uri : string; version : int } [@@deriving to_json]

(** A document as a client opens it on a server. *)
type item = { uri : string; language_id : string; [@key "languageId"] version : int; text : string } [@@deriving to_json]

(** Several answers, one alone, or none: LSP answers [null], an object or an array of them for many requests. *)
type 'a many = Many of 'a list

let many_of_json item json =
  match json with
  | `Null -> Many []
  | `List _ ->
      let (Derived.Sifted.Sifted items) = Derived.Sifted.of_json item json in
      Many items
  | one -> ( match item one with found -> Many [ found ] | exception Jsonkit.Of_json_error _ -> Many [])

(** Words a server writes, as markdown: a text, a MarkupContent, a MarkedString, or a list of them. *)
type markup = Markup of string

(** A MarkupContent or a MarkedString as an object. *)
type marked = { value : string option; [@option] language : string option [@option] } [@@deriving of_json]

let rec markup_of_json json =
  match json with
  | `String text -> Markup text
  | `List parts -> Markup (String.concat "\n\n" (List.filter (fun part -> part <> "") (List.map (fun part -> let (Markup text) = markup_of_json part in text) parts)))
  | `Assoc _ -> (
      match marked_of_json json with
      | { value; language = Some language } -> Markup (Printf.sprintf "```%s\n%s\n```" language (Option.value ~default:"" value))
      | { value; language = None } -> Markup (Option.value ~default:"" value)
      | exception Jsonkit.Of_json_error _ -> Markup "")
  | `Null | `Bool _ | `Int _ | `Float _ -> Markup ""

let unmarked = Markup ""

(** Where something is: a Location, or a LocationLink, whose keys differ. *)
type location = {
  uri : string option; [@option]
  range : range option; [@option]
  target_uri : string option; [@key "targetUri"] [@option]
  target_selection_range : range option; [@key "targetSelectionRange"] [@option]
  origin_selection_range : range option; [@key "originSelectionRange"] [@option]
}
[@@deriving of_json]

(** A problem a server found. *)
type diagnostic = { range : range; [@default nowhere] severity : int option; [@option] message : string option; [@option] source : string option [@option] }
[@@deriving of_json]

(** What a server publishes of a document's problems, each as it sent it. *)
type published = { uri : string; version : int option; [@option] diagnostics : Derived.Foreign.t list [@default []] } [@@deriving of_json]

(** The answer to a hover. *)
type hover = { contents : markup; [@default unmarked] range : range option [@option] } [@@deriving of_json]

(** A completion's edit: a TextEdit, or an InsertReplaceEdit. *)
type completion_edit = { new_text : string option; [@key "newText"] [@option] range : range option; [@option] insert : range option [@option] }
[@@deriving of_json]

(** One completion. *)
type completion = {
  label : string option; [@option]
  kind : int option; [@option]
  detail : string option; [@option]
  sort_text : string option; [@key "sortText"] [@option]
  filter_text : string option; [@key "filterText"] [@option]
  insert_text : string option; [@key "insertText"] [@option]
  text_edit : completion_edit option; [@key "textEdit"] [@option]
}
[@@deriving of_json]

(** A CompletionList. *)
type completions = { incomplete : Derived.Flag.t option; [@key "isIncomplete"] [@option] items : completion Derived.Sifted.t [@default Derived.Sifted.Sifted []] }
[@@deriving of_json]

(** Completions as a server answers them: a list, a CompletionList or nothing. *)
type completed = Completed of { incomplete : Derived.Flag.t option; items : completion list }

let completed_of_json json =
  match json with
  | `Assoc _ -> (
      match completions_of_json json with
      | { incomplete; items = Sifted items } -> Completed { incomplete; items }
      | exception Jsonkit.Of_json_error _ -> Completed { incomplete = None; items = [] })
  | json ->
      let (Many items) = many_of_json completion_of_json json in
      Completed { incomplete = None; items }

(** One signature of a signature help. *)
type signature = { label : string option; [@option] documentation : markup; [@default unmarked] active_parameter : int option [@key "activeParameter"] [@option] }
[@@deriving of_json]

type signatures = {
  signatures : signature Derived.Sifted.t; [@default Derived.Sifted.Sifted []]
  active_parameter : int option; [@key "activeParameter"] [@option]
}
[@@deriving of_json]

(** A place in a file a SymbolInformation or a WorkspaceSymbol names. *)
type located = { uri : string option; [@option] range : range [@default nowhere] } [@@deriving of_json]

(** A DocumentSymbol, or a SymbolInformation, whose keys differ. *)
type symbol = {
  name : string option; [@option]
  kind : int option; [@option]
  detail : string option; [@option]
  range : range option; [@option]
  selection_range : range option; [@key "selectionRange"] [@option]
  location : located option; [@option]
  children : symbol Derived.Sifted.t; [@default Derived.Sifted.Sifted []]
}
[@@deriving of_json]

(** A change of one document in a WorkspaceEdit; a file's creation, renaming or deletion has no text document. *)
type document_change = { text_document : identifier option; [@key "textDocument"] [@option] edits : text_edit Derived.Sifted.t [@default Derived.Sifted.Sifted []] }
[@@deriving of_json]

(** Edits across files. *)
type workspace_edit = {
  changes : text_edit Derived.Sifted.t Derived.Named.t option; [@option]
  document_changes : document_change Derived.Sifted.t option; [@key "documentChanges"] [@option]
}
[@@deriving of_json]

(** A CodeAction, or a Command, which has no kind and no edit. *)
type action = { title : string option; [@option] kind : string option; [@option] edit : workspace_edit option [@option] } [@@deriving of_json]

(** An occurrence of a symbol in a document. *)
type highlight = { range : range; [@default nowhere] kind : int option [@option] } [@@deriving of_json]

(** A label part of an inlay hint. *)
type part = { value : string option [@option] } [@@deriving of_json]

(** An inlay hint's label: a text, or parts. *)
type label = Label of string

let label_of_json json =
  match json with
  | `String text -> Label text
  | `List _ ->
      let (Derived.Sifted.Sifted parts) = Derived.Sifted.of_json part_of_json json in
      Label (String.concat "" (List.map (fun part -> Option.value ~default:"" part.value) parts))
  | `Null | `Bool _ | `Int _ | `Float _ | `Assoc _ -> Label ""

type hint = {
  position : position; [@default origin]
  label : label; [@default Label ""]
  kind : int option; [@option]
  padding_left : Derived.Flag.t option; [@key "paddingLeft"] [@option]
  padding_right : Derived.Flag.t option; [@key "paddingRight"] [@option]
}
[@@deriving of_json]

(** Semantic tokens, five numbers each. *)
type tokens = { data : int Derived.Sifted.t [@default Derived.Sifted.Sifted []] } [@@deriving of_json]

(** A CallHierarchyItem or a TypeHierarchyItem. *)
type hierarchy_item = {
  name : string option; [@option]
  kind : int option; [@option]
  detail : string option; [@option]
  uri : string option; [@option]
  range : range; [@default nowhere]
  selection_range : range option; [@key "selectionRange"] [@option]
}
[@@deriving of_json]

(** An incoming or outgoing call. *)
type call = {
  from : hierarchy_item option; [@option]
  to_ : hierarchy_item option; [@key "to"] [@option]
  from_ranges : range Derived.Sifted.t; [@key "fromRanges"] [@default Derived.Sifted.Sifted []]
}
[@@deriving of_json]

(** What ocamllsp says of the expressions around a place. *)
type enclosing = { enclosings : range Derived.Sifted.t; [@default Derived.Sifted.Sifted []] type_ : string option [@key "type"] [@option] } [@@deriving of_json]

(** Whether a server offers a capability: [false] and [null] say no, anything else yes. *)
type provider = Offered | Withheld

let provider_of_json json = match json with `Null | `Bool false -> Withheld | _ -> Offered

(** How a server wants a document's changes: the whole text, or the changed stretch. *)
type sync = Whole | Incremental

(** TextDocumentSyncOptions. *)
type syncing = { change : int option [@option] } [@@deriving of_json]

let sync_of_json json =
  match json with
  | `Int 2 -> Incremental
  | `Assoc _ -> ( match syncing_of_json json with { change = Some 2 } -> Incremental | { change = _ } | (exception Jsonkit.Of_json_error _) -> Whole)
  | `Null | `Bool _ | `Int _ | `Float _ | `String _ | `List _ -> Whole

type legend = {
  token_types : string Derived.Sifted.t; [@key "tokenTypes"] [@default Derived.Sifted.Sifted []]
  token_modifiers : string Derived.Sifted.t; [@key "tokenModifiers"] [@default Derived.Sifted.Sifted []]
}
[@@deriving of_json]

(** The semantic tokens a server offers. *)
type semantic = { legend : legend option; [@option] range : provider option [@option] } [@@deriving of_json]

(** What ocamllsp offers beyond LSP. *)
type ocamllsp = {
  switch_impl_intf : Derived.Flag.t option; [@key "handleSwitchImplIntf"] [@option]
  type_enclosing : Derived.Flag.t option; [@key "handleTypeEnclosing"] [@option]
}
[@@deriving of_json]

type experimental = { ocamllsp : ocamllsp option [@option] } [@@deriving of_json]

(** What a server says it can do. *)
type capabilities = {
  sync : sync option; [@key "textDocumentSync"] [@option]
  hover : provider option; [@key "hoverProvider"] [@option]
  completion : provider option; [@key "completionProvider"] [@option]
  signature_help : provider option; [@key "signatureHelpProvider"] [@option]
  definition : provider option; [@key "definitionProvider"] [@option]
  references : provider option; [@key "referencesProvider"] [@option]
  document_symbol : provider option; [@key "documentSymbolProvider"] [@option]
  workspace_symbol : provider option; [@key "workspaceSymbolProvider"] [@option]
  rename : provider option; [@key "renameProvider"] [@option]
  formatting : provider option; [@key "documentFormattingProvider"] [@option]
  code_action : provider option; [@key "codeActionProvider"] [@option]
  type_definition : provider option; [@key "typeDefinitionProvider"] [@option]
  implementation : provider option; [@key "implementationProvider"] [@option]
  document_highlight : provider option; [@key "documentHighlightProvider"] [@option]
  inlay_hint : provider option; [@key "inlayHintProvider"] [@option]
  semantic_tokens : Derived.Foreign.t option; [@key "semanticTokensProvider"] [@option]
  call_hierarchy : provider option; [@key "callHierarchyProvider"] [@option]
  type_hierarchy : provider option; [@key "typeHierarchyProvider"] [@option]
  experimental : Derived.Foreign.t option; [@option]
}
[@@deriving of_json]

let unknown =
  {
    sync = None;
    hover = None;
    completion = None;
    signature_help = None;
    definition = None;
    references = None;
    document_symbol = None;
    workspace_symbol = None;
    rename = None;
    formatting = None;
    code_action = None;
    type_definition = None;
    implementation = None;
    document_highlight = None;
    inlay_hint = None;
    semantic_tokens = None;
    call_hierarchy = None;
    type_hierarchy = None;
    experimental = None;
  }

(** Who answered an initialize. *)
type server_info = { name : string; version : string option [@option] } [@@deriving of_json]

type initialized = { capabilities : capabilities; [@default unknown] server_info : Derived.Foreign.t option [@key "serverInfo"] [@option] }
[@@deriving of_json]

(** An error a server answers a request with. *)
type failed = { message : string } [@@deriving of_json]

(** A message a server sends: a request, a notification, or an answer. *)
type message = {
  meth : string option; [@key "method"] [@option]
  id : Derived.Foreign.t option; [@option]
  params : Derived.Foreign.t option; [@option]
  result : Derived.Foreign.t option; [@option]
  error : Derived.Foreign.t option; [@option]
}
[@@deriving of_json]

(** What workspace/configuration asks for. *)
type configuration = { items : Derived.Foreign.t list [@default []] } [@@deriving of_json]

(** A request a client sends. *)
type request = { jsonrpc : string; id : int; meth : string; [@key "method"] params : Derived.Foreign.t } [@@deriving to_json]

(** A notification a client sends. *)
type notification = { jsonrpc : string; meth : string; [@key "method"] params : Derived.Foreign.t option [@option] [@drop_default] } [@@deriving to_json]

(** A client's answer to a server's request. *)
type answer = { jsonrpc : string; id : Derived.Foreign.t; result : Derived.Foreign.t } [@@deriving to_json]

(** The answer to workspace/applyEdit: nothing is applied. *)
type applied = { applied : bool } [@@deriving to_json]

type canceled = { id : int } [@@deriving to_json]

(** A request about a place in a document. *)
type pointed = { text_document : identifier; [@key "textDocument"] position : position } [@@deriving to_json]

type trigger = { trigger_kind : int [@key "triggerKind"] } [@@deriving to_json]
type completing = { text_document : identifier; [@key "textDocument"] position : position; context : trigger } [@@deriving to_json]
type declaring = { include_declaration : bool [@key "includeDeclaration"] } [@@deriving to_json]
type referring = { text_document : identifier; [@key "textDocument"] position : position; context : declaring } [@@deriving to_json]
type renaming = { text_document : identifier; [@key "textDocument"] position : position; new_name : string [@key "newName"] } [@@deriving to_json]

(** A request about a whole document. *)
type documented = { text_document : identifier [@key "textDocument"] } [@@deriving to_json]

type spanned = { text_document : identifier; [@key "textDocument"] range : range } [@@deriving to_json]
type layout = { tab_size : int; [@key "tabSize"] insert_spaces : bool [@key "insertSpaces"] } [@@deriving to_json]
type formatting = { text_document : identifier; [@key "textDocument"] options : layout } [@@deriving to_json]

type acting = { diagnostics : Derived.Foreign.t list; trigger_kind : int [@key "triggerKind"] } [@@deriving to_json]
type code_actions = { text_document : identifier; [@key "textDocument"] range : range; context : acting } [@@deriving to_json]
type query = { query : string } [@@deriving to_json]

(** A hierarchy item sent back as the server gave it. *)
type hierarchy = { item : Derived.Foreign.t } [@@deriving to_json]

type enclosing_at = { uri : string; at : position; index : int; verbosity : int } [@@deriving to_json]
type changed = { text_document : versioned; [@key "textDocument"] content_changes : change list [@key "contentChanges"] } [@@deriving to_json]
type opened = { text_document : item [@key "textDocument"] } [@@deriving to_json]
type configured = { settings : Derived.Foreign.t } [@@deriving to_json]

(** Params that say nothing, written as an empty object. *)
type nothing = { meta : Derived.Foreign.t option [@key "_meta"] [@option] [@drop_default] } [@@deriving to_json]

(** A client and a workspace folder, as initialize names them. *)
type client = { name : string; version : string } [@@deriving to_json]

type folder = { uri : string; name : string } [@@deriving to_json]

type initialize = {
  process_id : int; [@key "processId"]
  client_info : client; [@key "clientInfo"]
  root_path : string; [@key "rootPath"]
  root_uri : string; [@key "rootUri"]
  workspace_folders : folder list; [@key "workspaceFolders"]
  capabilities : Derived.Foreign.t;
  initialization_options : Derived.Foreign.t option; [@key "initializationOptions"] [@option] [@drop_default]
}
[@@deriving to_json]

let member key json = match json with `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null
let items json = match json with `List items -> items | _ -> []
let text json = match json with `String text -> text | _ -> ""
let number json = match json with `Int number -> Some number | _ -> None
let present json = match json with `Null -> None | given -> Some given
