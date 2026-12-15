type t = { name : string; kind : string; detail : string; line : int; depth : int }
type file = { path : string; server : string; symbols : t list }

module Wire = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type symbol = {
    name : string option; [@option]
    kind : string option; [@option]
    detail : string option; [@option]
    line : int option; [@option]
    depth : int option; [@option]
  }
  [@@deriving of_json]

  type file = { path : string option; [@option] server : string option; [@option] symbols : symbol list option [@option] } [@@deriving of_json]
  type files = { files : file list option [@option] } [@@deriving of_json]
end

let files answer =
  let text value = Option.value ~default:"" value in
  match Derived.read Wire.files_of_json answer with
  | Ok { files = Some files } ->
      List.filter_map
        (fun (file : Wire.file) ->
          match (file.path, file.server, file.symbols) with
          | Some path, Some server, Some symbols ->
              let symbols =
                List.filter_map
                  (fun (symbol : Wire.symbol) ->
                    match (symbol.name, symbol.line) with
                    | Some name, Some line when name <> "" && line >= 1 ->
                        Some
                          { name; kind = text symbol.kind; detail = List.hd (String.split_on_char '\n' (String.trim (text symbol.detail)));
                            line; depth = Option.value ~default:0 symbol.depth }
                    | _ -> None)
                  symbols
              in
              Some { path; server; symbols = List.filteri (fun index _ -> index < 1000) symbols }
          | _ -> None)
        files
  | Ok _ | Error _ -> []
