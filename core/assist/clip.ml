let cut ~room text =
  let total = String.length text in
  match (total, room) with
  | 0, _ -> ("", Protocol.Whole)
  | _, room when room >= total -> (text, Protocol.Whole)
  | _, room when room <= 0 -> ("", Protocol.Left_out)
  | _, room ->
      let rec boundary at = match Char.code text.[at] land 0xC0 with 0x80 when at > 0 -> boundary (at - 1) | _ -> at in
      match boundary room with 0 -> ("", Protocol.Left_out) | kept -> (String.sub text 0 kept, Protocol.Clipped { kept; total })
