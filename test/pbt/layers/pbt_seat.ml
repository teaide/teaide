(* The session screen's seat (packs/classic-ide/ClassicIde.elm, interpreted by teagent): the Stage while one person works
   with the agents, the Room once a second person is present or a change reaches review, as a pure function of who is
   present and what waits; and the review room and the Stage compile against the core's library. *)
open QCheck2

let folder = Filename.dirname Sys.argv.(1)
let read name = In_channel.with_open_bin (Filename.concat folder (name ^ ".elm")) In_channel.input_all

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

let seated =
  let stubs =
    [
      ( "Git",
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
      );
      ( "Node",
        {elm|module Node exposing (hereFeed)

import Json.Decode as Decode
import Json.Encode as Encode
import Live


hereFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
hereFeed _ toMsg =
    Live.listen "node.here" toMsg
|elm}
      );
    ]
  in
  let harness =
    {elm|module Seated exposing (seated)

import Bus
import ClassicIde


seated : String -> String
seated told =
    let
        ( persons, kinds ) =
            case String.split "|" told of
                [ before, after ] ->
                    ( List.filter (not << String.isEmpty) (String.split "," before), List.filter (not << String.isEmpty) (String.split "," after) )

                _ ->
                    ( [], [] )

        waiting kind =
            case kind of
                "review" ->
                    Bus.Review

                "consent" ->
                    Bus.Consent

                "conflict" ->
                    Bus.Conflict

                _ ->
                    Bus.Question
    in
    case
        ClassicIde.seat
            (List.map (\person -> { person = person, name = person, colour = "cyan", role = "guest", screen = "", file = "", item = "", doing = "" }) persons)
            (List.indexedMap (\at kind -> { id = String.fromInt at, agent = "a1", title = "Which one?", waiting = waiting kind, options = [] }) kinds)
    of
        ClassicIde.Stage ->
            "stage"

        ClassicIde.Room ->
            "room"
|elm}
  in
  let entry = { Value.module_name = "Seated"; name = "seated" } in
  match Lang.compile_modules Lang.Calls.pure (libraries @ stubs @ [ ("ClassicIde", read "ClassicIde"); ("Seated", harness) ]) ~entries:[ entry ] with
  | Error report -> failwith report
  | Ok modules -> (
      let program = Interp.load ~budget:(Each 5_000_000) modules in
      match Interp.lookup program entry with
      | Ok (V_closure closure) -> (
          fun told ->
            match Result.map Wire.json (Interp.apply program closure (Value.V_string told)) with
            | Ok (`String seat) -> seat
            | Ok other -> failwith ("Seated.seated answered " ^ Yojson.Safe.to_string other)
            | Error _ -> failwith "Seated.seated stopped")
      | _ -> failwith "Seated.seated is not a function")

let compiled name =
  let entry = { Value.module_name = name; name = "main" } in
  Result.map (fun _ -> ()) (Lang.compile_modules Lang.Calls.pure (libraries @ [ (name, read name) ]) ~entries:[ entry ])

let case =
  Gen.(
    pair
      (list_size (int_range 0 4) (oneof_list [ "gleb"; "mira"; "sam" ]))
      (list_size (int_range 0 4) (oneof_list [ "question"; "consent"; "conflict"; "review" ])))

let print (persons, kinds) = Printf.sprintf "present [%s], waiting [%s]" (String.concat ", " persons) (String.concat ", " kinds)
let told (persons, kinds) = String.concat "," persons ^ "|" ^ String.concat "," kinds

let () =
  Pbt.run
    [
      Test.make ~name:"the Room exactly when a second person is present or a change waits for review, else the Stage" ~count:(Pbt.count 200) ~print case
        (fun ((persons, kinds) as case) ->
          let others = List.length (List.sort_uniq String.compare persons) >= 2 and review = List.mem "review" kinds in
          seated (told case) = match (others, review) with false, false -> "stage" | _ -> "room");
      Test.make ~name:"the seat reads who is present, not how many clients they opened" ~count:(Pbt.count 100) ~print case (fun ((persons, kinds) as case) ->
          seated (told case) = seated (told (persons @ persons, kinds)));
      Test.make ~name:"the review room and the Stage compile against the core's library" ~count:1 ~print:(fun _ -> "IdeRoom, IdeAgents") Gen.unit (fun () ->
          match (compiled "IdeRoom", compiled "IdeAgents") with
          | Ok (), Ok () -> true
          | Error report, _ | _, Error report -> Test.fail_reportf "%s" report);
    ]
