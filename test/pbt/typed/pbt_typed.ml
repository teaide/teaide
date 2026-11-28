open QCheck2

let calls = [ "answer"; "answerFile"; "grep"; "runCommand"; "feed"; "value" ]

let shape =
  let key = Gen.oneof [ Pbt.key; Gen.oneof_list [ "type"; "in"; "a-b"; "aB"; ""; "1x"; "Path"; "path"; "exit code"; "files"; "entries"; "matches"; "status" ] ] in
  let need = Gen.oneof_list [ Integration.Schema.Required; Optional ] in
  Gen.(
    sized_size (int_range 0 4)
      (fix (fun self depth ->
           let leaf = oneof_list Integration.Schema.[ Text; Whole; Fraction; Truth; Any ] in
           match depth with
           | 0 -> leaf
           | _ ->
               oneof_weighted
                 [
                   (3, leaf);
                   (2, map (fun shape -> Integration.Schema.Many shape) (self (depth - 1)));
                   ( 1,
                     map
                       (fun (shape : Integration.Schema.t) -> match shape with Nullable _ | Any -> shape | shape -> Nullable shape)
                       (self (depth - 1)) );
                   ( 3,
                     map
                       (fun fields ->
                         Integration.Schema.Fields
                           (List.fold_left
                              (fun kept (field : Integration.Schema.field) -> if List.exists (fun (seen : Integration.Schema.field) -> seen.key = field.key) kept then kept else kept @ [ field ])
                              [] fields))
                       (list_size (int_range 1 5) (map3 (fun key need shape -> { Integration.Schema.key; need; shape }) key need (self (depth - 1)))) );
                 ])))

