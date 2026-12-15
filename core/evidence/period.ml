open Jsonkit.Primitives

type t = { from : Day.t; until : Day.t }

type error = Unordered of { from : Day.t; until : Day.t }

let make ~from ~until =
  match Day.days ~from until >= 0 with true -> Ok { from; until } | false -> Error (`Period (Unordered { from; until }))

let month ~year ~month =
  Option.bind (Day.make ~year ~month ~day:1) (fun from ->
      let next = if month = 12 then Day.make ~year:(year + 1) ~month:1 ~day:1 else Day.make ~year ~month:(month + 1) ~day:1 in
      Option.map (fun next -> { from; until = Day.add next (-1) }) next)

let within ~now shift =
  let today = Day.view (Day.of_time now) in
  let index = (today.year * 12) + (today.month - 1) + shift in
  Option.get (month ~year:(index / 12) ~month:((index mod 12) + 1))

let this_month ~now = within ~now 0
let last_month ~now = within ~now (-1)

let latest ~now number =
  let today = Day.view (Day.of_time now) in
  match number >= 1 && number <= 12 with
  | false -> None
  | true -> month ~year:(if number <= today.month then today.year else today.year - 1) ~month:number

let select t time things =
  let first = Day.start t.from and after = Day.start (Day.add t.until 1) in
  List.filter (fun thing -> time thing >= first && time thing < after) things

type wire = { from : string; until : string } [@@deriving json]

let to_json (t : t) = (wire_to_json { from = Day.to_string t.from; until = Day.to_string t.until } :> Yojson.Safe.t)

let of_json json =
  Option.bind (Result.to_option (Derived.read wire_of_json json)) (fun { from; until } ->
      Option.bind (Day.of_string from) (fun from -> Option.bind (Day.of_string until) (fun until -> Result.to_option (make ~from ~until))))

let explained (Unordered { from; until }) = Printf.sprintf "the period starts on %s, after its last day %s" (Day.to_string from) (Day.to_string until)
