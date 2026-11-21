type axis = Across | Down
type grid = Split of axis * (int * grid) * (int * grid) * (int * grid) list | Stack of string list * string * string list
type shown = Shown | Hidden
type dock = { grid : grid option; size : int; shown : shown }
type ref_ = File of string | Line of string * int | Review of string | Hosted of string | Agents_board | Gallery | Projects
type t = { rail : string list; foot : string list; left : dock; right : dock; bottom : dock; center : ref_ list }
type error = Misshaped of { part : string; found : string }

let of_wire json =
  let misshaped part found = Error (`Frame (Misshaped { part; found = Yojson.Safe.to_string found })) in
  let member key = function `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null in
  let text part = function `String value -> Ok value | other -> misshaped part other in
  let number part = function `Int value -> Ok value | `Float value when Float.is_integer value -> Ok (Float.to_int value) | other -> misshaped part other in
  let listed part read = function
    | `List items -> List.fold_right (fun item rest -> Result.bind rest (fun rest -> Result.map (fun value -> value :: rest) (read item))) items (Ok [])
    | other -> misshaped part other
  in
  let rec grid = function
    | `List [ `String "Stack"; before; `String shown; after ] ->
        Result.bind (listed "a stack" (text "a view") before) (fun before ->
            Result.map (fun after -> Stack (before, shown, after)) (listed "a stack" (text "a view") after))
    | `List [ `String "Split"; axis; first; second; rest ] ->
        let part = function
          | `List [ weight; inner ] -> Result.bind (number "a weight" weight) (fun weight -> Result.map (fun inner -> (weight, inner)) (grid inner))
          | other -> misshaped "a part" other
        in
        Result.bind (match axis with `String "Across" -> Ok Across | `String "Down" -> Ok Down | other -> misshaped "an axis" other) (fun axis ->
            Result.bind (part first) (fun first ->
                Result.bind (part second) (fun second -> Result.map (fun rest -> Split (axis, first, second, rest)) (listed "a split" part rest))))
    | other -> misshaped "a grid" other
  in
  let dock json =
    Result.bind
      (match member "grid" json with
      | `String "Nothing" -> Ok None
      | `List [ `String "Just"; inner ] -> Result.map Option.some (grid inner)
      | other -> misshaped "a dock's grid" other)
      (fun grid ->
        Result.bind (number "a dock's size" (member "size" json)) (fun size ->
            Result.map
              (fun shown -> { grid; size; shown })
              (match member "shown" json with `String "Shown" -> Ok Shown | `String "Hidden" -> Ok Hidden | other -> misshaped "a dock's shown" other)))
  in
  let reference = function
    | `List [ `String "File"; path ] -> Result.map (fun path -> File path) (text "a file" path)
    | `List [ `String "Line"; path; line ] -> Result.bind (text "a file" path) (fun path -> Result.map (fun line -> Line (path, line)) (number "a line" line))
    | `List [ `String "Review"; diff ] -> Result.map (fun diff -> Review diff) (text "a review" diff)
    | `List [ `String "Hosted"; name ] -> Result.map (fun name -> Hosted name) (text "a widget" name)
    | `String "AgentsBoard" -> Ok Agents_board
    | `String "Gallery" -> Ok Gallery
    | `String "Projects" -> Ok Projects
    | other -> misshaped "a document" other
  in
  Result.bind (listed "the rail" (text "a view") (member "rail" json)) (fun rail ->
      Result.bind (listed "the rail's foot" (text "a view") (member "foot" json)) (fun foot ->
          Result.bind (dock (member "left" json)) (fun left ->
              Result.bind (dock (member "right" json)) (fun right ->
                  Result.bind (dock (member "bottom" json)) (fun bottom ->
                      Result.map
                        (fun center -> { rail; foot; left; right; bottom; center })
                        (match member "center" json with
                        | `List [ `String "Documents"; refs ] -> listed "the documents" reference refs
                        | other -> misshaped "the centre" other))))))

let to_wire t =
  let strings items = `List (List.map (fun item -> `String item) items) in
  let rec grid = function
    | Stack (before, shown, after) -> `List [ `String "Stack"; strings before; `String shown; strings after ]
    | Split (axis, first, second, rest) ->
        let part (weight, inner) = `List [ `Int weight; grid inner ] in
        `List [ `String "Split"; `String (match axis with Across -> "Across" | Down -> "Down"); part first; part second; `List (List.map part rest) ]
  in
  let dock (dock : dock) =
    `Assoc
      [
        ("grid", Option.fold ~none:(`String "Nothing") ~some:(fun inner -> `List [ `String "Just"; grid inner ]) dock.grid);
        ("shown", `String (match dock.shown with Shown -> "Shown" | Hidden -> "Hidden"));
        ("size", `Int dock.size);
      ]
  in
  `Assoc
    [
      ("bottom", dock t.bottom);
      ( "center",
        `List
          [
            `String "Documents";
            `List
              (List.map
                 (function
                   | File path -> `List [ `String "File"; `String path ]
                   | Line (path, line) -> `List [ `String "Line"; `String path; `Int line ]
                   | Review diff -> `List [ `String "Review"; `String diff ]
                   | Hosted name -> `List [ `String "Hosted"; `String name ]
                   | Agents_board -> `String "AgentsBoard"
                   | Gallery -> `String "Gallery"
                   | Projects -> `String "Projects")
                 t.center);
          ] );
      ("foot", strings t.foot);
      ("left", dock t.left);
      ("rail", strings t.rail);
      ("right", dock t.right);
    ]

let module_name ~pack ~name =
  let camel words = String.concat "" (List.map String.capitalize_ascii (List.filter (fun word -> word <> "") words)) in
  let words text =
    String.split_on_char ' '
      (String.map (fun char -> match char with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> char | _ -> ' ') text)
  in
  camel (words pack) ^ "Layout" ^ match camel (words name) with "" -> "Saved" | named -> named

let to_elm ~pack ~name t =
  let quoted text =
    let buffer = Buffer.create (String.length text + 2) in
    Buffer.add_char buffer '"';
    String.iter
      (fun char ->
        match char with
        | '"' -> Buffer.add_string buffer "\\\""
        | '\\' -> Buffer.add_string buffer "\\\\"
        | '\n' -> Buffer.add_string buffer "\\n"
        | '\r' -> Buffer.add_string buffer "\\r"
        | '\t' -> Buffer.add_string buffer "\\t"
        | char when Char.code char < 0x20 || Char.code char = 0x7f -> Buffer.add_string buffer (Printf.sprintf "\\u{%04X}" (Char.code char))
        | char -> Buffer.add_char buffer char)
      text;
    Buffer.add_char buffer '"';
    Buffer.contents buffer
  in
  let strings items = match items with [] -> "[]" | items -> "[ " ^ String.concat ", " (List.map quoted items) ^ " ]" in
  let number value = if value < 0 then Printf.sprintf "(%d)" value else string_of_int value in
  let rec grid = function
    | Stack (before, shown, after) -> Printf.sprintf "Stack %s %s %s" (strings before) (quoted shown) (strings after)
    | Split (axis, first, second, rest) ->
        let part (weight, inner) = Printf.sprintf "( %s, %s )" (number weight) (grid inner) in
        Printf.sprintf "Split %s %s %s %s"
          (match axis with Across -> "Widget.Across" | Down -> "Widget.Down")
          (part first) (part second)
          (match rest with [] -> "[]" | rest -> "[ " ^ String.concat ", " (List.map part rest) ^ " ]")
  in
  let dock (dock : dock) =
    Printf.sprintf "{ grid = %s, size = %s, shown = %s }"
      (Option.fold ~none:"Nothing" ~some:(fun inner -> "Just (" ^ grid inner ^ ")") dock.grid)
      (number dock.size)
      (match dock.shown with Shown -> "Shown" | Hidden -> "Hidden")
  in
  let reference = function
    | File path -> "File " ^ quoted path
    | Line (path, line) -> Printf.sprintf "Line %s %s" (quoted path) (number line)
    | Review diff -> "Review " ^ quoted diff
    | Hosted widget -> "Hosted " ^ quoted widget
    | Agents_board -> "AgentsBoard"
    | Gallery -> "Gallery"
    | Projects -> "Projects"
  in
  String.concat "\n"
    [
      Printf.sprintf "module %s exposing (layout, main)" (module_name ~pack ~name);
      "";
      Printf.sprintf "{-| The layout %s of the %s pack, saved from your arrangement as code. Edit it like any Elm: the" (quoted name) pack;
      "pack's own layout of the same name gives way to it, and deleting this file brings the pack's back.";
      "-}";
      "";
      "import Action exposing (Ref(..))";
      "import Desktop exposing (Center(..), Grid(..), Shown(..))";
      "import Live";
      "import Widget";
      "";
      "";
      "type Msg";
      "    = Kept";
      "";
      "";
      "main : Live.Program () Msg (Desktop.Desktop Msg)";
      "main =";
      "    Live.program";
      "        { init = ( (), Cmd.none )";
      "        , update = \\_ model -> ( model, Cmd.none )";
      "        , view = \\_ -> { views = [], layouts = [ layout ], status = [], header = [] }";
      "        , subscriptions = \\_ -> Sub.none";
      "        }";
      "";
      "";
      "layout : Desktop.Layout";
      "layout =";
      Printf.sprintf "    { name = %s" (quoted name);
      "    , frame =";
      Printf.sprintf "        { rail = %s" (strings t.rail);
      Printf.sprintf "        , foot = %s" (strings t.foot);
      Printf.sprintf "        , left = %s" (dock t.left);
      Printf.sprintf "        , right = %s" (dock t.right);
      Printf.sprintf "        , bottom = %s" (dock t.bottom);
      Printf.sprintf "        , center = Documents %s" (match t.center with [] -> "[]" | refs -> "[ " ^ String.concat ", " (List.map reference refs) ^ " ]");
      "        }";
      "    }";
      "";
    ]
