type sight = This_chat | Every_chat_you_see
type requests = Ask_me | Requests_allowed | Not_taken
type skills = Used_not_shown | Shared_in_room | Skills_off
type joining = Summary | Whole_chat | From_now
type t = { sight : sight; requests : requests; skills : skills; spend : Tokens.t; joining : joining }

let of_protocol (terms : Protocol.brought_terms) =
  Option.map
    (fun spend ->
      {
        sight = (match terms.sight with Sight_this_chat -> This_chat | Sight_every_chat -> Every_chat_you_see);
        requests = (match terms.requests with Requests_ask_me -> Ask_me | Requests_allowed -> Requests_allowed | Requests_not_taken -> Not_taken);
        skills = (match terms.skills with Skills_used_not_shown -> Used_not_shown | Skills_shared -> Shared_in_room | Skills_off -> Skills_off);
        spend;
        joining =
          Option.fold ~none:Summary
            ~some:(function Protocol.Joining_summary -> Summary | Joining_whole_chat -> Whole_chat | Joining_from_now -> From_now)
            terms.joining;
      })
    (Tokens.of_int terms.spend)

let to_protocol t : Protocol.brought_terms =
  {
    sight = (match t.sight with This_chat -> Sight_this_chat | Every_chat_you_see -> Sight_every_chat);
    requests = (match t.requests with Ask_me -> Requests_ask_me | Requests_allowed -> Requests_allowed | Not_taken -> Requests_not_taken);
    skills = (match t.skills with Used_not_shown -> Skills_used_not_shown | Shared_in_room -> Skills_shared | Skills_off -> Skills_off);
    spend = (t.spend :> int);
    joining = Some (match t.joining with Summary -> Joining_summary | Whole_chat -> Joining_whole_chat | From_now -> Joining_from_now);
  }
