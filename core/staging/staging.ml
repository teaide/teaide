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

  let settle ruling t = List.map (fun (hunk, was) -> (hunk, Some (Option.value ~default:ruling was))) t

  let outcome t =
    match List.for_all (fun (_, ruled) -> Option.is_some ruled) t with
    | false -> Pending
    | true -> (
        match List.exists (fun (_, ruled) -> ruled = Some Protocol.File_accept) t with
        | false -> Rejected
        | true -> Accepted { discarded = List.filter_map (fun ((hunk : Protocol.hunk), ruled) -> if ruled = Some Protocol.File_discard then Some hunk.file else None) t })

  let of_events diff events =
    List.fold_left
      (fun found (event : Protocol.event) ->
        match event.body with
        | Diff_staged staged when staged.diff = diff -> Some (List.map (fun hunk -> (hunk, None)) staged.hunks)
        | Diff_file_ruled ruled when ruled.diff = diff -> Option.map (fun t -> Result.value ~default:t (rule ~file:ruled.file ruled.ruling t)) found
        | Diff_accepted settled when settled.diff = diff -> Option.map (settle Protocol.File_accept) found
        | (Diff_rejected { diff = settled } | Diff_returned { diff = settled; _ }) when settled = diff -> Option.map (settle Protocol.File_discard) found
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

module Landed = struct
  type entry = { diff : Protocol.diff_id; checkout : string; files : Protocol.applied_file list; verdicts : Verdicts.t }
  type t = entry list
  type step = Kept | Restored of { checkout : string; change : Tools.change; diffs : Protocol.diff_id list }

  let written ~checkout changes =
    let open Lwt.Syntax in
    let place = Tools.at checkout in
    let text side = Option.fold ~none:true ~some:(fun text -> String.is_valid_utf_8 text && not (String.contains text '\000')) side in
    let merged ~ours ~base ~theirs =
      let files =
        List.map
          (fun content ->
            let file = Filename.temp_file "teaide-merge" "" in
            Out_channel.with_open_bin file (fun channel -> output_string channel content);
            file)
          [ ours; base; theirs ]
      in
      Lwt.finalize
        (fun () ->
          Lwt.catch
            (fun () ->
              Lwt_process.with_process_in ~stderr:`Dev_null
                ("git", Array.of_list ("git" :: "merge-file" :: "-p" :: files))
                (fun process ->
                  let* merged = Lwt_io.read process#stdout in
                  let+ status = process#status in
                  match status with Unix.WEXITED 0 -> Some merged | WEXITED _ | WSIGNALED _ | WSTOPPED _ -> None))
            (fun _ -> Lwt.return_none))
        (fun () ->
          List.iter (fun file -> try Sys.remove file with Sys_error _ -> ()) files;
          Lwt.return_unit)
    in
    let* taken =
      Lwt_list.map_s
        (fun (change : Tools.change) ->
          let* now = Tools.read place change.path in
          let refused = Lwt.return (Error (change.path :> string)) in
          match now with
          | Error (`Tools (Tools.Denied _ | Conflict _ | Unavailable _)) -> refused
          | Ok _ | Error (`Tools (Tools.Not_found _)) -> (
              let now = Result.to_option now in
              match (now, change.before, change.after) with
              | now, _, after when Option.equal String.equal now after -> Lwt.return (Ok None)
              | now, before, _ when Option.equal String.equal now before -> Lwt.return (Ok (Some change))
              | Some ours, Some base, Some theirs when List.for_all text [ now; change.before; change.after ] ->
                  Lwt.map
                    (Option.fold ~none:(Error (change.path :> string)) ~some:(fun merged ->
                         Ok (Some { change with before = Some ours; after = Some merged })))
                    (merged ~ours ~base ~theirs)
              | _ -> refused))
        (List.filter (fun (change : Tools.change) -> Tools.place (change.path :> string) = `Project) changes)
    in
    match List.filter_map (function Error path -> Some path | Ok _ -> None) taken with
    | _ :: _ as clashing -> Lwt.return (Error ("the person's checkout has other changes in " ^ String.concat ", " clashing ^ " that do not merge with yours"))
    | [] ->
        let kept = List.filter_map (function Ok kept -> kept | Error _ -> None) taken in
        Lwt.map
          (Result.fold ~ok:(fun () -> Ok kept) ~error:(fun (`Tools (Tools.Not_found reason | Denied reason | Conflict reason | Unavailable reason)) -> Error reason))
          (Tools.commit place kept)

  let files changes =
    List.map
      (fun (change : Tools.change) : Protocol.applied_file ->
        {
          file = (change.path :> string);
          status = (match (change.before, change.after) with None, _ -> Change_added | _, None -> Change_deleted | Some _, Some _ -> Change_modified);
        })
      changes

  let of_events events =
    List.filter_map
      (fun (event : Protocol.event) ->
        match event.body with
        | Diff_applied { diff; checkout; files } ->
            Some { diff; checkout; files; verdicts = Option.value ~default:(Verdicts.staged []) (Verdicts.of_events diff events) }
        | _ -> None)
      events

  let ruled diff ~file ruling t =
    let rec from = function [] -> None | entry :: later when entry.diff = diff -> Some (entry, later) | _ :: rest -> from rest in
    Option.fold ~none:(Error `Not_applied)
      ~some:(fun (entry, later) ->
        Result.bind (Verdicts.rule ~file ruling entry.verdicts) (fun _ ->
            match ruling with
            | Protocol.File_accept -> Ok Kept
            | File_discard ->
                let rec chained = function
                  | [] -> Ok []
                  | next :: rest -> (
                      match List.find_opt (fun ((hunk : Protocol.hunk), _) -> String.equal hunk.file file) next.verdicts with
                      | None -> chained rest
                      | Some (_, None) -> Result.map (fun more -> next :: more) (chained rest)
                      | Some (_, Some Protocol.File_discard) -> Ok []
                      | Some (_, Some File_accept) -> Error `Kept_later)
                in
                let side (found : entry) =
                  let status =
                    Option.value ~default:Protocol.Change_modified
                      (List.find_map (fun (applied : Protocol.applied_file) -> if String.equal applied.file file then Some applied.status else None) found.files)
                  in
                  let hunk = List.find_map (fun ((hunk : Protocol.hunk), _) -> if String.equal hunk.file file then Some hunk else None) found.verdicts in
                  ( Option.bind hunk (fun (hunk : Protocol.hunk) -> match status with Change_added -> None | Change_modified | Change_deleted -> Some hunk.before),
                    Option.bind hunk (fun (hunk : Protocol.hunk) -> match status with Change_deleted -> None | Change_modified | Change_added -> Some hunk.after) )
                in
                Result.bind (chained (List.filter (fun (next : entry) -> String.equal next.checkout entry.checkout) later)) (fun chain ->
                    Result.map
                      (fun path ->
                        Restored
                          {
                            checkout = entry.checkout;
                            change = { path; before = snd (side (List.fold_left (fun _ next -> next) entry chain)); after = fst (side entry) };
                            diffs = entry.diff :: List.map (fun (next : entry) -> next.diff) chain;
                          })
                      (Result.map_error (fun (`Tools _) -> `Unknown) (Tools.Path.of_string file)))))
      (from t)

  let carried = function
    | Kept -> Lwt.return_ok ()
    | Restored { checkout; change; _ } -> Lwt.map (Result.map_error (fun (`Tools _) -> `Moved)) (Tools.commit (Tools.at checkout) [ change ])
end
