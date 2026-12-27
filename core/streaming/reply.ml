type ending = Coming | Answered | Refused of string | Failed of Failure.t

(** What the provider reported of the tokens: nothing yet, the stream's running counts, or [claude -p]'s total. *)
type tally = Unreported | Running of Llm.usage | Total of Llm.usage

type t = { thinking : string list; text : string list; result : string option; tally : tally; ending : ending }

let empty = { thinking = []; text = []; result = None; tally = Unreported; ending = Coming }

let heard reply (event : Event.t) =
  match event with
  | Thinking piece -> { reply with thinking = piece :: reply.thinking }
  | Text piece -> { reply with text = piece :: reply.text }
  | Message { text; _ } -> { reply with text = [ text ] }
  | Usage usage -> (
      match reply.tally with
      | Total _ -> reply
      | Unreported -> { reply with tally = Running usage }
      | Running before ->
          {
            reply with
            tally =
              Running
                {
                  input = max before.input usage.input;
                  output = max before.output usage.output;
                  cached = max before.cached usage.cached;
                  written = max before.written usage.written;
                };
          })
  | Stopped _ -> { reply with ending = Answered }
  | Refused category -> { reply with ending = Refused category }
  | Result { text; usage } -> { reply with result = Some text; tally = Total usage; ending = Answered }
  | Failed failure -> { reply with ending = Failed failure }
  | Composing _ | Tool _ | Own_server _ | Own_tool _ | Files_touched | Native_activity _ | Command_said _ | Other _ | Unreadable _ -> reply

let thinking reply = String.concat "" (List.rev reply.thinking)
let text reply = Option.value ~default:(String.concat "" (List.rev reply.text)) reply.result
let usage reply = match reply.tally with Unreported -> Llm.unused | Running usage | Total usage -> usage
let counted reply = match reply.tally with Unreported -> `Unreported | Running _ | Total _ -> `Reported
let ending reply = reply.ending
