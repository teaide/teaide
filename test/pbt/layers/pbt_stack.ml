(* The workspace program's stack (docs/os.md §2.5): with random broken layers the effective desktop always comes from a
   prefix of the stack that builds, or from the last good stack, and is never empty; the layer blamed is the lowest
   broken one; the states every program is told say so. Once against a model of building (any number of layers), once
   with teagent compiling real layers, some of them broken in the ways a person breaks them. *)
open QCheck2

(** A layer as the tests write it: one that adds a status item, or one broken in one of four ways. *)
type kind = Good | Unparsed | Mistyped | Binds_palette | Unknown_module

let kinds = [ Good; Good; Good; Unparsed; Mistyped; Binds_palette; Unknown_module ]
let kind_text = function Good -> "good" | Unparsed -> "unparsed" | Mistyped -> "mistyped" | Binds_palette -> "binds ⌘P" | Unknown_module -> "imports a missing module"

let model_case =
  Gen.(
    quad (list_size (int_range 0 8) (oneof_list [ `Good; `Good; `Broken ])) (oneof_list [ `Starter_good; `Starter_good; `Starter_good; `Starter_broken ])
      (oneof_list [ `No_last_good; `Last_good_builds; `Last_good_broken ]) (oneof_list [ `Named; `Unnamed ]))

let print_model (layers, starter, last, named) =
  Printf.sprintf "layers [%s] starter %s last good %s, the failure %s"
    (String.concat "; " (List.map (function `Good -> "good" | `Broken -> "broken") layers))
    (match starter with `Starter_good -> "good" | `Starter_broken -> "broken")
    (match last with `No_last_good -> "none" | `Last_good_builds -> "builds" | `Last_good_broken -> "broken")
    (match named with `Named -> "names the layer" | `Unnamed -> "names no layer")

let first_broken layers = List.find_index (fun layer -> layer = `Broken) layers

let model_resolved (layers, starter, last, named) =
  let attempt k =
    match (starter, List.exists (fun layer -> layer = `Broken) (List.filteri (fun index _ -> index < k) layers)) with
    | `Starter_good, false -> Lwt.return_ok (`Prefix k)
    | `Starter_broken, _ | `Starter_good, true -> Lwt.return_error (`Failed_at k)
  in
  Lwt_main.run
    (Layers.Stack.resolve ~layers:(List.length layers) ~attempt
       ~last_good:
         (match last with
         | `No_last_good -> None
         | `Last_good_builds -> Some (fun () -> Lwt.return_ok `Last_good)
         | `Last_good_broken -> Some (fun () -> Lwt.return_error `Last_good_failed))
       ~blamed:(fun _ -> match (named, starter) with `Named, `Starter_good -> first_broken layers | `Named, `Starter_broken | `Unnamed, _ -> None))

let libraries =
  [
    ("Action", Widgets.Library.action);
    ("Bus", Widgets.Library.bus);
    ("Widget", Widgets.Library.widget);
    ("Feed", Widgets.Library.feed);
    ("Auto", Widgets.Library.auto);
    ("Desktop", Widgets.Library.desktop);
    ("Layer", Layers.Library.layer);
  ]

let starter =
  {elm|module Start exposing (starter)

import Desktop exposing (Side(..), StatusShows(..))
import Layer


starter =
    { init = ( (), Cmd.none )
    , update = \_ model -> ( model, Cmd.none )
    , subscriptions = \_ -> Sub.none
    , desktop =
        \_ _ ->
            { views = []
            , layouts = []
            , status = [ { id = "start", side = Leading, rank = 0, shows = Fact { icon = Nothing, text = "start", tip = "", run = Nothing } } ]
            , header = []
            , commands = []
            , keys = []
            , rules = []
            }
    , facts = \_ -> { core = Layer.unknown, agents = { running = 0, needYou = 0 }, branch = Nothing }
    }
|elm}

let layer_source name kind =
  let body =
    match kind with
    | Good | Unknown_module -> Printf.sprintf "Layer.addStatus { id = %S, side = Leading, rank = 1, shows = Fact { icon = Nothing, text = %S, tip = \"\", run = Nothing } } desktop" name name
    | Unparsed -> "Layer.addStatus { id = "
    | Mistyped -> "Layer.addStatus 42 desktop"
    | Binds_palette -> "Layer.bind { chord = { key = \"p\", modifiers = [ Desktop.Mod ] }, run = Action.Palette \"\", when = Desktop.Always } desktop"
  in
  String.concat "\n"
    ([ Printf.sprintf "module %s exposing (layer)" name; ""; "import Action"; "import Desktop exposing (Side(..), StatusShows(..))"; "import Layer" ]
    @ (match kind with Unknown_module -> [ "import Nowhere" ] | Good | Unparsed | Mistyped | Binds_palette -> [])
    @ [ ""; ""; "layer : Layer.Layer msg"; "layer ="; Printf.sprintf "    Layer.make %S (\\_ desktop -> %s)" name body; "" ])

(** A real build of a prefix: compiled with teagent, started, drawn and read as a desktop, refused if it binds a system key. *)
let built modules =
  let main = { Value.module_name = fst (List.nth modules (List.length modules - 1)); name = "main" } in
  match Lang.compile_modules Lang.Calls.pure (libraries @ modules) ~entries:[ main ] with
  | Error report -> Lwt.return_error report
  | Ok compiled -> (
      match Live.started (Interp.load ~budget:(Each 5_000_000) compiled) main with
      | Error _ -> Lwt.return_error "did not start"
      | Ok (live, _) -> (
          match Result.map Wire.json (Live.drawn live) with
          | Error _ -> Lwt.return_error "did not draw"
          | Ok json -> (
              match Layers.Desktop.of_wire json with
              | Error _ -> Lwt.return_error "not a desktop"
              | Ok desktop -> Lwt.return (Option.fold ~none:(Ok desktop) ~some:(fun _ -> Error "binds a system key") (Layers.Desktop.system_binding desktop)))))

let real_case = Gen.(pair (list_size (int_range 0 4) (oneof_list kinds)) (oneof_list [ `No_last_good; `Last_good_of_good_layers ]))

let print_real (kinds, last) =
  Printf.sprintf "layers [%s], %s" (String.concat "; " (List.map kind_text kinds)) (match last with `No_last_good -> "no last good" | `Last_good_of_good_layers -> "a last good stack")

let stack_of kinds =
  let project = Filename.temp_dir "teaide-stack-" "" in
  let config = Filename.concat project "config" in
  let person = Layers.Stack.person ~config in
  List.iter (fun dir -> Sys.mkdir dir 0o755) [ config; person ];
  let starter_path = Filename.concat project "Start.elm" in
  Out_channel.with_open_bin starter_path (fun channel -> output_string channel starter);
  List.iteri
    (fun index kind ->
      let name = Printf.sprintf "L%d" index in
      Out_channel.with_open_bin (Filename.concat person (name ^ ".elm")) (fun channel -> output_string channel (layer_source name kind)))
    kinds;
  let found = Layers.Stack.discover { config; project; pack = "start"; starter = starter_path; viewer = Layers.Stack.Owner } in
  ignore (Sys.command ("rm -rf " ^ Filename.quote project));
  match found with Ok stack -> stack | Error _ -> failwith "the stack was not found"

let items (desktop : Layers.Desktop.t) = List.map (fun (item : Layers.Desktop.status) -> item.id) desktop.status

let () =
  Pbt.run
    [
      Test.make ~name:"model: the effective desktop is the whole stack, the last good one, or the longest prefix that builds; never empty unless the starter itself breaks"
        ~count:(Pbt.count 2000) ~print:print_model model_case
        (fun ((layers, starter, last, named) as case) ->
          match (model_resolved case, first_broken layers, starter) with
          | Built (`Prefix k), None, `Starter_good -> k = List.length layers
          | Kept_last_good { running = `Last_good; culprit = Layer_broke index; failure = `Failed_at failed }, Some broken, `Starter_good ->
              last = `Last_good_builds && index = broken && failed = (match named with `Named -> List.length layers | `Unnamed -> broken + 1)
          | Kept_last_good { running = `Last_good; culprit = Starter_broke; failure = `Failed_at 0 }, _, `Starter_broken -> last = `Last_good_builds
          | Fell_back { running = `Prefix k; prefix; failure = `Failed_at failed }, Some broken, `Starter_good ->
              last <> `Last_good_builds && k = broken && prefix = broken && failed = broken + 1
          | Unbuilt (`Failed_at 0), _, `Starter_broken -> last <> `Last_good_builds
          | _ -> false);
      Test.make ~name:"teagent: with random broken layers the desktop comes from a prefix that builds or from the last good stack, never empty, and the states say which layer broke"
        ~count:(Pbt.count 25) ~print:print_real real_case
        (fun (kinds, last) ->
          let stack = stack_of kinds in
          let good = stack_of (List.filter (fun kind -> kind = Good) kinds) in
          let outcome =
            Lwt_main.run
              (Layers.Stack.resolve ~layers:(Layers.Stack.size stack)
                 ~attempt:(fun k -> built (Layers.Stack.modules stack k))
                 ~last_good:(match last with `No_last_good -> None | `Last_good_of_good_layers -> Some (fun () -> built (Layers.Stack.modules good (Layers.Stack.size good))))
                 ~blamed:(Layers.Stack.named stack))
          in
          let broken = List.find_index (fun kind -> kind <> Good) kinds in
          let named k = "start" :: List.init k (fun index -> Printf.sprintf "L%d" index) in
          let states = List.map snd (Layers.Stack.states stack Full_stack outcome ~report:Fun.id) in
          match (outcome, broken, last) with
          | Built desktop, None, _ -> items desktop = named (List.length kinds) && List.for_all (fun state -> state = Layers.Stack.On) states
          | Kept_last_good { running; culprit = Layer_broke index; _ }, Some _, `Last_good_of_good_layers ->
              List.nth kinds index <> Good
              && items running = named (List.length (List.filter (fun kind -> kind = Good) kinds))
              && List.nth states (index + 1) <> On
              && List.length (List.filter (fun state -> state <> Layers.Stack.On) states) = 1
          | Fell_back { running; prefix; _ }, Some first, `No_last_good ->
              prefix = first && items running = named first
              && List.nth states (first + 1) <> On
              && List.for_all (fun state -> match state with Layers.Stack.Above _ -> true | _ -> false) (List.filteri (fun index _ -> index > first + 1) states)
          | _ -> false);
      Test.make ~name:"discovery: a layout saved as code over one starter pack applies over that pack's starter only"
        ~count:(Pbt.count 30) ~print:Print.(list (pair string string))
        Gen.(list_size (int_range 0 4) (pair (oneof_list [ "classic-ide"; "tiled"; "start" ]) (oneof_list [ "Code"; "Tiles"; "My focus" ])))
        (fun saved ->
          let project = Filename.temp_dir "teaide-saved-" "" in
          let config = Filename.concat project "config" in
          let person = Layers.Stack.person ~config in
          List.iter (fun dir -> Sys.mkdir dir 0o755) [ config; person ];
          let starter_path = Filename.concat project "Start.elm" in
          Out_channel.with_open_bin starter_path (fun channel -> output_string channel starter);
          let frame : Layout.Frame.t =
            let dock : Layout.Frame.dock = { grid = None; size = 1; shown = Hidden } in
            { rail = []; foot = []; left = dock; right = dock; bottom = dock; center = Documents [] }
          in
          List.iter (fun (pack, name) -> ignore (Layout.Layer.save ~folder:person ~pack ~name (Layout.Frame.to_wire frame))) saved;
          Out_channel.with_open_bin (Filename.concat person "Alpha.elm") (fun channel -> output_string channel (layer_source "Alpha" Good));
          let found = Layers.Stack.discover { config; project; pack = "start"; starter = starter_path; viewer = Layers.Stack.Owner } in
          ignore (Sys.command ("rm -rf " ^ Filename.quote project));
          match found with
          | Error _ -> false
          | Ok stack ->
              let names = List.map (fun (layer : Layers.Stack.layer) -> layer.module_name) stack.layers in
              let own = List.sort_uniq compare (List.filter_map (fun (pack, name) -> if pack = "start" then Some (Layout.Frame.module_name ~pack ~name) else None) saved) in
              List.mem "Alpha" names
              && List.sort compare (List.filter (fun name -> name <> "Alpha") names) = own);
      Test.make ~name:"discovery: a start screen saved as code over the tiles starter applies over that starter only, not over the tiled one"
        ~count:(Pbt.count 30) ~print:Print.(pair Fun.id (list (pair string string)))
        Gen.(pair (oneof_list [ "tiles"; "tiled" ]) (list_size (int_range 0 4) (pair (oneof_list [ "classic-ide"; "tiled"; "tiles" ]) (oneof_list [ "Start"; "Tiles"; "My focus" ]))))
        (fun (pack, saved) ->
          let project = Filename.temp_dir "teaide-saved-" "" in
          let config = Filename.concat project "config" in
          let person = Layers.Stack.person ~config in
          List.iter (fun dir -> Sys.mkdir dir 0o755) [ config; person ];
          let module_name = String.capitalize_ascii pack in
          let starter_path = Filename.concat project (module_name ^ ".elm") in
          Out_channel.with_open_bin starter_path (fun channel ->
              output_string channel ("module " ^ module_name ^ String.sub starter (String.length "module Start") (String.length starter - String.length "module Start")));
          let frame : Layout.Frame.t =
            let dock : Layout.Frame.dock = { grid = None; size = 1; shown = Hidden } in
            {
              rail = [];
              foot = [];
              left = dock;
              right = dock;
              bottom = dock;
              center = Start [ { name = "Agents"; tiles = [ { pin = View_pin "agent"; size = Wide }; { pin = Document_pin (File "src/a.ts"); size = Medium } ] } ];
            }
          in
          List.iter (fun (pack, name) -> ignore (Layout.Layer.save ~folder:person ~pack ~name (Layout.Frame.to_wire frame))) saved;
          Out_channel.with_open_bin (Filename.concat person "Alpha.elm") (fun channel -> output_string channel (layer_source "Alpha" Good));
          let found = Layers.Stack.discover { config; project; pack; starter = starter_path; viewer = Layers.Stack.Owner } in
          ignore (Sys.command ("rm -rf " ^ Filename.quote project));
          match found with
          | Error _ -> false
          | Ok stack ->
              let names = List.map (fun (layer : Layers.Stack.layer) -> layer.module_name) stack.layers in
              let own = List.sort_uniq compare (List.filter_map (fun (saved_pack, name) -> if saved_pack = pack then Some (Layout.Frame.module_name ~pack ~name) else None) saved) in
              List.mem "Alpha" names
              && List.sort compare (List.filter (fun name -> name <> "Alpha") names) = own);
      Test.make ~name:"discovery: the person's main layer first, then the others by name; helpers are not layers; a replaced layer keeps its place"
        ~count:(Pbt.count 50) ~print:Print.(list string) Gen.(list_size (int_range 0 4) (oneof_list [ "Alpha"; "Beta"; "Gamma"; "Personal"; "Helper" ]))
        (fun names ->
          let names = List.sort_uniq compare names in
          let project = Filename.temp_dir "teaide-discover-" "" in
          let config = Filename.concat project "config" in
          let person = Layers.Stack.person ~config in
          List.iter (fun dir -> Sys.mkdir dir 0o755) [ config; person ];
          let starter_path = Filename.concat project "Start.elm" in
          Out_channel.with_open_bin starter_path (fun channel -> output_string channel starter);
          List.iter
            (fun name ->
              Out_channel.with_open_bin (Filename.concat person (name ^ ".elm")) (fun channel ->
                  output_string channel (if name = "Helper" then "module Helper exposing (Thing(..), name)\n\nname = 1\n" else layer_source name Good)))
            names;
          let found = Layers.Stack.discover { config; project; pack = "start"; starter = starter_path; viewer = Layers.Stack.Owner } in
          ignore (Sys.command ("rm -rf " ^ Filename.quote project));
          match found with
          | Error _ -> false
          | Ok stack ->
              let layered = List.filter (fun name -> name <> "Helper") names in
              let expected = List.filter (fun name -> name = "Personal") layered @ List.filter (fun name -> name <> "Personal") layered in
              List.map (fun (layer : Layers.Stack.layer) -> layer.module_name) stack.layers = expected
              && List.map (fun (layer : Layers.Stack.layer) -> layer.module_name) stack.helpers = List.filter (fun name -> name = "Helper") names
              &&
              match stack.layers with
              | [] -> true
              | first :: _ ->
                  List.map (fun (layer : Layers.Stack.layer) -> layer.path) (Layers.Stack.replaced stack ~scope:Person_scope ~path:first.path ~source:"changed").layers
                  = List.map (fun (layer : Layers.Stack.layer) -> layer.path) stack.layers);
    ]
