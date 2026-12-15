let miro { World.Miro.boards; items } =
  let items = ref items in
  let item (_, id, kind, text, color, x, y, width, height, parent) =
    `Assoc
      [
        ("id", `String id);
        ("type", `String kind);
        ("text", `String text);
        ("color", `String color);
        ("x", `Int x);
        ("y", `Int y);
        ("width", `Int width);
        ("height", `Int height);
        ("parent", `String parent);
      ]
  in
  [
    {
      By_fields.name = "board_list";
      about = "Boards.";
      access = Tool.Reads;
      fields = [];
      run = (fun _ -> Ok (`Assoc [ ("boards", `List (List.map (fun (id, name) -> `Assoc [ ("id", `String id); ("name", `String name) ]) boards)) ]));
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
              `Assoc
                [
                  ("name", `String (Option.value ~default:"" (List.assoc_opt board boards)));
                  ("items", `List (List.filter_map (fun ((b, _, _, _, _, _, _, _, _, _) as i) -> if b = board then Some (item i) else None) !items));
                ])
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
                  item sticky)
                (By_fields.given arguments "text")));
    };
  ]

let servers (world : World.t) : (string * (unit -> By_fields.t list)) list =
  [
    ("miro", fun () -> miro world.World.miro);
    ("sentry", fun () -> Demo_sentry.tools world.World.sentry);
    ("notion", fun () -> Demo_notion.tools world.World.notion);
  ]
