module Paths = Map.Make (String)

type entry = { path : string; outline : Outline.t option }

(** An entry as it was read: the file's size and time then, when it was read, and the digest of its text. *)
type kept = { entry : entry; size : int; mtime : float; read_at : float; digest : Digest.t }

type t = { root : string; files : kept Paths.t }

let refreshed t =
  let kept path =
    match Unix.stat (Filename.concat t.root path) with
    | exception Unix.Unix_error _ -> None
    | { st_size = size; st_mtime = mtime; _ } -> (
        let previous = Paths.find_opt path t.files in
        match previous with
        | Some kept when kept.size = size && kept.mtime = mtime && mtime < kept.read_at -. 1. -> Some kept
        | Some _ | None -> (
            let read_at = Unix.gettimeofday () in
            match size > 1_048_576 with
            | true -> Some { entry = { path; outline = None }; size; mtime; read_at; digest = Digest.string "" }
            | false -> (
                match In_channel.with_open_bin (Filename.concat t.root path) In_channel.input_all with
                | exception Sys_error _ -> None
                | text ->
                    let digest = Digest.string text in
                    Some
                      (Option.fold
                         ~none:{ entry = { path; outline = Option.map (fun language -> Outline.read language text) (Language.of_path path) }; size; mtime; read_at; digest }
                         ~some:(fun same -> { same with size; mtime; read_at })
                         (Option.bind previous (fun kept -> match Digest.equal kept.digest digest with true -> Some kept | false -> None))))))
  in
  { t with files = List.fold_left (fun files path -> Option.fold ~none:files ~some:(fun kept -> Paths.add path kept files) (kept path)) Paths.empty (Files.listed t.root) }

let built root = refreshed { root; files = Paths.empty }
let root t = t.root
let entries t = List.map (fun (_, kept) -> kept.entry) (Paths.bindings t.files)
