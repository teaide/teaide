open QCheck2

let () =
  let open Session_tools.Widget in
  let frame =
    Gen.map
      (fun (text, part) ->
        { tree = Derived.Foreign.Foreign (Jsonkit.Primitives.string_to_json text);
          parts = [ Derived.Foreign.Foreign (Protocol.widget_part_to_json part) ] })
      Gen.(pair string_printable (oneof_list [ Protocol.Holds_terminal; Protocol.Finds_in_files; Protocol.Embeds ]))
  in
  let result =
    Gen.oneof
      [ Gen.map (fun report -> Compile_failed { report }) Gen.string_printable;
        Gen.map (fun report -> Stopped { failure = Derived.Foreign.Foreign (Protocol.widget_failure_to_json (Interpreter_stuck { report })) }) Gen.string_printable;
        Gen.map (fun frame -> Running frame) frame ]
  in
  let action =
    Gen.oneof
      [ Gen.map (fun frame -> Changed frame) frame; Gen.map (fun frame -> Unchanged frame) frame;
        Gen.map (fun report -> Failed { report }) Gen.string_printable ]
  in
  Pbt.run
    [
      Test.make ~name:"native widget build reports preserve the failure or the live frame" ~count:(Pbt.count 400) result
        (fun result -> Derived.read build_result_of_json (build_result_to_json result :> Yojson.Safe.t) = Ok result);
      Test.make ~name:"an action's unchanged frame stays distinct from a changed frame" ~count:(Pbt.count 400) action
        (fun action -> Derived.read act_result_of_json (act_result_to_json action :> Yojson.Safe.t) = Ok action);
    ]
