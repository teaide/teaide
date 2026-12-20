open QCheck2

let () =
  let open Toolchain.Config in
  let word = Gen.(map (fun tail -> "tool " ^ tail) string_printable) in
  let config =
    Gen.oneof
      [
        Gen.map (fun switch -> Opam_switch switch) word;
        Gen.map (fun (program, arguments) -> Command { program; arguments }) Gen.(pair word (list string_printable));
      ]
  in
  Pbt.run
    [
      Test.make ~name:"toolchain files and tool arguments round trip switches and command prefixes" ~count:(Pbt.count 500) ~print:to_string config
        (fun given -> of_string (to_string given) = Ok given && Derived.parsed arguments.of_json (to_string given) = Ok given);
      Test.make ~name:"the config rejects blank, empty, ambiguous and malformed choices" ~count:1 Gen.unit
        (fun () ->
          List.for_all (fun text -> Result.is_error (of_string text))
            [
              "{}";
              "{\"opam_switch\":\" \"}";
              "{\"command\":[]}";
              "{\"command\":[\" \"]}";
              "{\"command\":[\"env\",2]}";
              "{\"opam_switch\":\"work\",\"command\":[\"env\"]}";
              "{\"command\":[\"env\"],\"extra\":1}";
            ]);
    ]
