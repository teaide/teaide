type modifier = Mod | Shift | Alt | Leader
type chord = { key : string; modifiers : modifier list }

type toward = Leftward | Rightward | Upward | Downward

type arrangement =
  | Focus_tile of toward
  | Swap_tile of toward
  | Resize_tile of toward
  | Show_space of int
  | Send_to_space of int
  | Promote_tile
  | Step_tile of int
  | Lay of Layout.Frame.tiler
  | Next_layout
  | Toggle_monocle
  | Turn_tiles
  | Close_tile
  | Spawn of string
  | New_tile of string
  | Show_start
  | Switch_app of int
  | Pin_app
  | All_apps

type action =
  | Show of string
  | Hide of string
  | Toggle of string
  | Open of Layout.Frame.ref_
  | Palette of string
  | Switch of string
  | Choose of { host : string; item : string }
  | Lead
  | Arrange of arrangement
  | Tell

type shows = Drawn | Widget_named of string | System of string | Opens of Layout.Frame.ref_
type view = { id : string; title : string; shows : shows }
type says = Fact of string | Indicator of string
type status = { id : string; says : says; run : action option }
type header = { item : string; actions : action list }
type command = { id : string; title : string; run : action }
type binding = { chord : chord; run : action }
type trigger = Started | Entered of string | Change_staged
type rule = { on : trigger; run : action }

type t = {
  views : view list;
  layouts : (string * Layout.Frame.t) list;
  status : status list;
  header : header list;
  commands : command list;
  keys : binding list;
  rules : rule list;
}

type error = Misshaped of { part : string; found : string }

