let events ~(identity : Home.identity) ~asker log =
  let millis (event : Protocol.event) = Duration.to_ms (Duration.of_seconds event.ts) in
  let derived (event : Protocol.event) seed =
    Ulid.make ~time:(millis event)
      ~entropy:(Digestif.SHA256.to_raw_string (Digestif.SHA256.digest_string (String.concat "/" [ Ulid.to_string identity.checkout; seed ])))
  in
  let stamped (event : Protocol.event) = Option.value ~default:Stamp.zero (Stamp.make ~time:(millis event) ~count:0) in
  List.concat_map
    (fun (asked : Protocol.event) ->
      match asked.body with
      | Question_asked { question = Question_id key as question; text; items; conversation = None; _ } ->
          let conversation = derived asked ("conversation/" ^ key) and said = derived asked ("said/" ^ key) in
          let settled =
            List.find_map
              (fun (later : Protocol.event) ->
                let answered turn = Some ({ Event.id = derived later ("answer/" ^ key); conversation; stamp = stamped later; author = Author.assistant ~model:"Ask"; change = Turn { turn; quoted = None } } : Event.t) in
                match later.body with
                | Question_answered { question = settled; answer; sources; tokens; _ } when settled = question ->
                    answered (Answered { reply_to = said; text = answer; sources; tokens })
                | Question_failed { question = settled; fault } when settled = question -> answered (Unanswered { reply_to = said; fault })
                | _ -> None)
              log
          in
          ({ Event.id = said; conversation; stamp = stamped asked; author = asker; change = Turn { turn = Said { text; context = items }; quoted = None } }
            : Event.t)
          :: Option.to_list settled
          @ List.map
              (fun place ->
                ({ Event.id = derived asked ("placed/" ^ key); conversation; stamp = stamped asked; author = asker; change = Placed { project = identity.project; place } }
                  : Event.t))
              (Result.to_list (Event.place ~worktree:"." ~branch:None))
      | _ -> [])
    log
