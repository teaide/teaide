let () =
  let prefix = "../../examples/store/" in
  print_endline "let file = function";
  Array.iteri
    (fun i path ->
      if i > 0 then
        let name = String.sub path (String.length prefix) (String.length path - String.length prefix) in
        Printf.printf "  | %S -> Some %S\n" name (In_channel.with_open_bin path In_channel.input_all))
    Sys.argv;
  print_endline "  | _ -> None"
