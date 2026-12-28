type 'pick candidate = { code : string; name : string; pick : 'pick }
type 'pick meant = One of 'pick candidate | Several of 'pick candidate list | Nobody

let distinct candidates =
  List.rev (List.fold_left (fun kept one -> if List.exists (fun other -> String.equal other.code one.code) kept then kept else one :: kept) [] candidates)

let meant words candidates =
  let parts =
    let part = Re.compile (Re.alt [ Re.rep1 Re.digit; Re.rep1 Re.alpha ]) in
    fun text -> Re.matches part (String.lowercase_ascii text)
  in
  let rec starts said within =
    match (said, within) with
    | [], _ -> true
    | _ :: _, [] -> false
    | one :: said, other :: within -> String.equal one other && starts said within
  in
  let rec holds said within = starts said within || match within with [] -> false | _ :: rest -> holds said rest in
  match parts words with
  | [] -> Nobody
  | said -> (
      let fitting fits = distinct (List.filter (fun one -> fits (parts one.code) || fits (parts one.name)) candidates) in
      let very = distinct (List.filter (fun one -> String.equal (String.lowercase_ascii one.code) (String.lowercase_ascii (String.trim words))) candidates) in
      match (very, fitting (List.equal String.equal said), fitting (holds said)) with
      | [ one ], _, _ | [], [ one ], _ | [], [], [ one ] -> One one
      | [], [], [] -> Nobody
      | (_ :: _ as several), _, _ | [], (_ :: _ as several), _ | [], [], several -> Several several)
