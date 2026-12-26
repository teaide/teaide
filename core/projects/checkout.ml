type head = Branch of string | Detached of string | Unversioned
type kind = Main_folder | Worktree
type t = { path : string; head : head; kind : kind }
type error = Malformed of string

let of_porcelain text =
  let blocks =
    List.rev
      (List.fold_left
         (fun blocks line ->
           match (line, blocks) with
           | "", [] :: _ -> blocks
           | "", _ -> [] :: blocks
           | line, current :: rest -> (line :: current) :: rest
           | line, [] -> [ [ line ] ])
         [ [] ] (String.split_on_char '\n' text))
    |> List.filter_map (function [] -> None | lines -> Some (List.rev lines))
  in
  let split line = match String.index_opt line ' ' with Some at -> (String.sub line 0 at, String.sub line (at + 1) (String.length line - at - 1)) | None -> (line, "") in
  let read position lines =
    match List.map split lines with
    | ("worktree", path) :: attributes when path <> "" -> (
        let kind = match position with 0 -> Main_folder | _ -> Worktree in
        let given key = List.assoc_opt key attributes in
        match (given "bare", given "prunable", given "branch", given "detached", given "HEAD") with
        | Some _, _, _, _, _ | None, Some _, _, _, _ -> Ok None
        | None, None, Some reference, _, _ when reference <> "" ->
            let prefix = "refs/heads/" in
            let name =
              if String.starts_with ~prefix reference then String.sub reference (String.length prefix) (String.length reference - String.length prefix)
              else reference
            in
            Ok (Some { path; head = Branch name; kind })
        | None, None, _, Some _, Some commit when commit <> "" -> Ok (Some { path; head = Detached commit; kind })
        | None, None, _, _, _ -> Error (`Checkout (Malformed (String.concat "\n" lines))))
    | _ -> Error (`Checkout (Malformed (String.concat "\n" lines)))
  in
  Result.map (List.filter_map Fun.id)
    (List.fold_right
       (fun (position, lines) read_rest -> Result.bind read_rest (fun rest -> Result.map (fun one -> one :: rest) (read position lines)))
       (List.mapi (fun position lines -> (position, lines)) blocks)
       (Ok []))

let unversioned path = { path; head = Unversioned; kind = Main_folder }

let listed folder = Lwt.map (fun listed -> Result.bind listed of_porcelain) (Git.run folder [ "worktree"; "list"; "--porcelain" ])

let holding path listed =
  let real path = match Unix.realpath path with real -> real | exception Unix.Unix_error _ -> path in
  let sought = real path in
  List.fold_left
    (fun nearest checkout ->
      let folder = real checkout.path in
      match sought = folder || String.starts_with ~prefix:(folder ^ "/") sought with
      | false -> nearest
      | true -> (
          match nearest with
          | Some closer when String.length (real closer.path) >= String.length folder -> nearest
          | Some _ | None -> Some checkout))
    None listed

let to_protocol t owner : Protocol.checkout =
  {
    path = t.path;
    head = (match t.head with Branch name -> Head_branch { name } | Detached commit -> Head_detached { commit } | Unversioned -> Head_unversioned);
    kind = (match t.kind with Main_folder -> Main_folder | Worktree -> Linked_worktree);
    owner;
  }
