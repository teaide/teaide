type t = { root : string }

module Path = struct
  type project = t
  type t = { relative : string; absolute : string }
  type refusal = Outside | Missing

  let parse (project : project) text =
    let parts = String.split_on_char '/' text |> List.filter (fun part -> part <> "" && part <> ".") in
    let standing relative =
      match String.split_on_char '/' (String.lowercase_ascii relative) with
      | ".git" :: _ -> `Private
      | ".teaide" :: ("agents.json" | "integrations.json" | "toolchain.json" | "model.json" | "brief.md") :: [] -> `Shared
      | ".teaide" :: ("rules" | "threads" | "workspace") :: _ :: _ -> `Shared
      | ".teaide" :: _ -> `Private
      | _ -> `Shared
    in
    if text = "" || not (Filename.is_relative text) || List.mem ".." parts || String.contains text '\000' || standing (String.concat "/" parts) = `Private
    then Error (`Path Outside)
    else
      let absolute = List.fold_left Filename.concat project.root parts in
      match Unix.realpath absolute with
      | exception Unix.Unix_error _ -> Error (`Path Missing)
      | real when not (String.starts_with ~prefix:(project.root ^ "/") real) -> Error (`Path Outside)
      | real when standing (String.sub real (String.length project.root + 1) (String.length real - String.length project.root - 1)) = `Private ->
          Error (`Path Outside)
      | real -> (
          match (Unix.stat real).st_kind with
          | Unix.S_REG -> Ok { relative = String.concat "/" parts; absolute = real }
          | _ -> Error (`Path Missing))

  let relative t = t.relative
end

type reading = Text of { text : string; version : string } | Binary | Too_large of int

let at dir = { root = Unix.realpath dir }
let version text = Digestif.SHA256.(to_hex (digest_string text))

let list t ~query =
  let skipped name =
    String.starts_with ~prefix:"." name || List.mem name [ "_build"; "_opam"; "node_modules"; "dist" ]
  in
  let rec walk relative acc =
    if List.length acc > 20_000 then acc
    else
      let dir = if relative = "" then t.root else Filename.concat t.root relative in
      match Sys.readdir dir with
      | exception Sys_error _ -> acc
      | names ->
          Array.sort compare names;
          Array.fold_left
            (fun acc name ->
              let path = if relative = "" then name else relative ^ "/" ^ name in
              if skipped name then acc
              else
                match (Unix.lstat (Filename.concat t.root path)).st_kind with
                | Unix.S_DIR -> walk path acc
                | Unix.S_REG -> path :: acc
                | _ -> acc
                | exception Unix.Unix_error _ -> acc)
            acc names
  in
  let wanted = String.lowercase_ascii query in
  let matches path =
    let path = String.lowercase_ascii path in
    let rec from at index =
      if index = String.length wanted then true
      else
        match String.index_from_opt path at wanted.[index] with
        | Some found -> from (found + 1) (index + 1)
        | None -> false
    in
    from 0 0
  in
  walk "" []
  |> List.filter matches
  |> List.sort (fun a b -> compare (String.length a, a) (String.length b, b))
  |> List.filteri (fun index _ -> index < 50)

let read (path : Path.t) =
  let size = (Unix.stat path.absolute).st_size in
  if size > 2 * 1024 * 1024 then Too_large size
  else
    let text = In_channel.with_open_bin path.absolute In_channel.input_all in
    if String.is_valid_utf_8 text then Text { text; version = version text } else Binary

let write (path : Path.t) text =
  let mode = match Unix.stat path.absolute with { Unix.st_perm; _ } -> st_perm | exception Unix.Unix_error _ -> 0o644 in
  let temporary = Printf.sprintf "%s.teaide-%d-%s.tmp" path.absolute (Unix.getpid ()) (String.sub (version (Printf.sprintf "%f" (Unix.gettimeofday ()))) 0 8) in
  let descriptor = Unix.openfile temporary [ O_WRONLY; O_CREAT; O_EXCL; O_CLOEXEC ] mode in
  let channel = Unix.out_channel_of_descr descriptor in
  Fun.protect ~finally:(fun () -> close_out channel) (fun () -> output_string channel text);
  Unix.rename temporary path.absolute

let reveal (path : Path.t) =
  let program, args =
    match Sys.getenv_opt "TEAIDE_EDITOR" with
    | Some editor -> (editor, [| editor; path.absolute |])
    | None -> ("open", [| "open"; "-t"; path.absolute |])
  in
  Lwt.async (fun () -> Lwt.map ignore (Lwt_process.exec (program, args)))
