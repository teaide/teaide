type rule = Approvals of int | Owned of { owner : string; approvals : int } | Independent
type t = rule list
type error = Unreadable of string

let default = [ Approvals 1 ]
let make rules = rules

let of_json json =
  let rule = function
    | `Assoc fields -> (
        let count = match List.assoc_opt "approvals" fields with Some (`Int n) when n >= 0 && n <= 20 -> Some n | _ -> None in
        match (List.assoc_opt "owned_by" fields, List.assoc_opt "independent" fields, count) with
        | Some (`String owner), None, Some approvals when String.trim owner <> "" -> Ok (Owned { owner = String.trim owner; approvals })
        | None, Some (`Bool true), None -> Ok Independent
        | None, None, Some approvals -> Ok (Approvals approvals)
        | _ -> Error (`Policy (Unreadable (Yojson.Safe.to_string (`Assoc fields)))))
    | other -> Error (`Policy (Unreadable (Yojson.Safe.to_string other)))
  in
  match json with
  | `List rules -> List.fold_left (fun found json -> Result.bind found (fun found -> Result.map (fun rule -> found @ [ rule ]) (rule json))) (Ok []) rules
  | other -> Error (`Policy (Unreadable (Yojson.Safe.to_string other)))

let read ~folder =
  match Yojson.Safe.from_file (Filename.concat folder "policy.json") with
  | `Assoc fields -> Option.fold ~none:(Ok default) ~some:of_json (List.assoc_opt "review" fields)
  | _ -> Ok default
  | exception Sys_error _ -> Ok default
  | exception Yojson.Json_error report -> Error (`Policy (Unreadable report))

type facts = { paths : string list; asker : Handle.t option }
type need = { approvals : int; owners : string list; excluded : Handle.t option }

let need t ~owners_of facts =
  let owned owner = List.exists (fun path -> List.exists (fun found -> String.lowercase_ascii found = String.lowercase_ascii owner) (owners_of path)) facts.paths in
  List.fold_left
    (fun need -> function
      | Approvals approvals -> { need with approvals = max need.approvals approvals }
      | Owned { owner; approvals } when owned owner ->
          { need with approvals = max need.approvals approvals; owners = List.sort_uniq String.compare (String.lowercase_ascii owner :: need.owners) }
      | Owned _ -> need
      | Independent -> { need with excluded = facts.asker })
    { approvals = 0; owners = []; excluded = None }
    t

type standing = Approved of Handle.t list | Changes_asked of Handle.t list | Waiting of { have : Handle.t list; need : int; owners : string list }

let stand need ~owns rulings =
  let counted =
    List.sort_uniq (fun (a : Review.ruling) b -> Handle.compare a.by b.by)
      (List.filter (fun (ruling : Review.ruling) -> Option.fold ~none:true ~some:(fun excluded -> Handle.compare excluded ruling.by <> 0) need.excluded) rulings)
  in
  let by verdict = List.filter_map (fun (ruling : Review.ruling) -> if verdict ruling.verdict then Some ruling.by else None) counted in
  match by (function Review.Ask_changes _ -> true | Approve -> false) with
  | _ :: _ as asked -> Changes_asked asked
  | [] -> (
      let approvers = by (function Review.Approve -> true | Ask_changes _ -> false) in
      match List.filter (fun owner -> not (List.exists (fun handle -> owns handle owner) approvers)) need.owners with
      | [] when List.length approvers >= need.approvals -> Approved approvers
      | owners -> Waiting { have = approvers; need = need.approvals; owners })

let to_protocol : standing -> Protocol.review_standing = function
  | Approved by -> Standing_approved { by = List.map Handle.to_string by }
  | Changes_asked by -> Standing_changes { by = List.map Handle.to_string by }
  | Waiting { have; need; owners } -> Standing_waiting { have = List.map Handle.to_string have; need; owners }
