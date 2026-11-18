let () =
  let header = "(* Generated from protocol/schema; do not edit. *)\n\n" in
  let write path text = Out_channel.with_open_text path (fun channel -> output_string channel text) in
  match Sys.argv with
  | [| _; "ml"; path |] -> write path (header ^ Ocaml_out.structure Schema.protocol)
  | [| _; "mli"; path |] -> write path (header ^ Ocaml_out.signature Schema.protocol)
  | [| _; "elm"; path |] -> write path (Elm_out.module_ Schema.protocol)
  | _ -> failwith "usage: gen (ml|mli|elm) PATH"
