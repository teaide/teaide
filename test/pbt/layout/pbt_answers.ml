(* The answers a chat has sent and waits to see settled (shell/src/Answers.elm), interpreted by teagent: an answer the
   core refused is a card again, and the others still wait. *)
open QCheck2

let source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all

let harness =
  {elm|module Harness exposing (waiting)

import Answers exposing (Answers)


waiting : List ( String, String ) -> List String
waiting steps =
    let
        taken ( kind, id ) answers =
            case kind of
                "permit" ->
                    Answers.sent id Nothing answers

                "answer" ->
                    Answers.sent id (Just ("chose " ++ id)) answers

                "refused" ->
                    Answers.refused (Answers.One id) answers

                "not allowed" ->
                    Answers.refused Answers.Whichever answers

                _ ->
                    Answers.none

        seen =
            List.foldl taken Answers.none steps

        ids =
            [ "a", "b", "c" ]
    in
    List.filterMap (\id -> Answers.wait id seen) ids ++ List.filterMap (\id -> Answers.chose id seen) ids
|elm}

let waiting =
  let entry = { Value.module_name = "Harness"; name = "waiting" } in
  match Lang.compile_modules Lang.Calls.pure [ ("Answers", source); ("Harness", harness) ] ~entries:[ entry ] with
  | Error report -> failwith report
  | Ok compiled -> (
      let program = Interp.load ~budget:(Each 2_000_000) compiled in
      match Interp.lookup program entry with
      | Ok (V_closure closure) -> (
          fun steps ->
            match Result.map Wire.json (Interp.apply program closure (Value.V_list (List.map (fun (kind, id) -> Value.V_tuple [ Value.V_string kind; Value.V_string id ]) steps))) with
            | Ok (`List numbers) -> List.map Yojson.Safe.Util.to_string numbers
            | Ok other -> failwith ("Harness answered " ^ Yojson.Safe.to_string other)
            | Error _ -> failwith "Harness stopped")
      | _ -> failwith "Harness is not a function")

let () =
  Pbt.run
    [
      Test.make ~name:"an answer waits until the core refuses it or the line comes back, and a refusal of one leaves the others waiting" ~count:(Pbt.count 300)
        ~print:Print.(list (pair string string))
        Gen.(
          list_size (int_range 0 14)
            (pair (oneof_weighted [ (4, pure "permit"); (4, pure "answer"); (4, pure "refused"); (1, pure "not allowed"); (1, pure "back") ]) (oneof_list [ "a"; "b"; "c" ])))
        (fun steps ->
          let model =
            List.fold_left
              (fun waiting (kind, id) ->
                match kind with
                | "permit" | "answer" -> (kind, id) :: waiting
                | "refused" -> List.filter (fun (_, sent) -> sent <> id) waiting
                | _ -> [])
              [] steps
          in
          let ids = [ "a"; "b"; "c" ] in
          waiting steps
          = List.filter (fun id -> List.exists (fun (_, sent) -> sent = id) model) ids
            @ List.filter_map (fun id -> if List.mem ("answer", id) model then Some ("chose " ^ id) else None) ids);
    ]
