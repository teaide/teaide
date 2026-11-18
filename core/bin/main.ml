let () =
  let project, shell =
    match Array.to_list Sys.argv with
    | [ _ ] -> (Sys.getcwd (), None)
    | [ _; project ] -> (project, None)
    | [ _; project; "--shell"; shell ] -> (project, Some shell)
    | _ -> failwith "usage: teaide [PROJECT] [--shell DIR]"
  in
  let root =
    Option.value shell
      ~default:
        (List.fold_left Filename.concat (Filename.dirname Sys.executable_name)
           [ Filename.parent_dir_name; Filename.parent_dir_name; "shell"; "www" ])
  in
  match Log.open_ ~dir:project with
  | Error (`Log (Log.Unreadable reason)) -> prerr_endline ("teaide: cannot open the log: " ^ reason); exit 1
  | Error (`Log (Log.Corrupt { line; reason })) ->
      Printf.eprintf "teaide: log line %d is corrupt: %s\n" line reason;
      exit 1
  | Ok log ->
      Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
      let root_dir = project in
      let project = Workspace.at project in
      let session = Protocol.Session_id (Printf.sprintf "s_%x" (int_of_float (Unix.time ()))) in
      let hub = Integration.Hub.start ~project:root_dir ~path:(Integration.Hub.near Sys.executable_name) in
      let host = Widgets.Host.create log ~hub ~project:root_dir ~session in
      Lwt_main.run
        (Lwt.bind
           (Server.start ~root ~log
              {
                handle =
                  (fun ~reply command ->
                    match Widgets.Blueprint.ordered command with
                    | Some order -> reply (Widgets.Blueprint.replied (Widgets.Host.make host order))
                    | None -> (
                        match (command : Protocol.command) with
                        | Widget_event { widget; path; text } -> Widgets.Host.event host ~widget ~path ~text ~reply
                        | Tool_call { call; integration; tool; arguments } ->
                            Lwt.bind (Integration.Hub.call hub ~integration ~tool arguments) (function
                              | Ok result -> reply (Protocol.Tool_answered { call; result })
                              | Error reason -> reply (Protocol.Tool_refused { call; reason }))
                        | Input_submit { text } -> (
                            match Maker.wish text with
                            | Some wish ->
                                Lwt.async (fun () -> Maker.ask log ~project:root_dir ~reply wish);
                                Lwt.return_unit
                            | None -> Kernel.handle log project ~session ~reply command)
                        | _ -> Kernel.handle log project ~session ~reply command));
              })
           (fun started ->
             Printf.printf "TeaIDE: %s\nлог: %d событий\n%!" started.url (Log.last log);
             Lwt.async (fun () -> Widgets.Host.run host);
             started.stopped))
