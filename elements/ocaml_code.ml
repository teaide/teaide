(** OCaml for CodeMirror: its stream mode, with modules, constructors, calls and binders told apart by what stands around a name. *)

type stream
type state
type mode = { token : (stream -> state -> string Js.Nullable.t[@u]) }
type language

external ocaml : mode = "oCaml" [@@mel.module "@codemirror/legacy-modes/mode/mllike"]
external with_token : (_[@mel.as {json|{}|json}]) -> mode -> mode -> mode = "assign" [@@mel.scope "Object"]
external define : mode -> language = "define" [@@mel.module "@codemirror/language"] [@@mel.scope "StreamLanguage"]
external current : stream -> string = "current" [@@mel.send]
external eat_while : stream -> Js.Re.t -> bool = "eatWhile" [@@mel.send]
external line : stream -> string = "string" [@@mel.get]
external start : stream -> int = "start" [@@mel.get]
external pos : stream -> int = "pos" [@@mel.get]

let language () =
  let token =
    fun [@u] stream state ->
      let style = (ocaml.token stream state [@u]) in
      let named () =
        let name = current stream in
        let before = Js.String.slice ~start:0 ~end_:(start stream) (line stream) in
        let after = Js.String.slice ~start:(pos stream) (line stream) in
        let reads =
          [
            ([%mel.re "/^[A-Z]/"], name, "typeName");
            ([%mel.re "/(^|[^\\w'])(let|and|rec)[*+]?\\s+$/"], before, "variableName.definition");
            ([%mel.re "/(^|[^\\w'])[A-Z][\\w']*\\.$/"], before, "variableName.function");
            ([%mel.re "/^\\s+\"/"], after, "variableName.function");
            ([%mel.re "/((^|[^|])\\||(^|[^\\w'])fun)\\s*$/"], before, "variableName.local");
          ]
        in
        Js.Nullable.fromOption (List.find_map (fun (shape, text, style) -> if Js.Re.test ~str:text shape then Some style else None) reads)
      in
      match Js.Nullable.toOption style with
      | Some "variable" -> named ()
      | Some "builtin" ->
          Option.fold ~none:(Js.Nullable.return "variableName.function")
            ~some:(fun (_, style) -> Js.Nullable.return style)
            (List.find_opt
               (fun (shape, _) -> Js.Re.test ~str:(current stream) shape)
               [ ([%mel.re "/^[A-Z]/"], "typeName"); ([%mel.re "/^(true|false)$/"], "bool"); ([%mel.re "/^(asr|land|lor|lsl|lsr|lxor|mod|or)$/"], "keyword") ])
      | Some "keyword" when Js.Re.test ~str:(current stream) [%mel.re "/^(match|with|try|if|then|else|when|while|do|done)$/"] -> Js.Nullable.return "controlKeyword"
      | Some "operator" ->
          ignore (eat_while stream [%mel.re "/[-+*&%=<>!?|@.~:]/"]);
          style
      | Some _ | None -> style
  in
  define (with_token ocaml { token })
