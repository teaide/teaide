open Jsonkit.Primitives

module Wire = struct
  type item = {
    id : string;
    kind : string; [@key "type"]
    text : string;
    color : string;
    x : int;
    y : int;
    width : int;
    height : int;
    parent : string;
  }
  [@@deriving to_json]

  type board = { id : string; name : string } [@@deriving to_json]
  type boards = { boards : board list } [@@deriving to_json]
  type contents = { name : string; items : item list } [@@deriving to_json]
end

let miro { World.Miro.boards; items } =
  let items = ref items in
  let item (_, id, kind, text, color, x, y, width, height, parent) : Wire.item =
    { id; kind; text; color; x; y; width; height; parent }
  in
  [
    {
      By_fields.name = "board_list";
      about = "Boards.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (Wire.boards_to_json { boards = List.map (fun (id, name) : Wire.board -> { id; name }) boards } :> Yojson.Safe.t));
    };
    {
      name = "board_list_items";
      about = "Stickies, frames and text on a board, with coordinates.";
      access = Tool.Reads;
      fields = [ By_fields.required "board_id" `String "Board id" ];
      run =
        (fun arguments ->
          Result.map
            (fun board ->
              (Wire.contents_to_json
                 {
                   name = Option.value ~default:"" (List.assoc_opt board boards);
                   items = List.filter_map (fun ((b, _, _, _, _, _, _, _, _, _) as i) -> if b = board then Some (item i) else None) !items;
                 }
                :> Yojson.Safe.t))
            (By_fields.given arguments "board_id"));
    };
    {
      name = "board_create_sticky";
      about = "Add a sticky note to a board.";
      access = Tool.Changes;
      fields =
        [
          By_fields.required "board_id" `String "Board id";
          By_fields.required "text" `String "Text";
          By_fields.optional "color" `String "yellow, green, red, blue";
        ];
      run =
        (fun arguments ->
          Result.bind (By_fields.given arguments "board_id") (fun board ->
              Result.map
                (fun text ->
                  let count = List.length !items in
                  let sticky =
                    ( board,
                      "n" ^ string_of_int count,
                      "sticky",
                      text,
                      Option.value ~default:"yellow" (By_fields.text arguments "color"),
                      40 * (count mod 10),
                      460,
                      120,
                      90,
                      "" )
                  in
                  items := !items @ [ sticky ];
                  (Wire.item_to_json (item sticky) :> Yojson.Safe.t))
                (By_fields.given arguments "text")));
    };
  ]

let servers (world : World.t) : (string * (unit -> By_fields.t list)) list =
  [
    ("miro", fun () -> miro world.World.miro);
    ("sentry", fun () -> Demo_sentry.tools world.World.sentry);
    ("notion", fun () -> Demo_notion.tools world.World.notion);
  ]
