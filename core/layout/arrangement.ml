module Names = Map.Make (String)
module Files = Set.Make (String)

(** What one named layout keeps for the person. *)
type sheet = {
  sizes : int Names.t Names.t;  (** By split, by pane. *)
  shown : Protocol.layout_fold Names.t;  (** By pane or dock. *)
  picks : string Names.t;  (** The item a stack or a rail shows, by its key. *)
  marks : Files.t Names.t;  (** The files marked as viewed, by review. *)
  placed : Protocol.layout_place Names.t;  (** Where the person put a view, by its id. *)
  maximized : Protocol.frame_pane option;
  tiled : Protocol.tile_tiling option;  (** A tiled centre's workspaces. *)
  start : Protocol.start_screen option;  (** A start screen's groups of tiles. *)
  home : Protocol.home_edits option;  (** The widgets the person took off a home screen and put on it. *)
}

type sheets = sheet Names.t
type documents = { groups : Protocol.tab_group list; focused : int }
type routed = Sheets of (sheets -> sheets) | Documents of documents

let no_sheets = Names.empty
let route ~layout (change : Protocol.layout_change) =
  let blank = { sizes = Names.empty; shown = Names.empty; picks = Names.empty; marks = Names.empty; placed = Names.empty; maximized = None; tiled = None; start = None; home = None } in
  let changed change = Sheets (Names.update layout (fun sheet -> Some (change (Option.value ~default:blank sheet)))) in
  match change with
  | Layout_resized { split; sizes } ->
      changed (fun sheet ->
          {
            sheet with
            sizes =
              Names.add split
                (List.fold_left (fun panes (size : Protocol.pane_size) -> Names.add size.pane (max 0 size.size) panes) Names.empty sizes)
                sheet.sizes;
          })
  | Layout_folded { pane; fold } -> changed (fun sheet -> { sheet with shown = Names.add pane fold sheet.shown })
  | Layout_picked { host; item } -> changed (fun sheet -> { sheet with picks = Names.add host item sheet.picks })
  | Layout_marked { review; file; mark } ->
      changed (fun sheet ->
          {
            sheet with
            marks =
              Names.update review
                (fun files ->
                  let files = Option.value ~default:Files.empty files in
                  Some (match mark with File_viewed -> Files.add file files | File_unviewed -> Files.remove file files))
                sheet.marks;
          })
  | Layout_placed { view; place = Placed_in_stack { stack; index } } ->
      changed (fun sheet -> { sheet with placed = Names.add view (Protocol.Placed_in_stack { stack; index = max 0 index }) sheet.placed })
  | Layout_placed { view; place = Placed_floating { x; y; width; height } } ->
      changed (fun sheet ->
          { sheet with placed = Names.add view (Protocol.Placed_floating { x; y; width = max 1 width; height = max 1 height }) sheet.placed })
  | Layout_unplaced { view } -> changed (fun sheet -> { sheet with placed = Names.remove view sheet.placed })
  | Layout_maximized { pane } -> changed (fun sheet -> { sheet with maximized = Some pane })
  | Layout_restored -> changed (fun sheet -> { sheet with maximized = None })
  | Layout_reset -> changed (fun sheet -> { blank with marks = sheet.marks })
  | Layout_tiled { spaces; current } ->
      let spaces =
        List.rev
          (snd
             (List.fold_left
                (fun (seen, kept) (space : Protocol.tile_space) ->
                  if space.space < 1 || space.space > 9 || List.exists (fun (other : Protocol.tile_space) -> other.space = space.space) kept then (seen, kept)
                  else
                    let tiles = List.rev (List.fold_left (fun tiles tile -> if List.mem tile seen || List.mem tile tiles then tiles else tile :: tiles) [] space.tiles) in
                    (seen @ tiles, { space with tiles; focus = max 0 (min space.focus (List.length tiles - 1)) } :: kept))
                ([], []) spaces))
      in
      changed (fun sheet -> { sheet with tiled = Some { spaces; current = max 1 (min 9 current) } })
  | Layout_start { groups } ->
      let groups =
        List.rev
          (snd
             (List.fold_left
                (fun (seen, kept) (group : Protocol.start_group) ->
                  let seen, tiles =
                    List.fold_left
                      (fun (seen, tiles) (tile : Protocol.start_tile) -> if List.mem tile.key seen then (seen, tiles) else (tile.key :: seen, tile :: tiles))
                      (seen, []) group.tiles
                  in
                  match tiles with [] -> (seen, kept) | tiles -> (seen, { group with tiles = List.rev tiles } :: kept))
                ([], []) groups))
      in
      changed (fun sheet -> { sheet with start = Some { groups } })
  | Layout_home { hidden; added } ->
      let once keys = List.rev (List.fold_left (fun kept key -> if List.mem key kept then kept else key :: kept) [] keys) in
      let hidden = once hidden in
      let added =
        List.rev
          (List.fold_left
             (fun kept (tile : Protocol.start_tile) -> if List.mem tile.key hidden || List.exists (fun (other : Protocol.start_tile) -> other.key = tile.key) kept then kept else tile :: kept)
             [] added)
      in
      changed (fun sheet -> { sheet with home = Some { hidden; added } })
  | Layout_arranged { groups; focused } ->
      let once tabs = List.rev (List.fold_left (fun kept tab -> if List.mem tab kept then kept else tab :: kept) [] tabs) in
      let groups =
        List.filter_map
          (fun (group : Protocol.tab_group) ->
            match once group.tabs with
            | [] -> None
            | first :: _ as tabs -> Some { Protocol.tabs; active = (if List.mem group.active tabs then group.active else first) })
          groups
      in
      Documents { groups; focused = max 0 (min focused (List.length groups - 1)) }

let protocol_of_sheets sheets =
  List.map
    (fun (name, sheet) : Protocol.layout_sheet ->
      {
        name;
        sizes =
          List.map
            (fun (split, panes) : Protocol.split_sizes ->
              { split; panes = List.map (fun (pane, size) : Protocol.pane_size -> { pane; size }) (Names.bindings panes) })
            (Names.bindings sheet.sizes);
        shown = List.map (fun (pane, fold) : Protocol.pane_shown -> { pane; fold }) (Names.bindings sheet.shown);
        picks = List.map (fun (host, item) : Protocol.stack_pick -> { host; item }) (Names.bindings sheet.picks);
        marks = List.map (fun (review, files) : Protocol.review_marks -> { review; files = Files.elements files }) (Names.bindings sheet.marks);
        placed = List.map (fun (view, place) : Protocol.view_place -> { view; place }) (Names.bindings sheet.placed);
        maximized = sheet.maximized;
        tiled = sheet.tiled;
        start = sheet.start;
        home = sheet.home;
      })
    (Names.bindings sheets)

let loaded sheets documents =
  Protocol.Arrangement_loaded
    {
      sheets = protocol_of_sheets sheets;
      documents = Option.map (fun (documents : documents) : Protocol.tab_documents -> { groups = documents.groups; focused = documents.focused }) documents;
    }

let sheets_json sheets = `List (List.map Protocol.layout_sheet_to_json (protocol_of_sheets sheets))

let sheets_of_json json =
  let sheet_of_protocol (sheet : Protocol.layout_sheet) =
    ( sheet.name,
      {
        sizes =
          List.fold_left
            (fun found (split : Protocol.split_sizes) ->
              Names.add split.split (List.fold_left (fun panes (size : Protocol.pane_size) -> Names.add size.pane size.size panes) Names.empty split.panes) found)
            Names.empty sheet.sizes;
        shown = List.fold_left (fun found (pane : Protocol.pane_shown) -> Names.add pane.pane pane.fold found) Names.empty sheet.shown;
        picks = List.fold_left (fun found (pick : Protocol.stack_pick) -> Names.add pick.host pick.item found) Names.empty sheet.picks;
        marks = List.fold_left (fun found (marks : Protocol.review_marks) -> Names.add marks.review (Files.of_list marks.files) found) Names.empty sheet.marks;
        placed = List.fold_left (fun found (place : Protocol.view_place) -> Names.add place.view place.place found) Names.empty sheet.placed;
        maximized = sheet.maximized;
        tiled = sheet.tiled;
        start = sheet.start;
        home = sheet.home;
      } )
  in
  match json with
  | `List items ->
      List.fold_left
        (fun found item -> Result.bind found (fun sheets -> Result.map (fun sheet -> sheet :: sheets) (Protocol.layout_sheet_of_json item)))
        (Ok []) items
      |> Result.map
           (List.fold_left
              (fun found sheet ->
                let name, kept = sheet_of_protocol sheet in
                Names.add name kept found)
              Names.empty)
  | other -> Error (`Protocol (Protocol.Mismatch { expected = "a list of sheets"; got = Yojson.Safe.to_string other }))

let documents_json (documents : documents) = Protocol.tab_documents_to_json { groups = documents.groups; focused = documents.focused }

let documents_of_json json =
  Result.map (fun (read : Protocol.tab_documents) -> { groups = read.groups; focused = read.focused }) (Protocol.tab_documents_of_json json)

let equal_sheets =
  Names.equal (fun a b ->
      Names.equal (Names.equal Int.equal) a.sizes b.sizes
      && Names.equal ( = ) a.shown b.shown
      && Names.equal String.equal a.picks b.picks
      && Names.equal Files.equal a.marks b.marks
      && Names.equal ( = ) a.placed b.placed
      && a.maximized = b.maximized
      && a.tiled = b.tiled
      && a.start = b.start
      && a.home = b.home)

let picks sheets ~layout = Option.fold ~none:[] ~some:(fun sheet -> Names.bindings sheet.picks) (Names.find_opt layout sheets)

let rebuilt sheets ~layout =
  Option.fold ~none:[]
    ~some:(fun sheet ->
      List.map
        (fun (split, panes) -> Protocol.Layout_resized { split; sizes = List.map (fun (pane, size) : Protocol.pane_size -> { pane; size }) (Names.bindings panes) })
        (Names.bindings sheet.sizes)
      @ List.map (fun (pane, fold) -> Protocol.Layout_folded { pane; fold }) (Names.bindings sheet.shown)
      @ List.map (fun (host, item) -> Protocol.Layout_picked { host; item }) (Names.bindings sheet.picks)
      @ List.concat_map
          (fun (review, files) -> List.map (fun file -> Protocol.Layout_marked { review; file; mark = File_viewed }) (Files.elements files))
          (Names.bindings sheet.marks)
      @ List.map (fun (view, place) -> Protocol.Layout_placed { view; place }) (Names.bindings sheet.placed)
      @ Option.fold ~none:[] ~some:(fun pane -> [ Protocol.Layout_maximized { pane } ]) sheet.maximized
      @ Option.fold ~none:[] ~some:(fun (tiled : Protocol.tile_tiling) -> [ Protocol.Layout_tiled { spaces = tiled.spaces; current = tiled.current } ]) sheet.tiled
      @ Option.fold ~none:[] ~some:(fun (start : Protocol.start_screen) -> [ Protocol.Layout_start { groups = start.groups } ]) sheet.start
      @ Option.fold ~none:[] ~some:(fun (home : Protocol.home_edits) -> [ Protocol.Layout_home { hidden = home.hidden; added = home.added } ]) sheet.home)
    (Names.find_opt layout sheets)

let restoring ~before ~after =
  let named = Names.union (fun _ kept _ -> Some kept) (Names.map ignore before) (Names.map ignore after) in
  List.filter_map
    (fun (layout, ()) ->
      let was = Names.find_opt layout before and now = Names.find_opt layout after in
      let unpicked =
        List.filter_map
          (fun (host, _) -> Option.fold ~none:(Some (Protocol.Layout_picked { host; item = "" })) ~some:(fun _ -> None) (List.assoc_opt host (picks before ~layout)))
          (picks after ~layout)
      in
      let unmarked =
        Option.fold ~none:[]
          ~some:(fun (sheet : sheet) ->
            List.concat_map
              (fun (review, files) ->
                List.filter_map
                  (fun file ->
                    Option.fold ~none:(Some (Protocol.Layout_marked { review; file; mark = File_unviewed })) ~some:(fun _ -> None)
                      (Option.bind was (fun (old : sheet) -> Option.bind (Names.find_opt review old.marks) (Files.find_opt file))))
                  (Files.elements files))
              (Names.bindings sheet.marks))
          now
      in
      match (was, now) with
      | Some old, Some current when equal_sheets (Names.singleton layout old) (Names.singleton layout current) -> None
      | None, None -> None
      | (Some _ | None), (Some _ | None) -> Some (layout, (Protocol.Layout_reset :: rebuilt before ~layout) @ unpicked @ unmarked))
    (Names.bindings named)
