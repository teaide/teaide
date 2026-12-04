type asked = { query : Search.query; glob : Assist.Glob.t option; limit : int }

type named = { name : string; most : int }

let property kind about = `Assoc [ ("type", `String kind); ("description", `String about) ]

let search : Integration.Client.tool =
  {
    name = "search";
    about =
      "Finds a name or text in the project's files, as git sees them (never in ignored files), with the changes you \
       staged. A name (letters, digits, _ . ' $) matches as a whole word: each hit says whether its line is the name's \
       top-level definition or a use. Other text matches anywhere, with its case only when it has a capital. Answers \
       JSON: {hits: [{file, line, snippet, kind: definition | use | text}], more}, definitions first, then the files \
       whose symbols have most to do with the query, at most 20 lines a file.";
    access = Reads;
    schema =
      `Assoc
        [
          ("type", `String "object");
          ( "properties",
            `Assoc
              [
                ("query", property "string" "The name or the text to find.");
                ("glob", property "string" "Only files matching this glob, such as src/**/*.ml or *.ts; a glob without a slash matches the file name in any folder.");
                ("limit", property "integer" "The most hits to answer with: 40 unless set, at most 200.");
              ] );
          ("required", `List [ `String "query" ]);
        ];
    answer =
      Some
        (Fields
           [
             {
               key = "hits";
               need = Required;
               shape =
                 Many
                   (Fields
                      [
                        { key = "file"; need = Required; shape = Text };
                        { key = "line"; need = Required; shape = Whole };
                        { key = "snippet"; need = Required; shape = Text };
                        { key = "kind"; need = Required; shape = Text };
                      ]);
             };
             { key = "more"; need = Required; shape = Whole };
           ]);
  }

let asked arguments =
  let open Yojson.Safe.Util in
  let failed code fields = Error (`Assoc (("code", `String code) :: fields)) in
  match Option.bind (to_string_option (member "query" arguments)) Search.query with
  | None -> failed "missing_argument" [ ("argument", `String "query") ]
  | Some query -> (
      let limit = max 1 (min 200 (Option.value ~default:40 (to_int_option (member "limit" arguments)))) in
      match to_string_option (member "glob" arguments) with
      | None | Some "" -> Ok { query; glob = None; limit }
      | Some pattern ->
          Result.fold
            ~ok:(fun glob -> Ok { query; glob = Some glob; limit })
            ~error:(fun (`Glob _) -> failed "malformed_glob" [ ("glob", `String pattern) ])
            (Assist.Glob.parse pattern))

let symbol : Integration.Client.tool =
  {
    name = "symbol";
    about =
      "Where a name is defined, from the project's index, without reading files: each definition's kind, file and line, \
       the type or signature the language server or the file's outline gives, where that came from (the server's \
       name, or lexical), and how often the project uses the name. A dotted name (Index.built) puts the module's file \
       first. Answers JSON: {symbols: [{name, kind, file, line, detail, from, references}], more}.";
    access = Reads;
    schema =
      `Assoc
        [
          ("type", `String "object");
          ( "properties",
            `Assoc [ ("name", property "string" "The name to find, as code calls it."); ("limit", property "integer" "The most definitions to answer with: 20 unless set, at most 100.") ] );
          ("required", `List [ `String "name" ]);
        ];
    answer =
      Some
        (Fields
           [
             {
               key = "symbols";
               need = Required;
               shape =
                 Many
                   (Fields
                      [
                        { key = "name"; need = Required; shape = Text };
                        { key = "kind"; need = Required; shape = Text };
                        { key = "file"; need = Required; shape = Text };
                        { key = "line"; need = Required; shape = Whole };
                        { key = "detail"; need = Required; shape = Text };
                        { key = "from"; need = Required; shape = Text };
                        { key = "references"; need = Required; shape = Whole };
                      ]);
             };
             { key = "more"; need = Required; shape = Whole };
           ]);
  }

let named arguments =
  let open Yojson.Safe.Util in
  match Option.map String.trim (to_string_option (member "name" arguments)) with
  | None | Some "" -> Error (`Assoc [ ("code", `String "missing_argument"); ("argument", `String "name") ])
  | Some name -> Ok { name; most = max 1 (min 100 (Option.value ~default:20 (to_int_option (member "limit" arguments)))) }

let defined found named =
  let called = match String.rindex_opt named.name '.' with Some dot -> String.sub named.name (dot + 1) (String.length named.name - dot - 1) | None -> named.name in
  `Assoc
    [
      ( "symbols",
        `List
          (List.map
             (fun (definition : Index.definition) ->
               `Assoc
                 [
                   ("name", `String called);
                   ("kind", `String definition.kind);
                   ("file", `String definition.path);
                   ("line", `Int definition.line);
                   ("detail", `String definition.detail);
                   ("from", `String (match definition.source with Lexical -> "lexical" | Server server -> server));
                   ("references", `Int definition.references);
                 ])
             (List.filteri (fun at _ -> at < named.most) found)) );
      ("more", `Int (max 0 (List.length found - named.most)));
    ]
