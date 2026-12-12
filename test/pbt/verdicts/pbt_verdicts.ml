(* A staged diff ruled file by file (core/staging, Verdicts): it settles only once every shown file is ruled, accepted
   when any file is with exactly the discarded ones left out, rejected when every one is discarded; a file is ruled
   once, and the log replays the same rulings to the same standing. *)
open QCheck2

let files =
  Gen.(map (List.sort_uniq String.compare) (list_size (int_range 1 6) (oneof_list [ "a.ml"; "lib/b.ml"; "c.sql"; "README.md"; "é/d.txt"; "e" ])))

let ruling = Gen.oneof_list [ Protocol.File_accept; File_discard ]
let diff = Protocol.Diff_id "d1"
let hunks = List.map (fun file : Protocol.hunk -> { file; before = "old\n"; after = "new\n" })

let ruled =
  Gen.(
    files >>= fun files ->
    map2 (fun order rulings -> (files, List.combine order rulings)) (shuffle_list files) (list_size (return (List.length files)) ruling))

let applied files rulings =
  List.fold_left (fun t (file, verdict) -> Result.bind t (Staging.Verdicts.rule ~file verdict)) (Ok (Staging.Verdicts.staged (hunks files))) rulings

let () =
  Pbt.run
    [
      Test.make ~name:"verdicts: pending until the last file is ruled, then settled by what was ruled" ~count:(Pbt.count 500) ruled
        (fun (files, rulings) ->
          List.for_all
            (fun prefix -> match Result.map Staging.Verdicts.outcome (applied files prefix) with Ok Pending -> true | _ -> false)
            (List.init (List.length rulings) (fun n -> List.filteri (fun at _ -> at < n) rulings))
          &&
          match (Result.map Staging.Verdicts.outcome (applied files rulings), List.exists (fun (_, verdict) -> verdict = Protocol.File_accept) rulings) with
          | Ok (Accepted { discarded }), true ->
              List.sort String.compare discarded
              = List.sort String.compare (List.filter_map (fun (file, verdict) -> match verdict with Protocol.File_discard -> Some file | File_accept -> None) rulings)
          | Ok Rejected, false -> true
          | _ -> false);
      Test.make ~name:"verdicts: a file is ruled once, and an unknown one never" ~count:(Pbt.count 300) Gen.(pair ruled ruling)
        (fun ((files, rulings), again) ->
          let file = fst (List.hd rulings) in
          match (applied files rulings, applied files [ List.hd rulings ]) with
          | Ok all, Ok first ->
              Staging.Verdicts.rule ~file again all = Error `Decided
              && Staging.Verdicts.rule ~file again first = Error `Decided
              && Staging.Verdicts.rule ~file:"not/staged" again first = Error `Unknown
          | _ -> false);
      Test.make ~name:"verdicts: the log replays rulings to the same standing, and a whole ruling settles the open files" ~count:(Pbt.count 300)
        Gen.(triple ruled (int_range 0 6) (oneof_list [ `Accept; `Reject; `Return ]))
        (fun ((files, rulings), cut, whole) ->
          let some = List.filteri (fun at _ -> at < cut) rulings in
          let event body : Protocol.event = { seq = 0; ts = 0.; session = Protocol.Session_id "s"; body } in
          let logged =
            event (Protocol.Diff_staged { diff; author = By_person; claim = ""; hunks = hunks files; unshown = None })
            :: List.map (fun (file, ruling) -> event (Protocol.Diff_file_ruled { diff; file; ruling })) some
            @ [ event (match whole with `Accept -> Protocol.Diff_accepted { diff } | `Reject -> Diff_rejected { diff } | `Return -> Diff_returned { diff; note = "" }) ]
          in
          let standing t = List.map (fun (change : Protocol.chat_change) -> (change.file, change.standing)) (Staging.Verdicts.changes diff t) in
          match (Staging.Verdicts.of_events diff logged, applied files some) with
          | Some replayed, Ok direct ->
              List.for_all2
                (fun (file, now) (same, before) ->
                  file = same
                  &&
                  match (before, now, whole) with
                  | Protocol.Change_undecided, Protocol.Change_accepted, `Accept -> true
                  | Change_undecided, Change_discarded, (`Reject | `Return) -> true
                  | Change_undecided, _, _ -> false
                  | ruled, now, _ -> ruled = now)
                (standing replayed) (standing direct)
          | _ -> false);
    ]
