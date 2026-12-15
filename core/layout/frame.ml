open Jsonkit.Primitives

type axis = Across | Down [@@deriving to_json] [@@compact_variants]
type grid = Split of axis * (int * grid) * (int * grid) * (int * grid) list | Stack of string list * string * string list
[@@deriving to_json] [@@compact_variants]
type shown = Shown | Hidden [@@deriving to_json] [@@compact_variants]
type dock = { grid : grid option; size : int; shown : shown }
type ref_ = File of string | Line of string * int | Review of string | Newest_review [@name "NewestReview"] | Hosted of string
  | Agents_board [@name "AgentsBoard"] | Gallery | Projects | Store
[@@deriving to_json] [@@compact_variants]
type tiler = Dwindle | Master | Even [@@deriving to_json] [@@compact_variants]
type tiling = Tiled of tiler * axis | Monocle of tiler * axis [@@deriving to_json] [@@compact_variants]
type tile = View_tile of string [@name "ViewTile"] | Document_tile of ref_ [@name "DocumentTile"] [@@deriving to_json] [@@compact_variants]
type kind = Files | Reviews | Screens | Places [@@deriving to_json] [@@compact_variants]
type space = { name : string; takes : kind list; tiles : tile list; tiling : tiling } [@@deriving to_json]
type size = Small | Medium | Wide | Large [@@deriving to_json] [@@compact_variants]
type pin =
  | View_pin of string [@name "ViewPin"]
  | Document_pin of ref_ [@name "DocumentPin"]
  | Command_pin of string [@name "CommandPin"]
  | Agent_pin of string [@name "AgentPin"]
  | Thread_pin of string [@name "ThreadPin"]
  | Integration_pin of string [@name "IntegrationPin"]
[@@deriving to_json] [@@compact_variants]
type pinned = { pin : pin; size : size } [@@deriving to_json]
type group = { name : string; tiles : pinned list } [@@deriving to_json]

module Page = struct
  type t = pinned list

  let of_pinned widgets =
    let spots = List.concat_map (fun y -> List.map (fun x -> (x, y)) [ 0; 1; 2; 3 ]) [ 0; 1; 2 ] in
    let covered (x, y) size =
      let wide, high = match size with Small -> (1, 1) | Medium -> (1, 2) | Wide -> (2, 1) | Large -> (2, 2) in
      List.concat_map (fun down -> List.init wide (fun across -> (x + across, y + down))) (List.init high Fun.id)
    in
    let placed taken pinned =
      Option.bind taken (fun cells ->
          Option.map
            (fun more -> more @ cells)
            (List.find_opt (List.for_all (fun (x, y) -> x < 4 && y < 3 && not (List.mem (x, y) cells))) (List.map (fun spot -> covered spot pinned.size) spots)))
    in
    Option.map (fun _ -> widgets) (List.fold_left placed (Some []) widgets)

  type wire = Page of pinned list [@@deriving to_json] [@@compact_variants]

  let to_json page = wire_to_json (Page page)
  let pinned t = t
end

type home = { dock : pin list; pages : Page.t list } [@@deriving to_json]
type center = Documents of ref_ list | Welcome of string | Canvas of string | Tiles of space list | Start of group list | Home of home
[@@deriving to_json] [@@compact_variants]
type t = { rail : string list; foot : string list; left : dock; right : dock; bottom : dock; center : center }
type error = Misshaped of { part : string; found : string }

