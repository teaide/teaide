type pending = { proposal : Protocol.proposal_id; path : string; source : string }
type error = Unknown of Protocol.proposal_id | Settled of Protocol.proposal_id | Unwritten of { path : string; report : string }

type standing = Open of pending | Done

let folded log =
  List.fold_left
    (fun known (event : Protocol.event) ->
      match event.body with
      | Layer_proposed { proposal; path; source; _ } -> (proposal, Open { proposal; path; source }) :: known
      | Layer_accepted { proposal; _ } | Layer_declined { proposal } -> (proposal, Done) :: List.remove_assoc proposal known
      | _ -> known)
    [] (Log.since log 0)

let next log =
  Protocol.Proposal_id ("p" ^ string_of_int (1 + List.length (List.filter_map (fun (event : Protocol.event) -> match event.body with Layer_proposed { proposal; _ } -> Some proposal | _ -> None) (Log.since log 0))))

let waiting log ~path ~source =
  List.find_map
    (function _, Open (pending : pending) when pending.path = path && pending.source = source -> Some pending.proposal | _ -> None)
    (folded log)

let settled log ~session proposal settle =
  match List.assoc_opt proposal (folded log) with
  | None -> Error (`Proposal (Unknown proposal))
  | Some Done -> Error (`Proposal (Settled proposal))
  | Some (Open pending) -> Result.map (fun body -> ignore (Log.append log ~session body); pending) (settle pending)

let accept log ~session ~within proposal =
  settled log ~session proposal (fun pending ->
      let placed =
        Filename.extension pending.path = ".elm"
        && (not (List.mem ".." (String.split_on_char '/' pending.path)))
        && List.exists (fun folder -> String.starts_with ~prefix:(folder ^ "/") pending.path) within
      in
      if not placed then Error (`Proposal (Unwritten { path = pending.path; report = "not a program in a layer folder" }))
      else
      let rec made dir =
        if not (Sys.file_exists dir) then (
          made (Filename.dirname dir);
          Sys.mkdir dir 0o755)
      in
      match
        made (Filename.dirname pending.path);
        let temporary = pending.path ^ ".tmp" in
        Out_channel.with_open_bin temporary (fun channel -> Out_channel.output_string channel pending.source);
        Sys.rename temporary pending.path
      with
      | () -> Ok (Protocol.Layer_accepted { proposal; path = pending.path })
      | exception Sys_error report -> Error (`Proposal (Unwritten { path = pending.path; report })))

let decline log ~session proposal = settled log ~session proposal (fun _ -> Ok (Protocol.Layer_declined { proposal }))
