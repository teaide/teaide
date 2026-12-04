type t = { hunks : Protocol.hunk list; unshown : Protocol.unshown_file list }

let side = 256 * 1024
let total = 2 * 1024 * 1024

let of_changes changes =
  let blob =
    Option.map (fun text -> { Protocol.bytes = String.length text; digest = "sha256:" ^ Digestif.SHA256.(to_hex (digest_string text)) })
  in
  let shape text = match String.is_valid_utf_8 text && not (String.contains text '\000') with true -> `Text | false -> `Binary in
  let staged, _ =
    List.fold_left
      (fun (staged, spent) (change : Tools.change) ->
        let file = (change.path :> string) and sides = Option.to_list change.before @ Option.to_list change.after in
        let size = List.fold_left (fun sum text -> sum + String.length text) 0 sides in
        let unshown reason = ({ staged with unshown = { Protocol.file; reason; before = blob change.before; after = blob change.after } :: staged.unshown }, spent) in
        match
          ( List.fold_left (fun found text -> match (found, shape text) with `Text, `Text -> `Text | _ -> `Binary) `Text sides,
            match List.exists (fun text -> String.length text > side) sides || spent + size > total with true -> `Too_large | false -> `Fits )
        with
        | `Binary, _ -> unshown Unshown_binary
        | `Text, `Too_large -> unshown Unshown_too_large
        | `Text, `Fits ->
            ( { staged with hunks = { Protocol.file; before = Option.value ~default:"" change.before; after = Option.value ~default:"" change.after } :: staged.hunks },
              spent + size ))
      ({ hunks = []; unshown = [] }, 0)
      changes
  in
  { hunks = List.rev staged.hunks; unshown = List.rev staged.unshown }

let trackable ~root changes =
  let project = List.filter (fun (change : Tools.change) -> Tools.place (change.path :> string) = `Project) changes in
  match project with
  | [] -> Lwt.return changes
  | _ :: _ ->
      Lwt.map
        (fun out ->
          let ignored = String.split_on_char '\000' out in
          List.filter (fun (change : Tools.change) -> not (List.mem (change.path :> string) ignored)) changes)
        (Lwt.catch
           (fun () ->
             Lwt_process.pmap ~stderr:`Dev_null
               ("git", [| "git"; "-C"; root; "check-ignore"; "-z"; "--stdin" |])
               (String.concat "" (List.map (fun (change : Tools.change) -> (change.path :> string) ^ "\000") project)))
           (fun _ -> Lwt.return ""))