let ref_of_wire json =
  let misshaped part found = Error (`Frame (Misshaped { part; found = Yojson.Safe.to_string found })) in
  let text part = function `String value -> Ok value | other -> misshaped part other in
  match json with
  | `List [ `String "File"; path ] -> Result.map (fun path -> File path) (text "a file" path)
  | `List [ `String "Line"; path; `Int line ] -> Result.map (fun path -> Line (path, line)) (text "a file" path)
  | `List [ `String "Review"; diff ] -> Result.map (fun diff -> Review diff) (text "a review" diff)
  | `List [ `String "Hosted"; name ] -> Result.map (fun name -> Hosted name) (text "a widget" name)
  | `String "NewestReview" -> Ok Newest_review
  | `String "AgentsBoard" -> Ok Agents_board
  | `String "Gallery" -> Ok Gallery
  | `String "Projects" -> Ok Projects
  | `String "Store" -> Ok Store
  | other -> misshaped "a document" other

module Read = struct
  let absent = Derived.Foreign.of_json `Null

  type dock = {
    grid : Derived.Foreign.t; [@default absent]
    size : Derived.Foreign.t; [@default absent]
    shown : Derived.Foreign.t; [@default absent]
  }
  [@@deriving of_json]

  type space = {
    name : Derived.Foreign.t; [@default absent]
    tiling : Derived.Foreign.t; [@default absent]
    tiles : Derived.Foreign.t; [@default absent]
    takes : Derived.Foreign.t; [@default absent]
  }
  [@@deriving of_json]

  type pinned = { pin : Derived.Foreign.t; [@default absent] size : Derived.Foreign.t [@default absent] } [@@deriving of_json]
  type group = { name : Derived.Foreign.t; [@default absent] tiles : Derived.Foreign.t [@default absent] } [@@deriving of_json]
  type home = { dock : Derived.Foreign.t; [@default absent] pages : Derived.Foreign.t [@default absent] } [@@deriving of_json]

  type frame = {
    rail : Derived.Foreign.t; [@default absent]
    foot : Derived.Foreign.t; [@default absent]
    left : Derived.Foreign.t; [@default absent]
    right : Derived.Foreign.t; [@default absent]
    bottom : Derived.Foreign.t; [@default absent]
    center : Derived.Foreign.t; [@default absent]
  }
  [@@deriving of_json]
end

module Write = struct
  type 'a maybe = Nothing | Just of 'a [@@deriving to_json] [@@compact_variants]
  type dock = { grid : grid maybe; shown : shown; size : int } [@@deriving to_json]
  type frame = { bottom : dock; center : center; foot : string list; left : dock; rail : string list; right : dock } [@@deriving to_json]
end

let of_wire json =
  let misshaped part found = Error (`Frame (Misshaped { part; found = Yojson.Safe.to_string found })) in
  let ( let* ) = Result.bind in
  let read part decoder json = Result.map_error (fun _ -> `Frame (Misshaped { part; found = "null" })) (Derived.read decoder json) in
  let at json = Derived.Foreign.given json in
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
    let* input = read "a dock's grid" Read.dock_of_json json in
    Result.bind
      (match at input.grid with
      | `String "Nothing" -> Ok None
      | `List [ `String "Just"; inner ] -> Result.map Option.some (grid inner)
      | other -> misshaped "a dock's grid" other)
      (fun grid ->
        Result.bind (number "a dock's size" (at input.size)) (fun size ->
            Result.map
              (fun shown -> { grid; size; shown })
              (match at input.shown with `String "Shown" -> Ok Shown | `String "Hidden" -> Ok Hidden | other -> misshaped "a dock's shown" other)))
  in
  let reference = ref_of_wire in
  let axis_of = function `String "Across" -> Ok Across | `String "Down" -> Ok Down | other -> misshaped "an axis" other in
  let tiler = function `String "Dwindle" -> Ok Dwindle | `String "Master" -> Ok Master | `String "Even" -> Ok Even | other -> misshaped "a tiler" other in
  let space json =
    let* input = read "a workspace's name" Read.space_of_json json in
    Result.bind (text "a workspace's name" (at input.name)) (fun name ->
        Result.bind
          (match at input.tiling with
          | `List [ `String "Tiled"; laid; axis ] -> Result.bind (tiler laid) (fun laid -> Result.map (fun axis -> Tiled (laid, axis)) (axis_of axis))
          | `List [ `String "Monocle"; laid; axis ] -> Result.bind (tiler laid) (fun laid -> Result.map (fun axis -> Monocle (laid, axis)) (axis_of axis))
          | other -> misshaped "a workspace's tiling" other)
          (fun tiling ->
            Result.bind
              (listed "a workspace's tiles"
                 (function
                   | `List [ `String "ViewTile"; `String view ] -> Ok (View_tile view)
                   | `List [ `String "DocumentTile"; ref_ ] -> Result.map (fun ref_ -> Document_tile ref_) (reference ref_)
                   | other -> misshaped "a tile" other)
                 (at input.tiles))
              (fun tiles ->
                Result.map
                  (fun takes -> { name; tiling; tiles; takes })
                  (listed "what a workspace takes"
                     (function
                       | `String "Files" -> Ok Files
                       | `String "Reviews" -> Ok Reviews
                       | `String "Screens" -> Ok Screens
                       | `String "Places" -> Ok Places
                       | other -> misshaped "a kind" other)
                     (at input.takes)))))
  in
  let pin = function
    | `List [ `String "ViewPin"; `String view ] -> Ok (View_pin view)
    | `List [ `String "DocumentPin"; ref_ ] -> Result.map (fun ref_ -> Document_pin ref_) (reference ref_)
    | `List [ `String "CommandPin"; `String command ] -> Ok (Command_pin command)
    | `List [ `String "AgentPin"; `String goal ] -> Ok (Agent_pin goal)
    | `List [ `String "ThreadPin"; `String thread ] -> Ok (Thread_pin thread)
    | `List [ `String "IntegrationPin"; `String integration ] -> Ok (Integration_pin integration)
    | other -> misshaped "a pin" other
  in
  let pinned json =
    let* input = read "a pin" Read.pinned_of_json json in
    Result.bind (pin (at input.pin)) (fun pin ->
        Result.map
          (fun size -> { pin; size })
          (match at input.size with
          | `String "Small" -> Ok Small
          | `String "Medium" -> Ok Medium
          | `String "Wide" -> Ok Wide
          | `String "Large" -> Ok Large
          | other -> misshaped "a tile's size" other))
  in
  let group json =
    let* input = read "a group's name" Read.group_of_json json in
    Result.bind (text "a group's name" (at input.name)) (fun name ->
        Result.map (fun tiles -> { name; tiles }) (listed "a group's tiles" pinned (at input.tiles)))
  in
  let home json =
    let* input = read "the dock" Read.home_of_json json in
    Result.bind (listed "the dock" pin (at input.dock)) (fun dock ->
        Result.map
          (fun pages -> { dock; pages })
          (listed "the home pages"
             (function
               | `List [ `String "Page"; widgets ] as found ->
                   Result.bind (listed "a home page" pinned widgets) (fun widgets ->
                       Option.fold ~none:(misshaped "a home page within its cells" found) ~some:Result.ok (Page.of_pinned widgets))
               | other -> misshaped "a home page" other)
             (at input.pages)))
  in
  let* input = read "the rail" Read.frame_of_json json in
  Result.bind (listed "the rail" (text "a view") (at input.rail)) (fun rail ->
      Result.bind (listed "the rail's foot" (text "a view") (at input.foot)) (fun foot ->
          Result.bind (dock (at input.left)) (fun left ->
              Result.bind (dock (at input.right)) (fun right ->
                  Result.bind (dock (at input.bottom)) (fun bottom ->
                      Result.map
                        (fun center -> { rail; foot; left; right; bottom; center })
                        (match at input.center with
                        | `List [ `String "Documents"; refs ] -> Result.map (fun refs -> Documents refs) (listed "the documents" reference refs)
                        | `List [ `String "Welcome"; `String view ] -> Ok (Welcome view)
                        | `List [ `String "Canvas"; `String view ] -> Ok (Canvas view)
                        | `List [ `String "Tiles"; spaces ] -> Result.map (fun spaces -> Tiles spaces) (listed "the workspaces" space spaces)
                        | `List [ `String "Start"; groups ] -> Result.map (fun groups -> Start groups) (listed "the start screen's groups" group groups)
                        | `List [ `String "Home"; screen ] -> Result.map (fun screen -> Home screen) (home screen)
                        | other -> misshaped "the centre" other))))))

let to_wire t =
  let dock (dock : dock) : Write.dock =
    { grid = (match dock.grid with None -> Nothing | Some grid -> Just grid); shown = dock.shown; size = dock.size }
  in
  (Write.frame_to_json { bottom = dock t.bottom; center = t.center; foot = t.foot; left = dock t.left; rail = t.rail; right = dock t.right }
   :> Yojson.Safe.t)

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
    | Newest_review -> "NewestReview"
    | Hosted widget -> "Hosted " ^ quoted widget
    | Agents_board -> "AgentsBoard"
    | Gallery -> "Gallery"
    | Projects -> "Projects"
    | Store -> "Store"
  in
  let listed items = match items with [] -> "[]" | items -> "[ " ^ String.concat ", " items ^ " ]" in
  let pin = function
    | View_pin view -> "ViewPin " ^ quoted view
    | Document_pin ref_ -> "DocumentPin (" ^ reference ref_ ^ ")"
    | Command_pin command -> "CommandPin " ^ quoted command
    | Agent_pin goal -> "AgentPin " ^ quoted goal
    | Thread_pin thread -> "ThreadPin " ^ quoted thread
    | Integration_pin integration -> "IntegrationPin " ^ quoted integration
  in
  let pinned pinned =
    Printf.sprintf "{ pin = %s, size = %s }" (pin pinned.pin)
      (match pinned.size with Small -> "Widget.Small" | Medium -> "Widget.Medium" | Wide -> "Widget.Wide" | Large -> "Widget.Large")
  in
  let center =
    match t.center with
    | Documents refs -> "Documents " ^ listed (List.map reference refs)
    | Welcome view -> "Welcome " ^ quoted view
    | Canvas view -> "Canvas " ^ quoted view
    | Tiles spaces ->
        let tiler = function Dwindle -> "Dwindle" | Master -> "Master" | Even -> "Even" in
        let axis = function Across -> "Widget.Across" | Down -> "Widget.Down" in
        "Tiles\n            "
        ^ (match spaces with [] -> "[]" | _ -> "[ " ^ String.concat "\n            , " (List.map (fun (space : space) ->
              Printf.sprintf "{ name = %s, tiling = %s, tiles = %s, takes = %s }" (quoted space.name)
                (match space.tiling with Tiled (laid, along) -> Printf.sprintf "Tiled %s %s" (tiler laid) (axis along) | Monocle (laid, along) -> Printf.sprintf "Monocle %s %s" (tiler laid) (axis along))
                (listed (List.map (function View_tile view -> "ViewTile " ^ quoted view | Document_tile ref_ -> "DocumentTile (" ^ reference ref_ ^ ")") space.tiles))
                (listed (List.map (function Files -> "Files" | Reviews -> "Reviews" | Screens -> "Screens" | Places -> "Places") space.takes))) spaces) ^ "\n            ]")
    | Start groups ->
        "Start\n            "
        ^ (match groups with [] -> "[]" | _ -> "[ " ^ String.concat "\n            , " (List.map (fun group -> Printf.sprintf "{ name = %s, tiles = %s }" (quoted group.name) (listed (List.map pinned group.tiles))) groups) ^ "\n            ]")
    | Home screen ->
        Printf.sprintf "Home\n            { dock = %s\n            , pages = List.filterMap Desktop.page %s\n            }" (listed (List.map pin screen.dock))
          (listed (List.map (fun page -> listed (List.map pinned (Page.pinned page))) screen.pages))
  in
  String.concat "\n"
    [
      Printf.sprintf "module %s exposing (layer, layout)" (module_name ~pack ~name);
      "";
      Printf.sprintf "{-| The layout %s over the %s pack, saved from your arrangement as code: a layer of your workspace" (quoted name) pack;
      "program. Edit it like any Elm: the layout of the same name below it gives way to it, and deleting this file brings that";
      "one back.";
      "-}";
      "";
      "import Action exposing (Ref(..), Tiler(..))";
      "import Desktop exposing (Center(..), Grid(..), Kind(..), Pin(..), Shown(..), Tile(..), Tiling(..))";
      "import Layer";
      "import Widget";
      "";
      "";
      "layer : Layer.Layer msg";
      "layer =";
      Printf.sprintf "    Layer.make %s (\\_ desktop -> Layer.withLayout layout desktop)" (quoted ("Layout " ^ name));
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
      Printf.sprintf "        , center = %s" center;
      "        }";
      "    }";
      "";
    ]