let rec fitting (shape : Integration.Schema.t) : Yojson.Safe.t Gen.t =
  let any =
    Gen.(
      sized_size (int_range 0 3)
        (fix (fun self depth ->
             let scalar =
               oneof
                 [
                   pure `Null;
                   map (fun truth -> `Bool truth) bool;
                   map (fun number -> `Int number) (int_range (-1_000_000) 1_000_000);
                   map (fun text -> `String text) Pbt.utf8;
                 ]
             in
             match depth with
             | 0 -> scalar
             | _ ->
                 oneof
                   [
                     scalar;
                     map (fun items -> `List items) (list_size (int_range 0 3) (self (depth - 1)));
                     map
                       (fun members -> `Assoc (List.fold_left (fun kept (key, value) -> if List.mem_assoc key kept then kept else kept @ [ (key, value) ]) [] members))
                       (list_size (int_range 0 3) (pair Pbt.key (self (depth - 1))));
                   ])))
  in
  match shape with
  | Text -> Gen.map (fun text -> `String text) Pbt.utf8
  | Whole -> Gen.map (fun number -> `Int number) (Gen.int_range (-1_000_000_000) 1_000_000_000)
  | Fraction -> Gen.(oneof [ map (fun number -> `Float number) (float_range (-1e9) 1e9); map (fun number -> `Int number) (int_range (-1000) 1000) ])
  | Truth -> Gen.map (fun truth -> `Bool truth) Gen.bool
  | Any -> any
  | Many shape -> Gen.map (fun items -> `List items) (Gen.list_size (Gen.int_range 0 3) (fitting shape))
  | Nullable shape -> Gen.oneof [ Gen.pure `Null; fitting shape ]
  | Fields fields ->
      let member (field : Integration.Schema.field) =
        match field.need with
        | Required -> Gen.map (fun value -> [ (field.key, value) ]) (fitting field.shape)
        | Optional -> Gen.oneof [ Gen.pure []; Gen.pure [ (field.key, `Null) ]; Gen.map (fun value -> [ (field.key, value) ]) (fitting field.shape) ]
      in
      let extra =
        Gen.map
          (List.filter (fun (key, _) -> not (List.exists (fun (field : Integration.Schema.field) -> field.key = key) fields)))
          (Gen.list_size (Gen.int_range 0 2) (Gen.pair (Gen.oneof_list [ "extra"; "more"; "z" ]) any))
      in
      Gen.map2
        (fun members extra -> `Assoc (List.fold_left (fun kept (key, value) -> if List.mem_assoc key kept then kept else kept @ [ (key, value) ]) [] (List.concat members @ extra)))
        (Gen.flatten_list (List.map member fields))
        extra

let rec plain (json : Yojson.Safe.t) : Yojson.Safe.t =
  match json with
  | `Int number -> `Float (float_of_int number)
  | `Float number -> `Float (if number = 0. then 0. else number)
  | `Intlit text -> `Float (float_of_string text)
  | `List items -> `List (List.map plain items)
  | `Assoc members -> `Assoc (List.sort (fun (a, _) (b, _) -> compare a b) (List.map (fun (key, value) -> (key, plain value)) members))
  | other -> other

let rec kept (shape : Integration.Schema.t) (json : Yojson.Safe.t) : Yojson.Safe.t =
  match (shape, json) with
  | Fields fields, `Assoc members ->
      `Assoc
        (List.filter_map
           (fun (field : Integration.Schema.field) ->
             match (List.assoc_opt field.key members, field.need) with
             | None, _ | Some `Null, Optional -> None
             | Some value, (Required | Optional) -> Some (field.key, kept field.shape value))
           fields)
  | Many shape, `List items -> `List (List.map (kept shape) items)
  | Nullable shape, value when value <> `Null -> kept shape value
  | _, value -> value

let program (tools : Integration.Typed.tool list) (picked : Integration.Typed.tool) =
  let typed = Integration.Typed.declared tools in
  let stubs =
    List.concat_map
      (fun (tool : Integration.Typed.tool) ->
        [
          Printf.sprintf "%s : Encode.Value -> Task String Decode.Value\n%s _ =\n    Agent.fail \"stub\"\n" tool.call tool.call;
          Printf.sprintf "%sFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg\n%sFeed _ _ =\n    Sub.none\n" tool.call tool.call;
        ])
      tools
  in
  String.concat "\n\n"
    ([
       "module Trip exposing (main)\n\nimport Agent exposing (Task)\nimport Feed exposing (Feed)\nimport Json.Decode as Decode\nimport Json.Encode as Encode\nimport Live\n";
       Printf.sprintf
         "main =\n    Live.program\n        { init = ( Encode.null, Cmd.none )\n        , update = \\value _ -> ( roundTrip value, Cmd.none )\n        , view = \\model -> model\n        , subscriptions = \\_ -> Sub.none\n        }\n";
       Printf.sprintf
         "roundTrip : Decode.Value -> Encode.Value\nroundTrip value =\n    case Decode.decodeValue %s value of\n        Ok answer ->\n            Encode.object [ ( \"ok\", %s answer ) ]\n\n        Err error ->\n            Encode.object [ ( \"error\", Encode.string (Decode.errorToString error) ) ]\n"
         (Integration.Typed.decoder picked.call) (Integration.Typed.encoder picked.call);
     ]
    @ stubs @ [ typed.outline; typed.coders ])

let () =
  let main = { Value.module_name = "Trip"; name = "main" } in
  let compiled source = Lang.compile_modules (Lang.Calls.plugging [] Lang.Calls.pure) [ ("Feed", Widgets.Library.feed); ("Trip", source) ] ~entries:[ main ] in
  let tools =
    Gen.(
      list_size (int_range 1 3) (pair (oneof_list calls) (pair (oneof_list [ Integration.Client.Reads; Changes ]) shape))
      |> map (fun tools ->
             List.fold_left
               (fun kept (call, (access, answer)) -> if List.exists (fun (tool : Integration.Typed.tool) -> tool.call = call) kept then kept else kept @ [ { Integration.Typed.call; access; answer } ])
               [] tools))
  in
  let case = Gen.(tools >>= fun tools -> oneof_list tools >>= fun picked -> map (fun values -> (tools, picked, values)) (list_size (int_range 1 4) (fitting picked.answer))) in
  let printed (tools, (picked : Integration.Typed.tool), values) =
    Printf.sprintf "picked %s\n%s\nvalues %s" picked.call (program tools picked) (Yojson.Safe.to_string (`List values))
  in
  Pbt.run
    [
      Test.make ~name:"a generated decoder and encoder round-trip every answer that fits the schema" ~count:(Pbt.count 60) ~print:printed case
        (fun (tools, picked, values) ->
          match compiled (program tools picked) with
          | Error report -> Test.fail_reportf "the typed module does not compile:\n%s" report
          | Ok modules -> (
              let interpreted = Interp.load ~budget:(Each 5_000_000) modules in
              match Live.started interpreted main with
              | Error _ -> Test.fail_report "the program did not start"
              | Ok (live, _) ->
                  List.for_all
                    (fun value ->
                      match Result.map (fun (live, _) -> Live.drawn live) (Live.updated live (Value.V_json value)) with
                      | Ok (Ok drawn) -> (
                          match Wire.json drawn with
                          | `Assoc [ ("ok", back) ] ->
                              plain back = plain (kept picked.answer value)
                              || Test.fail_reportf "%s came back as %s" (Yojson.Safe.to_string value) (Yojson.Safe.to_string back)
                          | other -> Test.fail_reportf "%s did not decode: %s" (Yojson.Safe.to_string value) (Yojson.Safe.to_string other))
                      | Ok (Error _) | Error _ -> Test.fail_reportf "the round trip of %s failed to run" (Yojson.Safe.to_string value))
                    values));
      Test.make ~name:"a decoder refuses an answer whose required member has another type" ~count:(Pbt.count 40) ~print:printed
        Gen.(
          tools >>= fun tools ->
          oneof_list tools >>= fun picked ->
          map (fun value -> (tools, { picked with answer = Fields [ { key = "count"; need = Required; shape = Whole }; { key = "rest"; need = Optional; shape = picked.answer } ] }, [ value ])) (fitting picked.answer))
        (fun (tools, picked, values) ->
          let tools = List.map (fun (tool : Integration.Typed.tool) -> if tool.call = picked.call then picked else tool) tools in
          match compiled (program tools picked) with
          | Error report -> Test.fail_reportf "the typed module does not compile:\n%s" report
          | Ok modules -> (
              let interpreted = Interp.load ~budget:(Each 5_000_000) modules in
              match Live.started interpreted main with
              | Error _ -> Test.fail_report "the program did not start"
              | Ok (live, _) ->
                  List.for_all
                    (fun value ->
                      let wrong = `Assoc [ ("count", `String "seven"); ("rest", value) ] in
                      match Result.map (fun (live, _) -> Live.drawn live) (Live.updated live (Value.V_json wrong)) with
                      | Ok (Ok drawn) -> (
                          match Wire.json drawn with
                          | `Assoc [ ("error", `String report) ] -> String.length report > 0
                          | other -> Test.fail_reportf "%s decoded as %s" (Yojson.Safe.to_string wrong) (Yojson.Safe.to_string other))
                      | Ok (Error _) | Error _ -> Test.fail_report "the program failed to run")
                    values));
    ]