let of_wire json =
  let misshaped part found = Error (`Desktop (Misshaped { part; found = Yojson.Safe.to_string found })) in
  let member key = function `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null in
  let text part = function `String value -> Ok value | other -> misshaped part other in
  let listed part read = function
    | `List items -> List.fold_right (fun item rest -> Result.bind rest (fun rest -> Result.map (fun value -> value :: rest) (read item))) items (Ok [])
    | other -> misshaped part other
  in
  let reference json = Result.map_error (fun (`Frame (Layout.Frame.Misshaped { part; found })) -> `Desktop (Misshaped { part; found })) (Layout.Frame.ref_of_wire json) in
  let toward = function
    | `String "Leftward" -> Ok Leftward
    | `String "Rightward" -> Ok Rightward
    | `String "Upward" -> Ok Upward
    | `String "Downward" -> Ok Downward
    | other -> misshaped "a direction" other
  in
  let number = function `Int value -> Ok value | `Float value when Float.is_integer value -> Ok (Float.to_int value) | other -> misshaped "a number" other in
  let arranged = function
    | `List [ `String "FocusTile"; way ] -> Result.map (fun way -> Focus_tile way) (toward way)
    | `List [ `String "SwapTile"; way ] -> Result.map (fun way -> Swap_tile way) (toward way)
    | `List [ `String "ResizeTile"; way ] -> Result.map (fun way -> Resize_tile way) (toward way)
    | `List [ `String "ShowSpace"; at ] -> Result.map (fun at -> Show_space at) (number at)
    | `List [ `String "SendToSpace"; at ] -> Result.map (fun at -> Send_to_space at) (number at)
    | `List [ `String "StepTile"; by ] -> Result.map (fun by -> Step_tile by) (number by)
    | `List [ `String "Lay"; `String "Dwindle" ] -> Ok (Lay Layout.Frame.Dwindle)
    | `List [ `String "Lay"; `String "Master" ] -> Ok (Lay Layout.Frame.Master)
    | `List [ `String "Lay"; `String "Even" ] -> Ok (Lay Layout.Frame.Even)
    | `List [ `String "Spawn"; `String view ] -> Ok (Spawn view)
    | `List [ `String "NewTile"; `String prefix ] -> Ok (New_tile prefix)
    | `String "PromoteTile" -> Ok Promote_tile
    | `String "NextLayout" -> Ok Next_layout
    | `String "ToggleMonocle" -> Ok Toggle_monocle
    | `String "TurnTiles" -> Ok Turn_tiles
    | `String "CloseTile" -> Ok Close_tile
    | `String "ShowStart" -> Ok Show_start
    | `List [ `String "SwitchApp"; by ] -> Result.map (fun by -> Switch_app by) (number by)
    | `String "PinApp" -> Ok Pin_app
    | `String "AllApps" -> Ok All_apps
    | other -> misshaped "an arrangement" other
  in
  let action = function
    | `List [ `String "Show"; `String view ] -> Ok (Show view)
    | `List [ `String "Hide"; `String view ] -> Ok (Hide view)
    | `List [ `String "Toggle"; `String view ] -> Ok (Toggle view)
    | `List [ `String "Open"; ref_ ] -> Result.map (fun ref_ -> Open ref_) (reference ref_)
    | `List [ `String "Palette"; `String prefix ] -> Ok (Palette prefix)
    | `List [ `String "Switch"; `String layout ] -> Ok (Switch layout)
    | `List [ `String "Choose"; `String host; `String item ] -> Ok (Choose { host; item })
    | `List (`String "Tell" :: _) -> Ok Tell
    | `String "Lead" -> Ok Lead
    | `List [ `String "Arrange"; arrangement ] -> Result.map (fun arrangement -> Arrange arrangement) (arranged arrangement)
    | other -> misshaped "an action" other
  in
  let maybe read = function `String "Nothing" -> Ok None | `List [ `String "Just"; inner ] -> Result.map Option.some (read inner) | other -> misshaped "a Maybe" other in
  let view json =
    Result.bind (text "a view's id" (member "id" json)) (fun id ->
        Result.bind (text "a view's title" (member "title" json)) (fun title ->
            Result.map
              (fun shows -> { id; title; shows })
              (match member "shows" json with
              | `List (`String "Drawn" :: _) -> Ok Drawn
              | `List [ `String "WidgetNamed"; `String name ] -> Ok (Widget_named name)
              | `List [ `String "System"; `String system ] -> Ok (System system)
              | `List [ `String "Opens"; ref_ ] -> Result.map (fun ref_ -> Opens ref_) (reference ref_)
              | other -> misshaped "what a view shows" other)))
  in
  let layout json =
    Result.bind (text "a layout's name" (member "name" json)) (fun name ->
        Result.map
          (fun frame -> (name, frame))
          (Result.map_error (fun (`Frame (Layout.Frame.Misshaped { part; found })) -> `Desktop (Misshaped { part; found })) (Layout.Frame.of_wire (member "frame" json))))
  in
  let status json =
    Result.bind (text "a status item's id" (member "id" json)) (fun id ->
        match member "shows" json with
        | `List [ `String "Fact"; fact ] ->
            Result.bind (text "a fact's text" (member "text" fact)) (fun text ->
                Result.map (fun run -> { id; says = Fact text; run }) (maybe action (member "run" fact)))
        | `List [ `String "Indicator"; `String indicator ] -> Ok { id; says = Indicator indicator; run = None }
        | other -> misshaped "what a status item shows" other)
  in
  let header = function
    | `List [ `String "Menu"; menu ] ->
        Result.bind (text "a menu's id" (member "id" menu)) (fun item ->
            Result.map
              (fun actions -> { item; actions })
              (listed "a menu's items" (function `List [ _; run ] -> action run | other -> misshaped "a menu item" other) (member "items" menu)))
    | `List [ `String "Sections"; menu ] ->
        Result.bind (text "a menu's id" (member "id" menu)) (fun item ->
            Result.map
              (fun sections -> { item; actions = List.concat sections })
              (listed "a menu's sections"
                 (fun section -> listed "a section's items" (function `List [ _; run ] -> action run | other -> misshaped "a menu item" other) (member "items" section))
                 (member "sections" menu)))
    | `List [ `String "Modes"; layouts ] ->
        Result.map (fun layouts -> { item = "Modes"; actions = List.map (fun layout -> Switch layout) layouts }) (listed "the modes" (text "a mode's layout") layouts)
    | `List [ `String "Summon"; summoned ] ->
        Result.map (fun dock -> { item = "Summon " ^ dock; actions = [ Toggle dock ] }) (text "a summoned dock" (member "dock" summoned))
    | `String item -> Ok { item; actions = [] }
    | other -> misshaped "a header item" other
  in
  let modifier = function
    | `String "Mod" -> Ok Mod
    | `String "Shift" -> Ok Shift
    | `String "Alt" -> Ok Alt
    | `String "Leader" -> Ok Leader
    | other -> misshaped "a modifier" other
  in
  let command json =
    Result.bind (text "a command's id" (member "id" json)) (fun id ->
        Result.bind (text "a command's title" (member "title" json)) (fun title -> Result.map (fun run -> { id; title; run }) (action (member "run" json))))
  in
  let binding json =
    let chord = member "chord" json in
    Result.bind (text "a chord's key" (member "key" chord)) (fun key ->
        Result.bind (listed "a chord's modifiers" modifier (member "modifiers" chord)) (fun modifiers ->
            Result.map (fun run -> { chord = { key = String.lowercase_ascii key; modifiers = List.sort_uniq compare modifiers }; run }) (action (member "run" json))))
  in
  let rule json =
    Result.bind
      (match member "on" json with
      | `String "Started" -> Ok Started
      | `List [ `String "Entered"; `String layout ] -> Ok (Entered layout)
      | `String "ChangeStaged" -> Ok Change_staged
      | other -> misshaped "a trigger" other)
      (fun on -> Result.map (fun run -> { on; run }) (action (member "run" json)))
  in
  let optional key read = match member key json with `Null -> Ok [] | found -> listed key read found in
  Result.bind (listed "views" view (member "views" json)) (fun views ->
      Result.bind (listed "layouts" layout (member "layouts" json)) (fun layouts ->
          Result.bind (listed "status" status (member "status" json)) (fun status ->
              Result.bind (listed "header" header (member "header" json)) (fun header ->
                  Result.bind (optional "commands" command) (fun commands ->
                      Result.bind (optional "keys" binding) (fun keys ->
                          Result.map (fun rules -> { views; layouts; status; header; commands; keys; rules }) (optional "rules" rule)))))))

let chord_text chord =
  String.concat "+"
    (List.map (function Mod -> "Mod" | Shift -> "Shift" | Alt -> "Alt" | Leader -> "Leader") chord.modifiers
    @ [ (match chord.key with " " -> "Space" | key -> key) ])

let system_binding t =
  let system =
    [ { key = "p"; modifiers = [ Mod ] }; { key = "p"; modifiers = [ Mod; Shift ] }; { key = "escape"; modifiers = [] }; { key = " "; modifiers = [] } ]
  in
  List.find_map (fun (binding : binding) -> if List.mem binding.chord system then Some binding.chord else None) t.keys

let changes ~before ~after =
  let compared part entries =
    let keys = List.sort_uniq compare (List.map (fun (key, _, _) -> key) (entries before @ entries after)) in
    let find t key = List.find_opt (fun (known, _, _) -> known = key) (entries t) in
    List.concat_map
      (fun key ->
        match (find before key, find after key) with
        | None, Some (_, name, _) -> [ Protocol.Change_adds { part; name } ]
        | Some (_, name, _), None -> [ Protocol.Change_removes { part; name } ]
        | Some (_, _, old), Some (_, name, fresh) when old <> fresh -> [ Protocol.Change_alters { part; name } ]
        | Some _, Some _ | None, None -> [])
      keys
  in
  let fingerprint value = Digest.string (Marshal.to_string value []) in
  let trigger = function Started -> "when the desktop comes up" | Entered layout -> "on entering " ^ layout | Change_staged -> "when a change waits for review" in
  compared Protocol.Part_status (fun t -> List.map (fun (item : status) -> (item.id, (match item.says with Fact text | Indicator text -> text), fingerprint (item.says, item.run))) t.status)
  @ compared Protocol.Part_view (fun t -> List.map (fun (view : view) -> (view.id, view.title, fingerprint (view.title, view.shows))) t.views)
  @ compared Protocol.Part_layout (fun t -> List.map (fun (name, frame) -> (name, name, fingerprint frame)) t.layouts)
  @ compared Protocol.Part_command (fun t -> List.map (fun (command : command) -> (command.id, command.title, fingerprint (command.title, command.run))) t.commands)
  @ compared Protocol.Part_binding (fun t -> List.map (fun (binding : binding) -> (chord_text binding.chord, chord_text binding.chord, fingerprint binding.run)) t.keys)
  @ compared Protocol.Part_header (fun t -> List.map (fun (header : header) -> (header.item, header.item, fingerprint header.actions)) t.header)
  @ compared Protocol.Part_rule (fun t -> List.mapi (fun index (rule : rule) -> (string_of_int index, trigger rule.on, fingerprint rule)) t.rules)

let facts t = List.filter_map (fun (item : status) -> match item.says with Fact text -> Some { Protocol.id = item.id; text } | Indicator _ -> None) t.status

let capabilities t =
  List.sort_uniq compare
    (List.filter_map (fun (view : view) -> match view.shows with Widget_named widget -> Some (Protocol.May_place { widget }) | Drawn | System _ | Opens _ -> None) t.views
    @ List.map (fun (binding : binding) -> Protocol.May_bind { chord = chord_text binding.chord }) t.keys)

let actions t =
  List.map (fun (command : command) -> command.run) t.commands
  @ List.map (fun (binding : binding) -> binding.run) t.keys
  @ List.map (fun (rule : rule) -> rule.run) t.rules
  @ List.filter_map (fun (item : status) -> item.run) t.status
  @ List.concat_map (fun (header : header) -> header.actions) t.header

let dangling t =
  let view id = List.exists (fun (view : view) -> view.id = id) t.views in
  List.filter
    (function
      | Show id | Hide id | Arrange (Spawn id) -> not (view id)
      | Toggle id -> not (view id || List.mem id [ "left"; "right"; "bottom"; "code" ])
      | Switch layout -> not (List.mem_assoc layout t.layouts)
      | Open _ | Palette _ | Choose _ | Lead | Arrange _ | Tell -> false)
    (actions t)
