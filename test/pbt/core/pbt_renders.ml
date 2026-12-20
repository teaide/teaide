open QCheck2

(** What goes on around a widget whose view ticks: the core takes a tick and draws again, the shell takes the newest
    view (its page has drawn the one before by then), the shell's page draws the view it took, the person presses a numbered button (the shell naming the view
    on the page) or the Keep button that moves every tick (the shell naming the view it took, a frame ahead of the
    page at times), or the oldest press in flight reaches the core. *)
type happening = Drawn | Taken | Shown | Pressed of int | Keep | Arrived

(** A press on its way to the core: the version it names, the path of its control on the page, and the message that
    control held there. *)
type press = { version : int; path : Wire.step list; expected : string }

(** Both ends of the widget: its program, the views kept, every version drawn (newest first), the view the shell
    took and the one on its page, and the presses in flight (oldest first). *)
type world = { live : Live.t; renders : Widgets.Renders.t; drawn : int list; taken : int * Value.t; shown : int * Value.t; flying : press list }

let happening =
  Gen.(
    oneof_weighted
      [
        (6, return Drawn);
        (3, return Taken);
        (3, return Shown);
        (3, map (fun button -> Pressed button) (int_range 0 5));
        (3, return Keep);
        (4, return Arrived);
      ])

let print_happening = function
  | Drawn -> "drawn"
  | Taken -> "taken"
  | Shown -> "shown"
  | Pressed button -> Printf.sprintf "pressed %d" button
  | Keep -> "pressed Keep"
  | Arrived -> "arrived"

let source =
  String.concat "\n"
    [
      "module Ticking exposing (main)";
      "";
      "import Live";
      "import Widget";
      "";
      "";
      "type Msg";
      "    = Tick";
      "    | Pressed Int";
      "    | Keep";
      "";
      "";
      "update msg frame =";
      "    case msg of";
      "        Tick ->";
      "            ( frame + 1, Cmd.none )";
      "";
      "        _ ->";
      "            ( frame, Cmd.none )";
      "";
      "";
      "view frame =";
      "    Widget.every 33";
      "        Tick";
      "        (Widget.column";
      "            [ Widget.column (List.map (\\n -> Widget.button (String.fromInt n) (Pressed n)) (List.range frame (frame + modBy 3 frame)))";
      "            , Widget.column (List.repeat (modBy 4 frame) (Widget.muted \"tick\") ++ [ Widget.button \"Keep\" Keep ])";
      "            ]";
      "        )";
      "";
      "";
      "main =";
      "    Live.program { init = ( 0, Cmd.none ), update = update, view = view, subscriptions = \\_ -> Sub.none }";
      "";
    ]

let started () =
  let main = { Value.module_name = "Ticking"; name = "main" } in
  let modules =
    Result.get_ok
      (Lang.compile_modules (Lang.Calls.plugging [] Lang.Calls.pure)
         [ ("Action", Widgets.Library.action); ("Bus", Widgets.Library.bus); ("Widget", Widgets.Library.widget); ("Ticking", source) ]
         ~entries:[ main ])
  in
  let live, _ = Result.get_ok (Live.started (Interp.load ~budget:(Each 5_000_000) modules) main) in
  let view = Result.get_ok (Live.drawn live) in
  { live; renders = Widgets.Renders.drawn ~version:1 view Widgets.Renders.empty; drawn = [ 1 ]; taken = (1, view); shown = (1, view); flying = [] }

let column at = [ Wire.Index 1; Key "body"; Index 2; Index at; Index 2 ]

let arrived world press =
  let newest = Result.get_ok (Live.drawn world.live) in
  let kept = if List.mem press.version (List.take Widgets.Renders.kept world.drawn) then `Kept else `Evicted in
  match (Widgets.Renders.message world.renders world.live ~version:(Some press.version) press.path [], kept) with
  | Message message, `Kept when String.equal (Value.to_elm message) press.expected ->
      Result.fold ~ok:(fun (live, _) -> Ok { world with live }) ~error:(fun _ -> Error "the widget did not take the message its view held")
        (Live.updated world.live message)
  | Message message, `Kept -> Error (Printf.sprintf "read %s where the pressed view held %s" (Value.to_elm message) press.expected)
  | Gone, `Kept -> Error (Printf.sprintf "a press named view %d, still kept, and was dropped" press.version)
  | Gone, `Evicted -> Option.fold ~none:(Ok world) ~some:(fun _ -> Error "a press the newest view still holds was dropped") (Wire.at newest press.path)
  | Message message, `Evicted ->
      Option.fold ~none:(Error "read a press the newest view does not hold")
        ~some:(fun held -> if String.equal (Value.to_elm held) (Value.to_elm message) then Ok world else Error "a stale press was not read against the newest view")
        (Wire.at newest press.path)
  | Refused _, (`Kept | `Evicted) -> Error (Printf.sprintf "a press naming view %d was refused" press.version)

let played happenings =
  let pressed world ~version ~at ~choose =
    let view = snd world.shown in
    match Wire.at view (column at) with
    | Some (V_list (_ :: _ as items)) ->
        let path = column at @ [ Index (choose (List.length items)); Index 1; Key "onPress" ] in
        Ok { world with flying = world.flying @ [ { version; path; expected = Value.to_elm (Option.get (Wire.at view path)) } ] }
    | Some _ | None -> Error "the view on the page holds no buttons"
  in
  let step world happening =
    Result.bind world (fun world ->
        match happening with
        | Drawn -> (
            match Widgets.Renders.message world.renders world.live ~version:None [ Index 1; Key "onTick" ] [] with
            | Message tick ->
                let live, _ = Result.get_ok (Live.updated world.live tick) in
                let version = List.hd world.drawn + 1 in
                let view = Result.get_ok (Live.drawn live) in
                Ok { world with live; renders = Widgets.Renders.drawn ~version view world.renders; drawn = version :: world.drawn }
            | Gone | Refused _ -> Error "the newest view holds no tick")
        | Taken -> Ok { world with shown = world.taken; taken = (List.hd world.drawn, Result.get_ok (Live.drawn world.live)) }
        | Shown -> Ok { world with shown = world.taken }
        | Pressed button -> pressed world ~version:(fst world.shown) ~at:0 ~choose:(fun count -> button mod count)
        | Keep -> pressed world ~version:(fst world.taken) ~at:1 ~choose:(fun count -> count - 1)
        | Arrived -> ( match world.flying with [] -> Ok world | press :: flying -> arrived { world with flying } press))
  in
  let rec drained world =
    Result.bind world (fun world -> match world.flying with [] -> Ok () | press :: flying -> drained (arrived { world with flying } press))
  in
  Result.fold ~ok:(fun () -> true) ~error:(Test.fail_reportf "%s") (drained (List.fold_left step (Ok (started ())) happenings))

let () =
  Pbt.run
    [
      Test.make
        ~name:
          "a press reaches the control the person pressed, however often the view ticked since and when the page is a \
           frame behind the view the shell names; a stale one is dropped, never refused"
        ~count:(Pbt.count 100)
        ~print:(fun happenings -> String.concat "; " (List.map print_happening happenings))
        Gen.(list_size (int_range 0 100) happening)
        played;
      Test.make ~name:"a press naming a view no longer kept is read against the newest view" ~count:(Pbt.count 20)
        ~print:(fun lag -> Printf.sprintf "%d views later" lag)
        Gen.(int_range (Widgets.Renders.kept + 1) (Widgets.Renders.kept + 40))
        (fun lag -> played ((Pressed 0 :: List.init lag (fun _ -> Drawn)) @ [ Arrived ]));
    ]
