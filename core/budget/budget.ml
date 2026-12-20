type call = Search of string | Reads of string | Changes
type 'answer earlier = Running | Answered of 'answer
type 'answer verdict = Run | Repeated of 'answer earlier | Searches_spent | Spent
type standing = Going | Ended

type 'answer t =
  | Going_on of { made : int; searched : int; refused : int; calls : (call * 'answer earlier) list }
  | Over

let cap = 100
let searches = 3
let start = Going_on { made = 0; searched = 0; refused = 0; calls = [] }

let asked t call =
  match t with
  | Over -> (Over, Spent)
  | Going_on budget when budget.made >= cap -> (Over, Spent)
  | Going_on budget -> (
      let made = budget.made + 1 in
      let refusing verdict = match budget.refused with 0 -> (Going_on { budget with made; refused = 1 }, verdict) | _ -> (Over, Spent) in
      match (call, List.assoc_opt call budget.calls) with
      | Changes, _ -> (Going_on { budget with made; calls = [] }, Run)
      | (Search _ | Reads _), Some earlier -> refusing (Repeated earlier)
      | Search _, None when budget.searched >= searches -> refusing Searches_spent
      | Search _, None -> (Going_on { budget with made; searched = budget.searched + 1; calls = (call, Running) :: budget.calls }, Run)
      | Reads _, None -> (Going_on { budget with made; calls = (call, Running) :: budget.calls }, Run))

let answered t call answer =
  match t with
  | Over -> Over
  | Going_on budget ->
      Going_on
        {
          budget with
          calls = List.map (fun (made, earlier) -> match made = call with true -> (made, Answered answer) | false -> (made, earlier)) budget.calls;
        }

let standing = function Over -> Ended | Going_on _ -> Going
