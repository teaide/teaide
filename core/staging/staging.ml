type t = { hunks : Protocol.hunk list; unshown : Protocol.unshown_file list }

type counts = { added : int; removed : int }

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

let counted (hunk : Protocol.hunk) =
  let lines = function
    | "" -> [||]
    | text -> Array.of_list (String.split_on_char '\n' (match String.ends_with ~suffix:"\n" text with true -> String.sub text 0 (String.length text - 1) | false -> text))
  in
  let a = lines hunk.before and b = lines hunk.after in
  let n = Array.length a and m = Array.length b in
  let rec head at = match at < n && at < m && String.equal a.(at) b.(at) with true -> head (at + 1) | false -> at in
  let first = head 0 in
  let rec tail at = match at < n - first && at < m - first && String.equal a.(n - 1 - at) b.(m - 1 - at) with true -> tail (at + 1) | false -> at in
  let last = tail 0 in
  let wide = n - first - last and high = m - first - last in
  let reach = wide + high in
  let distance =
    match reach with
    | 0 -> 0
    | _ ->
        let furthest = Array.make ((2 * reach) + 2) 0 and offset = reach + 1 in
        let rec slide x k = match x < wide && x - k < high && String.equal a.(first + x) b.(first + x - k) with true -> slide (x + 1) k | false -> x in
        let rec round d =
          match d > min reach 4000 with
          | true -> reach
          | false ->
              let rec diagonal k =
                match k > d with
                | true -> round (d + 1)
                | false -> (
                    let start =
                      match k = -d || (k <> d && furthest.(offset + k - 1) < furthest.(offset + k + 1)) with
                      | true -> furthest.(offset + k + 1)
                      | false -> furthest.(offset + k - 1) + 1
                    in
                    let x = slide start k in
                    furthest.(offset + k) <- x;
                    match x >= wide && x - k >= high with true -> d | false -> diagonal (k + 2))
              in
              diagonal (-d)
        in
        round 0
  in
  let same = (reach - distance) / 2 in
  { added = high - same; removed = wide - same }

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

module Verdicts = struct
  type t = (Protocol.hunk * Protocol.file_ruling option) list
  type outcome = Pending | Accepted of { discarded : string list } | Rejected

  let staged hunks = List.map (fun hunk -> (hunk, None)) hunks

  let rule ~file ruling t =
    match List.find_opt (fun ((hunk : Protocol.hunk), _) -> String.equal hunk.file file) t with
    | None -> Error `Unknown
    | Some (_, Some _) -> Error `Decided
    | Some (_, None) -> Ok (List.map (fun ((hunk : Protocol.hunk), was) -> (hunk, if String.equal hunk.file file then Some ruling else was)) t)

  let outcome t =
    match List.for_all (fun (_, ruled) -> Option.is_some ruled) t with
    | false -> Pending
    | true -> (
        match List.exists (fun (_, ruled) -> ruled = Some Protocol.File_accept) t with
        | false -> Rejected
        | true -> Accepted { discarded = List.filter_map (fun ((hunk : Protocol.hunk), ruled) -> if ruled = Some Protocol.File_discard then Some hunk.file else None) t })

  let of_events diff events =
    let closed_as ruling = List.map (fun (hunk, was) -> (hunk, Some (Option.value ~default:ruling was))) in
    List.fold_left
      (fun found (event : Protocol.event) ->
        match event.body with
        | Diff_staged staged when staged.diff = diff -> Some (List.map (fun hunk -> (hunk, None)) staged.hunks)
        | Diff_file_ruled ruled when ruled.diff = diff -> Option.map (fun t -> Result.value ~default:t (rule ~file:ruled.file ruled.ruling t)) found
        | Diff_accepted settled when settled.diff = diff -> Option.map (closed_as Protocol.File_accept) found
        | (Diff_rejected { diff = settled } | Diff_returned { diff = settled; _ }) when settled = diff -> Option.map (closed_as Protocol.File_discard) found
        | _ -> found)
      None events

  let changes diff t =
    List.map
      (fun ((hunk : Protocol.hunk), ruled) : Protocol.chat_change ->
        {
          diff;
          file = hunk.file;
          status = (match (hunk.before, hunk.after) with "", _ -> Change_added | _, "" -> Change_deleted | _ -> Change_modified);
          before = hunk.before;
          after = hunk.after;
          standing = Option.fold ~none:Protocol.Change_undecided ~some:(function Protocol.File_accept -> Protocol.Change_accepted | File_discard -> Change_discarded) ruled;
        })
      t
end
