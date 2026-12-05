type t = { folder : string; id : string }

let opened folder =
  let file = Filename.concat folder "config-id" in
  let read () =
    match In_channel.with_open_bin file In_channel.input_all with
    | text -> ( match String.trim text with "" -> None | id -> Some id)
    | exception Sys_error _ -> None
  in
  let written () =
    Random.self_init ();
    let id = String.sub (Digest.to_hex (Digest.string (Printf.sprintf "%s %f %d %d" folder (Unix.gettimeofday ()) (Unix.getpid ()) (Random.bits ())))) 0 16 in
    let draft = Printf.sprintf "%s.%d.%s" file (Unix.getpid ()) id in
    match
      (let rec made folder =
         match Sys.file_exists folder with
         | true -> ()
         | false -> (
             made (Filename.dirname folder);
             try Unix.mkdir folder 0o755 with Unix.Unix_error (Unix.EEXIST, _, _) -> ())
       in
       made folder);
      Out_channel.with_open_bin draft (fun channel -> Out_channel.output_string channel (id ^ "\n"));
      Fun.protect ~finally:(fun () -> try Sys.remove draft with Sys_error _ -> ()) (fun () -> Unix.link draft file)
    with
    | () -> Some id
    | exception (Unix.Unix_error _ | Sys_error _) -> None
  in
  let derived () =
    let real = match Unix.realpath folder with real -> real | exception Unix.Unix_error _ -> folder in
    "path-" ^ String.sub (Digest.to_hex (Digest.string real)) 0 16
  in
  { folder; id = Option.value ~default:(derived ()) (List.find_map (fun found -> found ()) [ read; written; read ]) }

let folder t = t.folder
let id t = t.id
