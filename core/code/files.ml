let first most root =
  let regular path = match (Unix.stat (Filename.concat root path)).st_kind with S_REG -> true | _ -> false | exception Unix.Unix_error _ -> false in
  let ours path = not (List.exists (fun prefix -> String.starts_with ~prefix path) [ ".git/"; ".teaide/" ]) in
  let walked () =
    let rec walk relative =
      match Sys.readdir (Filename.concat root relative) with
      | exception Sys_error _ -> []
      | names ->
          List.concat_map
            (fun name ->
              let path = match relative with "" -> name | _ -> relative ^ "/" ^ name in
              match (Unix.lstat (Filename.concat root path)).st_kind with
              | exception Unix.Unix_error _ -> []
              | S_DIR -> (
                  match name.[0] = '.' || List.mem name [ "_build"; "node_modules"; "_opam"; "target" ] with true -> [] | false -> walk path)
              | S_REG -> [ path ]
              | S_LNK | S_CHR | S_BLK | S_FIFO | S_SOCK -> [])
            (Array.to_list names)
    in
    walk ""
  in
  let found =
    Option.fold ~none:(walked ())
      ~some:(fun out -> List.filter (fun path -> path <> "") (String.split_on_char '\000' out))
      (match Git_program.read ~input:Inherit ~errors:Quiet [ "-C"; root; "ls-files"; "-z"; "--cached"; "--others"; "--exclude-standard" ] In_channel.input_all with
      | Ok (Unix.WEXITED 0, out) -> Some out
      | Ok _ | Error (`Git_program Git_program.Not_installed) | exception Unix.Unix_error _ -> None)
  in
  List.of_seq (Seq.take most (Seq.filter regular (List.to_seq (List.sort_uniq String.compare (List.filter ours found)))))

let listed root = first max_int root

let most_read = 1_048_576

let text root path =
  let full = Filename.concat root path in
  match (Unix.stat full).st_size > most_read with
  | true | (exception Unix.Unix_error _) -> None
  | false -> ( match In_channel.with_open_bin full In_channel.input_all with exception Sys_error _ -> None | text -> Some text)
