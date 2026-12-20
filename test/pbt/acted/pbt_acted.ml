open QCheck2

let words = Gen.(string_size ~gen:(oneof_list [ 'a'; 'b'; ' '; '.'; '/'; '-'; '_' ]) (int_range 0 12))
let labelled value = Value.V_labelled { sources = []; value }

let () =
  let count = Pbt.count 400 in
  Pbt.run
    [
      Test.make ~name:"acted: a file read counts its lines, a final newline closing the last one" ~count
        Gen.(triple words (list_size (int_range 1 30) (string_size ~gen:(oneof_list [ 'a'; ' '; ';' ]) (int_range 1 12))) bool)
        (fun (path, lines, closed) ->
          let text = String.concat "\n" lines ^ if closed then "\n" else "" in
          Acted.of_tool (Read path) (Ok (V_string text)) ~seconds:0.
          = Some (Protocol.Action_read { path; lines = Some (List.length lines) }));
      Test.make ~name:"acted: a search counts what it found" ~count
        Gen.(pair words (list_size (int_range 0 40) words))
        (fun (pattern, found) ->
          Acted.of_tool (Grep { pattern; glob = "*" }) (Ok (V_list (List.map (fun line -> Value.V_string line) found))) ~seconds:0.
          = Some (Protocol.Action_searched { pattern; matches = List.length found }));
      Test.make ~name:"acted: a command is done on exit 0 and failed with its code otherwise, keeping the end of its output" ~count
        Gen.(quad words (int_range 0 3) (string_size ~gen:(oneof_list [ 'x'; 'y'; '\n' ]) (int_range 0 20_000)) (float_range 0. 100.))
        (fun (command, code, out, seconds) ->
          match Acted.of_tool (Shell command) (Ok (V_record [ ("code", V_number (float_of_int code)); ("out", V_string out) ])) ~seconds with
          | Some (Action_ran { command = ran; outcome; output }) ->
              let ends = String.length output <= String.length out && String.ends_with ~suffix:output out in
              ran = command
              && outcome = (if code = 0 then Protocol.Ran_done { seconds } else Ran_failed { code })
              && String.length output <= Acted.kept
              && ends
              && (String.length out > Acted.kept || output = out)
          | Some _ | None -> false);
      Test.make ~name:"acted: a failed program's text comes back with its real lines, under the constructors around it" ~count
        Gen.(pair (oneof_list [ ("Check ", "", "Check"); ("Io (Refused ", ")", "Io Refused"); ("", "", "") ])
               (string_size ~gen:(oneof_list [ 'x'; ' '; '\n'; '\t'; '"'; '\\'; '\r'; '\027'; 'y' ]) (int_range 1 400)))
        (fun ((opening, closing, label), text) ->
          let failure = Acted.failure (opening ^ Value.to_elm (V_string text) ^ closing ^ "\n\nmain did not succeed, so nothing it changed was written.") in
          failure.said = text
          && (failure.label = label || (label = "" && failure.label = String.trim (List.hd (String.split_on_char '\n' (String.trim text))))));
      Test.make ~name:"acted: labels on a result change nothing" ~count
        Gen.(pair words (int_range 0 2))
        (fun (command, code) ->
          let result = Value.V_record [ ("code", V_number (float_of_int code)); ("out", V_string command) ] in
          let labelled_result = labelled (V_record [ ("code", labelled (V_number (float_of_int code))); ("out", labelled (V_string command)) ]) in
          Acted.of_tool (Shell command) (Ok result) ~seconds:1. = Acted.of_tool (Shell command) (Ok labelled_result) ~seconds:1.
          && Acted.of_tool (Read command) (Ok (labelled (V_string command))) ~seconds:0. = Acted.of_tool (Read command) (Ok (V_string command)) ~seconds:0.);
      Test.make ~name:"acted: a failed call or another tool is not an action" ~count words (fun text ->
          Acted.of_tool (Read text) (Error (V_string text)) ~seconds:0. = None
          && Acted.of_tool (Shell text) (Ok (V_string text)) ~seconds:0. = None
          && Acted.of_tool (Write { path = text; content = text }) (Ok V_unit) ~seconds:0. = None);
      Test.make ~name:"acted: a finished Codex command reads as the same action as a tool call" ~count
        Gen.(triple words (int_range 0 3) (int_range 0 100_000))
        (fun (command, code, ms) ->
          let item =
            Derived.Foreign.Foreign
              (`Assoc
              [ ("type", `String "commandExecution"); ("command", `String command); ("exitCode", `Int code); ("durationMs", `Int ms); ("aggregatedOutput", `String command) ])
          in
          Acted.of_codex item
          = Acted.of_tool (Shell command) (Ok (V_record [ ("code", V_number (float_of_int code)); ("out", V_string command) ])) ~seconds:(float_of_int ms /. 1000.)
          && Acted.of_codex (Foreign (`Assoc [ ("type", `String "commandExecution"); ("command", `String command) ])) = None
          && Acted.of_codex (Foreign (`Assoc [ ("type", `String "agentMessage"); ("text", `String command) ])) = None);
    ]
