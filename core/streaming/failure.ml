open Jsonkit.Primitives

type runtime = Claude_code | Codex

module Reset = struct
  (** The half of the day a clock time is in, as people write it. *)
  type half = Am [@rename "AM"] | Pm [@rename "PM"] [@@deriving enumerate, to_string]

  type t = { day : string option; hour : int; minute : int; half : half }

  let of_claude_code words =
    let zoneless = Option.fold ~none:words ~some:(fun at -> String.sub words 0 at) (String.index_opt words '(') in
    let clock text =
      let lowered = String.lowercase_ascii text in
      Option.bind
        (List.find_opt (fun half -> String.ends_with ~suffix:(String.lowercase_ascii (string_of_half half)) lowered) all_of_half)
        (fun half ->
          let digits = String.sub lowered 0 (String.length lowered - String.length (string_of_half half)) in
          let hour, minute =
            match String.split_on_char ':' digits with
            | [ hour ] -> (int_of_string_opt hour, Some 0)
            | [ hour; minute ] when String.length minute = 2 -> (int_of_string_opt hour, int_of_string_opt minute)
            | _ -> (None, None)
          in
          Option.bind hour (fun hour ->
              Option.bind minute (fun minute ->
                  match hour >= 1 && hour <= 12 && minute >= 0 && minute <= 59 with true -> Some (hour, minute, half) | false -> None)))
    in
    match List.rev (List.filter (fun word -> String.length word > 0) (String.split_on_char ' ' (String.trim zoneless))) with
    | [] -> None
    | last :: before ->
        let day = String.trim (String.concat " " (List.rev before)) in
        let day = match String.ends_with ~suffix:"," day with true -> String.sub day 0 (String.length day - 1) | false -> day in
        Option.map
          (fun (hour, minute, half) -> { day = (match day with "" -> None | day -> Some day); hour; minute; half })
          (clock last)

  let said { day; hour; minute; half } =
    let time = match minute with 0 -> Printf.sprintf "%d %s" hour (string_of_half half) | minute -> Printf.sprintf "%d:%02d %s" hour minute (string_of_half half) in
    Option.fold ~none:time ~some:(fun day -> day ^ ", " ^ time) day
end

type t = Usage_limit of { runtime : runtime; resets : Reset.t option } | Signed_out of runtime | Outdated of { runtime : runtime; version : string; needed : string } | Overloaded | Unknown of string option

(** An error of the API as Claude Code prints it after its status. *)
type refusal = { message : string } [@@deriving of_json]

type refused = { error : refusal } [@@deriving of_json]

let of_claude_code words =
  let at index needle = index + String.length needle <= String.length words && String.sub words index (String.length needle) = needle in
  let found needle = Seq.exists (fun index -> at index needle) (Seq.init (String.length words) Fun.id) in
  let clauses =
    let rec cut from index pieces =
      match (index >= String.length words, List.find_opt (at index) [ "\u{00B7}"; "\u{2219}" ]) with
      | true, _ -> List.rev (String.sub words from (index - from) :: pieces)
      | false, Some mark -> cut (index + String.length mark) (index + String.length mark) (String.sub words from (index - from) :: pieces)
      | false, None -> cut from (index + 1) pieces
    in
    List.map String.trim (cut 0 0 [])
  in
  let resets =
    let marker = "resets " in
    List.find_map
      (fun clause -> match String.starts_with ~prefix:marker clause with true -> Some (String.sub clause (String.length marker) (String.length clause - String.length marker)) | false -> None)
      clauses
  in
  let outdated =
    let version = Re.(group (seq [ rep1 digit; rep1 (seq [ char '.'; rep1 digit ]) ])) in
    Option.map
      (fun groups -> Outdated { runtime = Claude_code; version = Re.Group.get groups 1; needed = Re.Group.get groups 2 })
      (Re.exec_opt (Re.compile Re.(seq [ str "Claude Code "; version; non_greedy (rep notnl); str "version "; version; str " or newer" ])) words)
  in
  let plain =
    Option.fold ~none:words
      ~some:(fun at ->
        Result.fold ~error:(fun _ -> words) ~ok:(fun { error = { message } } -> message) (Derived.parsed refused_of_json (String.sub words at (String.length words - at))))
      (String.index_opt words '{')
  in
  match clauses with
  | lead :: _ when Option.is_some resets || String.starts_with ~prefix:"You've hit your" lead || String.ends_with ~suffix:"limit reached" lead ->
      Usage_limit { runtime = Claude_code; resets = Option.bind resets Reset.of_claude_code }
  | _ when found "/login" -> Signed_out Claude_code
  | _ when found "Overloaded" -> Overloaded
  | _ -> Option.value ~default:(Unknown (Derived.Words.spoken (Some plain))) outdated
