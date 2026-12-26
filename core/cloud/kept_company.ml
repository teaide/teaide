let path config = Filename.concat config "company.json"

let read ~config =
  match Yojson.Safe.from_file (path config) with
  | json -> Result.to_option (Cloud_wire.Company.standing_of_json json)
  | exception (Sys_error _ | Yojson.Json_error _) -> None

let write ~config standing =
  let path = path config in
  try
    match standing with
    | None -> Sys.remove path
    | Some standing ->
        let temporary = path ^ ".tmp" in
        Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 temporary (fun channel ->
            Out_channel.output_string channel (Yojson.Safe.to_string (Cloud_wire.Company.standing_to_json standing)));
        Sys.rename temporary path
  with Sys_error _ -> ()
