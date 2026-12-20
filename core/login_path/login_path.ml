let merged ~current ~login =
  let entries path = List.filter (fun entry -> String.length entry > 0) (String.split_on_char ':' path) in
  String.concat ":" (List.fold_left (fun kept entry -> match List.mem entry kept with true -> kept | false -> kept @ [ entry ]) [] (entries current @ entries login))

let adopted () =
  let current = Option.value ~default:"" (Sys.getenv_opt "PATH") in
  match (Sys.getenv_opt "SHELL", Sys.getenv_opt "TEAIDE_LOGIN_PATH") with
  | Some _, Some earlier when earlier = current -> Lwt.return_unit
  | None, _ -> Lwt.return_unit
  | Some shell, (Some _ | None) ->
      let file = Filename.temp_file "teaide-login" ".path" and patience = Duration.of_seconds 5. in
      let asked = "printf '%s' \"$PATH\" > " ^ Filename.quote file in
      Lwt.map
        (fun () ->
          let login = match In_channel.with_open_bin file In_channel.input_all with text -> text | exception Sys_error _ -> "" in
          (try Sys.remove file with Sys_error _ -> ());
          let path = merged ~current ~login in
          Unix.putenv "PATH" path;
          Unix.putenv "TEAIDE_LOGIN_PATH" path)
        (Lwt.catch
           (fun () ->
             Lwt.map ignore
               (Lwt_process.exec ~timeout:(Duration.to_seconds patience) ~stdin:`Dev_null ~stdout:`Dev_null ~stderr:`Dev_null (shell, [| shell; "-l"; "-i"; "-c"; asked |])))
           (fun _ -> Lwt.return_unit))
