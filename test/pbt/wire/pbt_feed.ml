open QCheck2

let source =
  {elm|module Fed exposing (main)

import Feed exposing (Feed)
import Json.Decode as Decode
import Live


main : Live.Program (Feed Int) Decode.Value String
main =
    Live.program
        { init = ( Feed.Waiting, Cmd.none )
        , update = \value _ -> ( Feed.decode Decode.int value, Cmd.none )
        , view =
            \feed ->
                case Feed.map (\number -> number + 1) feed of
                    Feed.Waiting ->
                        "waiting"

                    Feed.Ready number ->
                        "ready " ++ String.fromInt number

                    Feed.Refused _ ->
                        "refused"

                    Feed.Garbled _ ->
                        "garbled"
        , subscriptions = \_ -> Live.listen "numbers" identity
        }
|elm}

let message =
  Gen.(
    oneof
      [
        map (fun number -> `Int number) (int_range (-1000) 1000);
        map (fun error -> `Assoc [ ("error", error) ]) Pbt.json;
        map (fun text -> `String text) Pbt.utf8;
        oneof_list [ `Null; `Bool true; `List [ `Int 1 ]; `Assoc [ ("value", `Int 1) ]; `Float 0.5 ];
      ])

let () =
  let main = { Value.module_name = "Fed"; name = "main" } in
  let program =
    match
      Lang.compile_modules (Lang.Calls.plugging [] Lang.Calls.pure) [ ("Feed", Widgets.Library.feed); ("Fed", source) ] ~entries:[ main ]
    with
    | Ok modules -> Interp.load ~budget:(Each 5_000_000) modules
    | Error report -> failwith report
  in
  let drawn live = match Live.drawn live with Ok view -> Wire.json view | Error _ -> `String "failed" in
  Pbt.run
    [
      Test.make ~name:"a feed shows its last message: the data, the integration's error, or a garbled report" ~count:(Pbt.count 200)
        ~print:(fun messages -> Yojson.Safe.to_string (`List messages))
        (Gen.list_size (Gen.int_range 0 6) message)
        (fun messages ->
          match Live.started program main with
          | Error _ -> Test.fail_report "the program did not start"
          | Ok (live, _) ->
              drawn live = `String "waiting"
              && fst
                   (List.fold_left
                      (fun (held, live) message ->
                        match Live.updated live (Value.V_json message) with
                        | Error _ -> (Test.fail_reportf "update failed on %s" (Yojson.Safe.to_string message), live)
                        | Ok (live, _) ->
                            let expected =
                              match message with
                              | `Int number -> Printf.sprintf "ready %d" (number + 1)
                              | `Assoc (("error", _) :: _) -> "refused"
                              | _ -> "garbled"
                            in
                            ( held && (drawn live = `String expected || Test.fail_reportf "%s drew %s" (Yojson.Safe.to_string message) (Yojson.Safe.to_string (drawn live))),
                              live ))
                      (true, live) messages));
    ]
