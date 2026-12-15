type rule = Approvals of int | Owned of { owner : string; approvals : int } | Independent
type t = rule list
type error = Unreadable of string

let default = [ Approvals 1 ]
let make rules = rules

module Field = struct
  type t = Missing | Given of Yojson.Basic.t
  let of_json json = Given json
end

type stored_rule = {
  approvals : Field.t; [@default Field.Missing]
  owned_by : Field.t; [@default Field.Missing]
  independent : Field.t; [@default Field.Missing]
}
[@@deriving of_json]

type stored = { review : Field.t [@default Field.Missing] } [@@deriving of_json]

let of_json json =
  let unreadable json = Error (`Policy (Unreadable (Yojson.Safe.to_string json))) in
  let rule json =
    match Derived.read stored_rule_of_json json with
    | Error _ -> unreadable json
    | Ok { approvals; owned_by; independent } ->
        let count = match approvals with Field.Given (`Int n) when n >= 0 && n <= 20 -> Some n | _ -> None in
        (match (owned_by, independent, count) with
        | Field.Given (`String owner), Missing, Some approvals when String.trim owner <> "" -> Ok (Owned { owner = String.trim owner; approvals })
        | Missing, Given (`Bool true), None -> Ok Independent
        | Missing, Missing, Some approvals -> Ok (Approvals approvals)
        | _ -> unreadable json)
  in
  match json with
  | `List rules ->
      List.fold_left (fun found json -> Result.bind found (fun found -> Result.map (fun rule -> rule :: found) (rule json))) (Ok []) rules |> Result.map List.rev
  | other -> unreadable other

let read ~folder =
  match Yojson.Safe.from_file (Filename.concat folder "policy.json") with
  | json -> (
      match Derived.read stored_of_json json with
      | Ok { review = Field.Given review } -> of_json (review :> Yojson.Safe.t)
      | Ok { review = Missing } | Error _ -> Ok default)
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

let stand need ~stands_for rulings =
  let counted =
    List.sort_uniq (fun (a : Review.ruling) b -> Handle.compare a.by b.by)
      (List.filter (fun (ruling : Review.ruling) -> Option.fold ~none:true ~some:(fun excluded -> Handle.compare excluded ruling.by <> 0) need.excluded) rulings)
  in
  let asked, approvers =
    List.partition_map (fun (ruling : Review.ruling) -> match ruling.verdict with Ask_changes _ -> Left ruling.by | Approve -> Right ruling.by) counted
  in
  match asked with
  | _ :: _ -> Changes_asked asked
  | [] -> (
      let covered = List.concat_map (fun handle -> stands_for handle need.owners) approvers in
      match List.filter (fun owner -> not (List.mem owner covered)) need.owners with
      | [] when List.length approvers >= need.approvals -> Approved approvers
      | owners -> Waiting { have = approvers; need = need.approvals; owners })

let to_protocol : standing -> Protocol.review_standing = function
  | Approved by -> Standing_approved { by = List.map Handle.to_string by }
  | Changes_asked by -> Standing_changes { by = List.map Handle.to_string by }
  | Waiting { have; need; owners } -> Standing_waiting { have = List.map Handle.to_string have; need; owners }
