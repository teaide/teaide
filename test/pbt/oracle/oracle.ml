let payload reply = Yojson.Safe.Util.(Protocol.inbound_to_json (Replied reply) |> member "reply" |> member "payload")

let answer : Yojson.Safe.t -> Yojson.Safe.t = function
  | `Assoc [ ("diff", `List [ `String old; `String new_ ]) ] ->
      let edits = Wire.diff (Yojson.Safe.from_string old) (Yojson.Safe.from_string new_) in
      payload (Display_frame { surface = Widget_id "w"; version = 1; base = 1; edits = `List (List.map Wire.edit_json edits) })
  | `Assoc [ ("position", `List [ `String text; `Int line; `Int column ]) ] ->
      (Lsp_json.position_to_json (Lsp_text.position (Lsp_text.of_string text) { line; column }) :> Yojson.Safe.t)
  | `Assoc [ ("place", `List [ `String text; `Int line; `Int character ]) ] ->
      let { Lsp_text.line; column } =
        Lsp_text.place (Lsp_text.of_string text) { Lsp_json.line; character }
      in
      `Assoc [ ("line", `Int line); ("column", `Int column) ]
  | `Assoc [ ("room", `String text) ] ->
      let project = Filename.temp_dir "teaide-pbt" "" in
      Out_channel.with_open_bin (Filename.concat project "shared.txt") (fun channel -> Out_channel.output_string channel text);
      let doc = Result.get_ok (Collab.Doc.parse (Workspace.at project) ("file:shared.txt@" ^ Workspace.version text)) in
      let dir = Filename.concat project "rooms" in
      Collab.Room.close (Result.get_ok (Collab.Room.open_ ~dir doc));
      let store = Result.get_ok (Collab.Store.open_ ~dir doc) in
      let updates = Collab.Store.updates store in
      ignore (Sys.command ("rm -rf " ^ Filename.quote project));
      `List (List.map (fun update -> `String (Base64.encode_string (Collab.Update.to_string update))) updates)
  | `Assoc [ ("relay", `List updates) ] ->
      let dir = Filename.temp_dir "teaide-pbt" "" in
      let store = Result.get_ok (Collab.Store.open_ ~dir Collab.Doc.Session) in
      List.iter
        (function
          | `String encoded -> (
              match Collab.Update.of_wire (Base64.decode_exn encoded) with
              | Collab.Update.Changes update -> Result.get_ok (Collab.Store.append store update)
              | Collab.Update.Nothing -> ())
          | _ -> ())
        updates;
      Collab.Store.close store;
      let reopened = Result.get_ok (Collab.Store.open_ ~dir Collab.Doc.Session) in
      let answer =
        `Assoc
          [
            ("covered", `String (Base64.encode_string (Collab.State_vector.encode (Collab.Store.state_vector reopened))));
            ( "updates",
              `List
                (List.map
                   (fun update -> `String (Base64.encode_string (Collab.Update.to_string update)))
                   (Collab.Store.updates reopened)) );
          ]
      in
      ignore (Sys.command ("rm -rf " ^ Filename.quote dir));
      answer
  | request -> `Assoc [ ("unknown", request) ]

let () =
  In_channel.input_lines stdin
  |> List.iter (fun line -> print_endline (Yojson.Safe.to_string (answer (Yojson.Safe.from_string line))))
