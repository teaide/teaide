type t = App_window of string | Default_browser of string
type error = No_display | No_browser

let open_ address =
  let set variable = Option.bind (Sys.getenv_opt variable) (function "" -> None | value -> Some value) in
  let on_path program =
    List.find_map
      (fun folder -> let path = Filename.concat folder program in if Sys.file_exists path then Some path else None)
      (String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH")))
  in
  let launched opener =
    let program, arguments = match opener with App_window chrome -> (chrome, [ "--app=" ^ address ]) | Default_browser path -> (path, [ address ]) in
    let detached =
      Unix.create_process "/bin/sh"
        (Array.of_list ("sh" :: "-c" :: "\"$0\" \"$@\" </dev/null >/dev/null 2>&1 &" :: program :: arguments))
        Unix.stdin Unix.stdout Unix.stderr
    in
    (try ignore (Unix.waitpid [] detached) with Unix.Unix_error _ -> ());
    opener
  in
  let found chrome opener =
    Option.to_result ~none:(`Window No_browser)
      (Option.map launched
         (Option.fold ~none:(Option.map (fun path -> Default_browser path) (on_path opener)) ~some:(fun chrome -> Some (App_window chrome)) chrome))
  in
  match (Platform.local (), List.find_map set [ "WAYLAND_DISPLAY"; "DISPLAY" ]) with
  | Ok { os = Darwin; _ }, _ -> found (Design.Browser.chrome ()) "open"
  | _, None -> Error (`Window No_display)
  | _, Some _ ->
      found (Option.bind (Design.Browser.chrome ()) (fun path -> match String.starts_with ~prefix:"/Applications/" path with true -> None | false -> Some path)) "xdg-open"

let explained = function
  | No_display -> "there is no desktop session here (neither DISPLAY nor WAYLAND_DISPLAY is set)"
  | No_browser -> "no Chrome, Chromium or xdg-open was found on the PATH"
