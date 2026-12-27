type t = {
  pull : Protocol.pulled;
  remarks : Protocol.pull_remark list;
  answer : Protocol.review_answer;
  words : string;
  standing : Protocol.sending;
}

let of_events session events =
  let same (one : Protocol.pulled) (another : Protocol.pulled) = one.repository = another.repository && one.number = another.number in
  List.fold_left
    (fun review (event : Protocol.event) ->
      let grown said grow = match said = session with true -> Option.map grow review | false -> review in
      match event.body with
      | Pull_review_opened { session = said; pull } when said = session ->
          Some
            (match review with
            | Some known when same known.pull pull -> { known with pull; standing = (match String.equal known.pull.commit pull.commit with true -> known.standing | false -> Review_drafted) }
            | Some _ | None -> { pull; remarks = []; answer = Review_comment; words = ""; standing = Review_drafted })
      | Pull_review_remarked { session = said; remark = { remark; _ } as written } ->
          grown said (fun review ->
              match List.exists (fun (known : Protocol.pull_remark) -> known.remark = remark) review.remarks with
              | true -> { review with remarks = List.map (fun (known : Protocol.pull_remark) -> if known.remark = remark then written else known) review.remarks }
              | false -> { review with remarks = review.remarks @ [ written ]; standing = Review_drafted })
      | Pull_review_dropped { session = said; remark } ->
          grown said (fun review -> { review with remarks = List.filter (fun (known : Protocol.pull_remark) -> known.remark <> remark) review.remarks })
      | Pull_review_worded { session = said; answer; words } -> grown said (fun review -> { review with answer; words; standing = Review_drafted })
      | Pull_review_sent { session = said; answer; words = _; remarks; url } ->
          grown said (fun review ->
              {
                review with
                remarks = List.map (fun (known : Protocol.pull_remark) -> if List.mem known.remark remarks then { known with standing = Remark_sent } else known) review.remarks;
                standing = Review_sent { answer; url };
              })
      | _ -> review)
    None events

let unsent review = List.filter (fun (remark : Protocol.pull_remark) -> remark.standing = Remark_unsent) review.remarks

module Outgoing = struct
  type t = { pull : Protocol.pulled; answer : Protocol.review_answer; words : string; remarks : Protocol.pull_remark list }

  let of_review review ~answer ~words =
    let words = Derived.Words.spoken (Some words) and remarks = unsent review in
    match ((answer : Protocol.review_answer), words, remarks) with
    | Review_comment, None, [] | Review_changes, None, _ -> Error `Nothing_said
    | _, _, [] when (match review.standing with Review_sent sent -> sent.answer = answer | Review_drafted -> false) -> Error `Nothing_said
    | (Review_approve | Review_comment | Review_changes), _, _ -> Ok { pull = review.pull; answer; words = Option.value ~default:"" words; remarks }

  let pull t = t.pull
  let answer t = t.answer
  let words t = t.words
  let remarks t = t.remarks
end
