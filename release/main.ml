let () =
  match Sys.argv with
  | [| _; "stamp"; template |] -> print_string (Release.stamped (In_channel.with_open_bin template In_channel.input_all))
  | [| _; "domain" |] -> print_endline Release.domain
  | [| _; "download-base" |] -> print_endline Release.download_base
  | [| _; "cloud-origin" |] -> print_endline Release.cloud_origin
  | _ ->
      prerr_endline "release (stamp TEMPLATE | domain | download-base | cloud-origin)";
      exit 2
