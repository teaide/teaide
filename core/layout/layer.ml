type error = Unreadable of Frame.error | Unnamed of string | Unwritable of { path : string; report : string }

let folder () =
  let home = Option.value (Sys.getenv_opt "HOME") ~default:"." in
  Filename.concat
    (match (Sys.getenv_opt "TEAIDE_CONFIG", Sys.getenv_opt "XDG_CONFIG_HOME") with
    | Some config, _ when config <> "" -> config
    | _, Some config when config <> "" -> Filename.concat config "teaide"
    | _ -> List.fold_left Filename.concat home [ ".config"; "teaide" ])
    "packs"

let save ~folder ~pack ~name json =
  match Frame.of_wire json with
  | Error (`Frame error) -> Error (`Layer (Unreadable error))
  | Ok _ when pack = "" || not (String.for_all (function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false) pack) -> Error (`Layer (Unnamed pack))
  | Ok frame -> (
      let dir = Filename.concat folder pack in
      let path = Filename.concat dir (Frame.module_name ~pack ~name ^ ".elm") in
      let rec made dir =
        if not (Sys.file_exists dir) then (
          made (Filename.dirname dir);
          Sys.mkdir dir 0o755)
      in
      match
        made dir;
        let temporary = path ^ ".tmp" in
        Out_channel.with_open_bin temporary (fun channel -> Out_channel.output_string channel (Frame.to_elm ~pack ~name frame));
        Sys.rename temporary path
      with
      | () -> Ok path
      | exception Sys_error report -> Error (`Layer (Unwritable { path; report })))
