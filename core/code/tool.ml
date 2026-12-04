type asked = { query : Search.query; glob : Assist.Glob.t option; limit : int }

let tool : Integration.Client.tool =
  let property kind about = `Assoc [ ("type", `String kind); ("description", `String about) ] in
  {
    name = "search";
    about =
      "Finds a name or text in the project's files, as git sees them (never in ignored files), with the changes you \
       staged. A name (letters, digits, _ . ' $) matches as a whole word: each hit says whether its line is the name's \
       top-level definition or a use. Other text matches anywhere, with its case only when it has a capital. Answers \
       JSON: {hits: [{file, line, snippet, kind: definition | use | text}], more}, definitions first, at most 20 lines \
       a file.";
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
