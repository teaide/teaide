open Jsonkit.Primitives

type refusal = Unfenced | Unreadable of string | Malformed of string
type t = { said : string; ops : Protocol.arrangement_op list }

(** The block of an answer; each operation is read on its own, so a refusal can name it. *)
type answer = { say : string [@default ""]; ops : Derived.Foreign.t list [@default []] } [@@deriving of_json]

let read answer =
  let rec inside kept = function
    | [] -> List.rev kept
    | line :: _ when String.starts_with ~prefix:"```" (String.trim line) -> List.rev kept
    | line :: rest -> inside (line :: kept) rest
  in
  let rec opening = function
    | [] -> None
    | line :: rest when String.starts_with ~prefix:"```" (String.trim line) -> Some (String.concat "\n" (inside [] rest))
    | _ :: rest -> opening rest
  in
  match opening (String.split_on_char '\n' answer) with
  | None -> Error Unfenced
  | Some block -> (
      match Yojson.Safe.from_string block with
      | exception Yojson.Json_error report -> Error (Unreadable report)
      | json -> (
          let op item =
            let item = Derived.Foreign.given item in
            Result.map_error (fun (`Protocol _) -> Malformed ("no such operation: " ^ Yojson.Safe.to_string item)) (Protocol.arrangement_op_parsed item)
          in
          match Derived.read answer_of_json json with
          | Error (`Derived _) -> Error (Malformed "not {\"say\": a sentence, \"ops\": [operations]}")
          | Ok { say; ops = [] } when String.trim say = "" -> Error (Malformed "neither an operation nor a word for the person")
          | Ok { say; ops } ->
              Result.map
                (fun ops -> { said = say; ops = List.rev ops })
                (List.fold_left (fun read item -> Result.bind read (fun ops -> Result.map (fun op -> op :: ops) (op item))) (Ok []) ops)))

let explained = function
  | Unfenced -> "The answer has no ```json block with the operations."
  | Unreadable report -> "The ```json block is not JSON: " ^ report
  | Malformed report -> "The ```json block does not read: " ^ report

let current sheets = List.find_map (function "layout", value -> Some value | _ -> None) (Arrangement.picks sheets ~layout:"")

let named sheets =
  List.filter_map
    (fun (host, base) ->
      match (String.starts_with ~prefix:"named:" host, base) with
      | true, "" | false, _ -> None
      | true, base -> Some (String.sub host 6 (String.length host - 6), base))
    (Arrangement.picks sheets ~layout:"")

let changes sheets ~fallback ops =
  let applied sheets (layout, changes) =
    List.fold_left (fun sheets change -> match Arrangement.route ~layout change with Sheets edit -> edit sheets | Documents _ -> sheets) sheets changes
  in
  let stack : Protocol.dock_side -> string = function Left_dock | Code_dock -> "left" | Right_dock -> "right" | Bottom_dock -> "bottom" in
  let folded (side : Protocol.dock_side) layout fold : (string * Protocol.layout_change list) list =
    match (side, fold) with
    | Code_dock, Protocol.Pane_open -> [ ("", [ Layout_folded { pane = "code"; fold } ]); (layout, [ Layout_folded { pane = "left"; fold } ]) ]
    | Code_dock, Pane_shut -> [ ("", [ Layout_folded { pane = "code"; fold } ]) ]
    | (Left_dock | Right_dock | Bottom_dock), _ -> [ (layout, [ Layout_folded { pane = stack side; fold } ]) ]
  in
  let step (sheets, groups) (op : Protocol.arrangement_op) =
    let shown = Option.value ~default:fallback (Option.bind (current sheets) (function "" -> None | name -> Some name)) in
    let base name = Option.value ~default:name (List.assoc_opt name (named sheets)) in
    let more : (string * Protocol.layout_change list) list =
      match op with
      | Place_view { view; dock = side; layout } ->
          let target = Option.value ~default:shown layout in
          (target, [ Layout_placed { view; place = Placed_in_stack { stack = stack side; index = 0 } }; Layout_picked { host = stack side; item = view } ])
          :: folded side target Pane_open
      | Show_dock { dock = side; layout } -> folded side (Option.value ~default:shown layout) Pane_open
      | Hide_dock { dock = side; layout } -> folded side (Option.value ~default:shown layout) Pane_shut
      | Switch_layout { layout } -> [ ("", [ Layout_picked { host = "layout"; item = layout } ]) ]
      | Save_layout { name; from } ->
          let source = Option.value ~default:shown from in
          [
            ("", [ Layout_picked { host = "named:" ^ name; item = base source }; Layout_picked { host = "layout"; item = name } ]);
            (name, Layout_reset :: Arrangement.rebuilt sheets ~layout:source);
          ]
      | Delete_layout { name } ->
          Option.fold ~none:[]
            ~some:(fun was ->
              [
                ("", Protocol.Layout_picked { host = "named:" ^ name; item = "" } :: (match shown with now when now = name -> [ Protocol.Layout_picked { host = "layout"; item = was } ] | _ -> []));
                (name, [ Protocol.Layout_reset ]);
              ])
            (List.assoc_opt name (named sheets))
      | List_layouts -> []
      | Switch_workspace { pack } -> [ ("", [ Layout_picked { host = "workspace"; item = pack } ]) ]
      | Open_object { ref } ->
          Result.fold
            ~error:(fun (`Ref _) -> [])
            ~ok:(fun (ref : Self.Ref.t) ->
              match ref.kind with
              | Session -> [ ("", [ Protocol.Layout_picked { host = "layout"; item = "Agents" }; Layout_picked { host = "IdeAgents/goal"; item = ref.id } ]) ]
              | Agent -> [ ("", [ Protocol.Layout_picked { host = "IdeAgents/agent"; item = ref.id } ]) ]
              | View | Widget | Layout | Layer | Pack | Person | File | Diff | Comment | Integration | Setting | Command | Evidence | Machine | Terminal | Thread | Budget | Store_app -> [])
            (Self.Ref.of_uri ref)
    in
    (List.fold_left applied sheets more, groups @ more)
  in
  snd (List.fold_left step (sheets, []) ops)
