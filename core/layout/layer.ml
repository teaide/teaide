type error = Unreadable of Frame.error | Unnamed of string | Unwritable of { path : string; report : string }

let save ~folder ~pack ~name json =
  match Frame.of_wire json with
  | Error (`Frame error) -> Error (`Layer (Unreadable error))
  | Ok _ when pack = "" || not (String.for_all (function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false) pack) -> Error (`Layer (Unnamed pack))
  | Ok frame -> (
      let dir = folder in
      let path = Filename.concat dir (Frame.module_name ~pack ~name ^ ".elm") in
      let rec made dir =
        if not (Sys.file_exists dir) then (
          made (Filename.dirname dir);
          Sys.mkdir dir 0o755)
      in
      match
        made dir;
        let temporary = path ^ ".tmp" in
        Result.map
          (fun source ->
            Out_channel.with_open_bin temporary (fun channel -> Out_channel.output_string channel source);
            Sys.rename temporary path)
          (Frame.to_elm ~pack ~name frame)
      with
      | Ok () -> Ok path
      | Error (`Module_name _) -> Error (`Layer (Unnamed pack))
      | exception Sys_error report -> Error (`Layer (Unwritable { path; report })))
