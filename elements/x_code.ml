type host
type node
type mode
type extension
type parser
type tree
type style
type document

(** Callbacks one element instance gives to [define.js]; a field per property. *)
type instance = {
  connected : (unit -> unit[@u]);
  disconnected : (unit -> unit[@u]);
  doc : (Js.Json.t -> unit[@u]);
}

external define : string -> string array -> (host -> instance) -> unit = "define" [@@mel.module "@teaide/facades/define"]

(** CodeMirror's grammars, the editor's own ([language_of]) and the stream modes it has no file for. *)
module Grammar : sig
  val parser : string -> parser option
end = struct
  type state
  type language

  external language_of : string -> string -> extension array = "languageOf" [@@mel.module "@teaide/facades/editor"]
  external stream : mode -> extension = "define" [@@mel.module "@codemirror/language"] [@@mel.scope "StreamLanguage"]
  external facet : language = "language" [@@mel.module "@codemirror/language"]
  external state : < extensions : extension array > Js.t -> state = "create" [@@mel.module "@codemirror/state"] [@@mel.scope "EditorState"]
  external read : state -> language -> < parser : parser > Js.t Js.Nullable.t = "facet" [@@mel.send]
  external shell : mode = "shell" [@@mel.module "@codemirror/legacy-modes/mode/shell"]
  external yaml : mode = "yaml" [@@mel.module "@codemirror/legacy-modes/mode/yaml"]
  external toml : mode = "toml" [@@mel.module "@codemirror/legacy-modes/mode/toml"]
  external sql : mode = "standardSQL" [@@mel.module "@codemirror/legacy-modes/mode/sql"]
  external go : mode = "go" [@@mel.module "@codemirror/legacy-modes/mode/go"]
  external rust : mode = "rust" [@@mel.module "@codemirror/legacy-modes/mode/rust"]
  external ruby : mode = "ruby" [@@mel.module "@codemirror/legacy-modes/mode/ruby"]
  external swift : mode = "swift" [@@mel.module "@codemirror/legacy-modes/mode/swift"]
  external haskell : mode = "haskell" [@@mel.module "@codemirror/legacy-modes/mode/haskell"]
  external html : mode = "html" [@@mel.module "@codemirror/legacy-modes/mode/xml"]
  external xml : mode = "xml" [@@mel.module "@codemirror/legacy-modes/mode/xml"]
  external c : mode = "c" [@@mel.module "@codemirror/legacy-modes/mode/clike"]
  external cpp : mode = "cpp" [@@mel.module "@codemirror/legacy-modes/mode/clike"]
  external java : mode = "java" [@@mel.module "@codemirror/legacy-modes/mode/clike"]
  external kotlin : mode = "kotlin" [@@mel.module "@codemirror/legacy-modes/mode/clike"]
  external csharp : mode = "csharp" [@@mel.module "@codemirror/legacy-modes/mode/clike"]
  external dockerfile : mode = "dockerFile" [@@mel.module "@codemirror/legacy-modes/mode/dockerfile"]

  let modes =
    Js.Dict.fromArray
      [|
        ("shell", shell);
        ("yaml", yaml);
        ("toml", toml);
        ("sql", sql);
        ("go", go);
        ("rust", rust);
        ("ruby", ruby);
        ("swift", swift);
        ("haskell", haskell);
        ("html", html);
        ("xml", xml);
        ("c", c);
        ("cpp", cpp);
        ("java", java);
        ("kotlin", kotlin);
        ("csharp", csharp);
        ("dockerfile", dockerfile);
      |]

  let known : parser option Js.Dict.t = Js.Dict.empty ()

  let parser name =
    match Js.Dict.get known name with
    | Some found -> found
    | None ->
        let extensions = Option.fold ~none:(language_of "" name) ~some:(fun mode -> [| stream mode |]) (Js.Dict.get modes name) in
        let found = Option.map (fun language -> language##parser) (Js.Nullable.toOption (read (state [%mel.obj { extensions }]) facet)) in
        Js.Dict.set known name found;
        found
end

(** What the element shows: the code, the grammar that colours it, and the parts that differ in a change. *)
module Doc : sig
  type part = { from : int; until : int }
  type t = private { grammar : string; text : string; marks : part list }

  val of_json : Js.Json.t -> t option
end = struct
  type part = { from : int; until : int }
  type t = { grammar : string; text : string; marks : part list }

  let of_json json =
    Option.bind (Js.Json.decodeObject json) (fun fields ->
        let text name = Option.bind (Js.Dict.get fields name) Js.Json.decodeString in
        let part json =
          Option.bind (Js.Json.decodeObject json) (fun ends ->
              let edge name = Option.map int_of_float (Option.bind (Js.Dict.get ends name) Js.Json.decodeNumber) in
              Option.bind (edge "from") (fun from -> Option.map (fun until -> { from; until }) (edge "to")))
        in
        let marks = Option.fold ~none:[] ~some:(fun parts -> List.filter_map part (Array.to_list parts)) (Option.bind (Js.Dict.get fields "marks") Js.Json.decodeArray) in
        Option.bind (text "grammar") (fun grammar ->
            Option.map (fun text -> { grammar; text; marks }) (text "text")))
end

external parse : parser -> string -> tree = "parse" [@@mel.send]
external carbon : style = "carbon" [@@mel.module "@teaide/facades/syntax"]
external rules : style -> 'rules = "module" [@@mel.get]
external mount : document -> 'rules -> unit = "mount" [@@mel.module "style-mod"] [@@mel.scope "StyleModule"]
external document : document = "document"

external highlight : string -> tree -> style -> (string -> string -> unit) -> (unit -> unit) -> unit = "highlightCode"
[@@mel.module "@lezer/highlight"]

external element : document -> string -> node = "createElement" [@@mel.send]
external set_text : node -> string -> unit = "textContent" [@@mel.set]
external set_class : node -> string -> unit = "className" [@@mel.set]
external append : node -> node -> unit = "append" [@@mel.send]
external replace : host -> node array -> unit = "replaceChildren" [@@mel.send] [@@mel.variadic]

let () =
  mount document (rules carbon);
  define "x-code" [| "doc" |] (fun host ->
      let paint ({ grammar; text; marks } : Doc.t) =
        let drawn = ref [] in
        let at = ref 0 in
        let span tag classes words =
          let made = element document tag in
          set_text made words;
          set_class made classes;
          made
        in
        let within outer inner =
          append outer inner;
          outer
        in
        let piece classes start stop =
          let words = span "span" classes (Js.String.slice ~start ~end_:stop text) in
          if List.exists (fun (mark : Doc.part) -> start >= mark.from && stop <= mark.until) marks then within (span "mark" "" "") words else words
        in
        let put words classes =
          let start = !at in
          let stop = start + Js.String.length words in
          let edges =
            List.sort_uniq Int.compare
              (start :: stop :: List.concat_map (fun (mark : Doc.part) -> List.filter (fun edge -> edge > start && edge < stop) [ mark.from; mark.until ]) marks)
          in
          let rec pieces = function from :: (until :: _ as rest) -> piece classes from until :: pieces rest | [ _ ] | [] -> [] in
          let shown = pieces edges in
          drawn :=
            (if Js.Re.test ~str:words [%mel.re "/^(\".*\"|[^\\w\\s]{2,})$/"] then [ List.fold_left within (span "span" "x-whole" "") shown ] else List.rev shown) @ !drawn;
          at := stop
        in
        Option.fold
          ~none:(fun () -> put text "")
          ~some:(fun parser () -> highlight text (parse parser text) carbon put (fun () -> put "\n" ""))
          (Grammar.parser grammar) ();
        replace host (Array.of_list (List.rev !drawn))
      in
      {
        connected = (fun [@u] () -> ());
        disconnected = (fun [@u] () -> ());
        doc = (fun [@u] json -> Option.iter paint (Doc.of_json json));
      })
