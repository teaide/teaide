(* K0 for the widget maker: no direct write, process or model call outside teagent; core/servers is the one exception. *)

let reaches =
  [
    "Out_channel";
    "open_out";
    "Unix.openfile";
    "Lwt_unix.openfile";
    "Lwt_io.with_file";
    "Lwt_process";
    "Unix.create_process";
    "Unix.fork";
    "Sys.command";
    "Sys.mkdir";
    "Sys.remove";
    "Sys.rename";
    "Unix.mkdir";
    "Unix.unlink";
    "Unix.rename";
    "Yojson.Safe.to_file";
    "Llm.";
    "Model.turn";
  ]

let () =
  let files =
    List.concat_map
      (fun given ->
        match Sys.is_directory given with
        | true ->
            List.filter_map
              (fun name -> match Filename.extension name with ".ml" | ".mli" -> Some (Filename.concat given name) | _ -> None)
              (List.sort String.compare (Array.to_list (Sys.readdir given)))
        | false -> given :: List.filter Sys.file_exists [ given ^ "i" ])
      (List.tl (Array.to_list Sys.argv))
  in
  let found =
    List.concat_map
      (fun file ->
        List.concat
          (List.mapi
             (fun index line ->
               List.filter_map
                 (fun reach ->
                   let n = String.length reach in
                   Option.map
                     (fun _ -> Printf.sprintf "%s:%d: %s" file (index + 1) reach)
                     (List.find_opt (fun i -> String.sub line i n = reach) (List.init (max 0 (String.length line - n + 1)) Fun.id)))
                 reaches)
             (In_channel.with_open_bin file In_channel.input_lines)))
      files
  in
  match (files, found) with
  | [], _ ->
      print_endline "reach: no files to read";
      exit 1
  | _, [] -> Printf.printf "reach: %d files of the maker, the critic and the blueprints reach nothing past teagent\n" (List.length files)
  | _, found ->
      List.iter print_endline found;
      Printf.printf "reach: %d direct effects outside teagent\n" (List.length found);
      exit 1
