(* The coverage check's second table (docs/os.md §11.3): every palette command and every key binding of a starter
   (packs/home/Home.elm, interpreted by teagent) runs an Action, whatever the context the core tells it:
   each names a view or a layout the desktop declares, none is a message to the program, and none binds a key that
   stays the system's. The status bar says a layer is off exactly when one is. The starter, and the built-in Home
   the core keeps, compile whichever integrations are up, none included. *)
open QCheck2

let starter = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all
let pack = Filename.remove_extension (Filename.basename Sys.argv.(1))

let git =
  {elm|module Git exposing (gitBranchesFeed, gitCheckout, gitRemotesFeed, gitStatusFeed)

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode
import Live


gitStatusFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitStatusFeed _ toMsg =
    Live.listen "git.status" toMsg


gitBranchesFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitBranchesFeed _ toMsg =
    Live.listen "git.branches" toMsg


gitCheckout : Encode.Value -> Task String Decode.Value
gitCheckout _ =
    Agent.fail "not in this check"


gitRemotesFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
gitRemotesFeed _ toMsg =
    Live.listen "git.remotes" toMsg
|elm}

let node =
  {elm|module Node exposing (hereFeed)

import Json.Decode as Decode
import Json.Encode as Encode
import Live


hereFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
hereFeed _ toMsg =
    Live.listen "node.here" toMsg
|elm}

let tests =
  {elm|module Tests exposing (testsRunsFeed)

import Json.Decode as Decode
import Json.Encode as Encode
import Live


testsRunsFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
testsRunsFeed _ toMsg =
    Live.listen "tests.runs" toMsg
|elm}

let core =
  [
    ("Action", Widgets.Library.action);
    ("Bus", Widgets.Library.bus);
    ("Widget", Widgets.Library.widget);
    ("Feed", Widgets.Library.feed);
    ("Auto", Widgets.Library.auto);
    ("Desktop", Widgets.Library.desktop);
    ("Layer", Layers.Library.layer);
  ]

let integrations = [ ("Git", git); ("Node", node); ("Tests", tests) ]
let libraries = core @ integrations

(** A layer as the core tells it: its scope, whether this program applies it, and its state. *)
type told = { scope : string; applied : [ `Applied | `Not_applied ]; state : string }

let context =
  Gen.(
    pair (oneof_list [ `Full; `Safe ])
      (list_size (int_range 0 4)
         (map3
            (fun scope applied state -> { scope; applied; state })
            (oneof_list [ "Layer.Org"; "Layer.Team \"Incident\""; "Layer.Role \"Sre\""; "Layer.Project"; "Layer.Person"; "Layer.PersonHere" ])
            (oneof_list [ `Applied; `Applied; `Not_applied ])
            (oneof_list [ "Layer.On"; "Layer.On"; "Layer.Kept \"-- TYPE MISMATCH\""; "Layer.Off Layer.SafeMode"; "Layer.Off (Layer.Broken \"-- PARSE ERROR\")"; "Layer.Off (Layer.Above \"a/Project.elm\")" ]))))

let print (mode, stack) =
  Printf.sprintf "%s [%s]" (match mode with `Full -> "full" | `Safe -> "safe")
    (String.concat "; " (List.map (fun told -> Printf.sprintf "%s %s %s" told.scope (match told.applied with `Applied -> "applied" | `Not_applied -> "not applied") told.state) stack))

let desktop (mode, stack) =
  let path index = Printf.sprintf "\"layer/%d.elm\"" index in
  let harness =
    String.concat "\n"
      [
        "module Coverage exposing (desktop)";
        "";
        "import " ^ pack ^ "";
        "import Layer";
        "";
        "";
        "desktop =";
        "    " ^ pack ^ ".starter.desktop";
        "        { agents = { running = 0, needYou = 0 }";
        "        , branch = Nothing";
        "        , mode = " ^ (match mode with `Full -> "Layer.Full" | `Safe -> "Layer.Safe");
        "        , stack = [ " ^ String.concat ", " (List.mapi (fun index told -> Printf.sprintf "{ scope = %s, path = %s, state = %s }" told.scope (path index) told.state) stack) ^ " ]";
        "        , applied = [ " ^ String.concat ", " (List.concat (List.mapi (fun index told -> match told.applied with `Applied -> [ path index ] | `Not_applied -> []) stack)) ^ " ]";
        "        , settings = []";
        "        }";
        "        (Tuple.first " ^ pack ^ ".starter.init)";
        "";
      ]
  in
  let entry = { Value.module_name = "Coverage"; name = "desktop" } in
  match Lang.compile_modules Lang.Calls.pure (libraries @ [ (pack, starter); ("Coverage", harness) ]) ~entries:[ entry ] with
  | Error report -> Error report
  | Ok modules -> (
      match Interp.lookup (Interp.load ~budget:(Each 10_000_000) modules) entry with
      | Ok value -> Result.map_error (fun (`Desktop (Layers.Desktop.Misshaped { part; found })) -> part ^ ": " ^ found) (Layers.Desktop.of_wire (Wire.json value))
      | Error _ -> Error "the starter's desktop did not evaluate")

let () =
  Pbt.run
    [
      Test.make ~name:"the starter and the built-in Home compile with any set of integrations up, none included" ~count:(Pbt.count 20)
        ~print:(fun up -> String.concat ", " (List.map fst up))
        Gen.(map (List.filter_map Fun.id) (flatten_list (List.map (fun integration -> option (pure integration)) integrations)))
        (fun up ->
          List.for_all
            (fun source ->
              match Lang.compile_modules Lang.Calls.pure (core @ up @ [ (pack, source) ]) ~entries:[ { Value.module_name = pack; name = "main" } ] with
              | Ok _ -> true
              | Error report -> Test.fail_reportf "%s" report)
            [ starter; Widgets.Built_in.home ]);
      Test.make ~name:"every palette command and key binding of the starter runs an Action that names what the desktop declares, and no system key"
        ~count:(Pbt.count 15) ~print context
        (fun case ->
          match desktop case with
          | Error report -> Test.fail_reportf "%s" report
          | Ok desktop ->
              let runs = List.map (fun (command : Layers.Desktop.command) -> command.run) desktop.commands @ List.map (fun (binding : Layers.Desktop.binding) -> binding.run) desktop.keys in
              desktop.commands <> [] && desktop.keys <> []
              && List.for_all (function Layers.Desktop.Tell -> false | Show _ | Hide _ | Toggle _ | Open _ | Palette _ | Switch _ | Choose _ | Lead | Arrange _ -> true) runs
              && Layers.Desktop.dangling desktop = []
              && Layers.Desktop.system_binding desktop = None
              && List.length (List.sort_uniq compare (List.map (fun (command : Layers.Desktop.command) -> command.id) desktop.commands)) = List.length desktop.commands);
      Test.make ~name:"the status bar says a layer is off exactly when one is off, kept at its last good version, or not applied" ~count:(Pbt.count 15) ~print context
        (fun ((mode, stack) as case) ->
          match desktop case with
          | Error report -> Test.fail_reportf "%s" report
          | Ok desktop ->
              let said = List.exists (fun (item : Layers.Desktop.status) -> item.id = "layers") desktop.status in
              let off = mode = `Safe || List.exists (fun told -> told.state <> "Layer.On" || told.applied = `Not_applied) stack in
              said = off);
    ]
