(* The shell's own rules module (shell/src/Rules.elm), interpreted by teagent: rules fire on edges, never on levels
   (docs/os.md §2.3). Through any sequence of what the compositor sees, the desktop drawn again (the same layout seen
   again) runs nothing, a Started rule runs once, and an Entered rule runs once each time the person enters its
   layout. *)
open QCheck2

let source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all

let harness =
  String.concat "\n"
    [
      "module Harness exposing (run)";
      "";
      "import Rules exposing (Trigger(..))";
      "";
      "";
      "run : List ( String, Int ) -> List String -> List Int";
      "run rules seen =";
      "    let";
      "        triggered =";
      "            List.map (\\( on, id ) -> ( if on == \"\" then Started else Entered on, id )) rules";
      "    in";
      "    Tuple.second";
      "        (List.foldl";
      "            (\\layout ( before, ran ) ->";
      "                let";
      "                    ( after, runs ) =";
      "                        Rules.fired layout triggered before";
      "                in";
      "                ( after, ran ++ runs )";
      "            )";
      "            ( Rules.unseen, [] )";
      "            seen";
      "        )";
      "";
    ]

let run =
  let entry = { Value.module_name = "Harness"; name = "run" } in
  match Lang.compile_modules Lang.Calls.pure [ ("Rules", source); ("Harness", harness) ] ~entries:[ entry ] with
  | Error report -> failwith report
  | Ok modules -> (
      let program = Interp.load ~budget:(Each 10_000_000) modules in
      match Interp.lookup program entry with Ok (V_closure closure) -> (program, closure) | _ -> failwith "Harness.run is not a function")

let fired (rules, seen) =
  let program, closure = run in
  let strings items = Value.V_list (List.map (fun item -> Value.V_string item) items) in
  let rules_value = Value.V_list (List.map (fun (on, id) -> Value.V_tuple [ V_string on; V_number (float_of_int id) ]) rules) in
  match Result.bind (Interp.apply program closure rules_value) (function V_closure next -> Interp.apply program next (strings seen) | _ -> Error (`Interp (Interp.Stuck "not a function"))) with
  | Ok value -> (match Wire.json value with `List ids -> List.map (function `Int id -> id | _ -> -1) ids | _ -> [ -1 ])
  | Error _ -> [ -1 ]

let layouts = [ "Code"; "Review"; "Screens" ]

(** A run: the rules (a trigger, "" for Started, and the rule's number), and the layouts the compositor sees in turn, each
    seen once or several times over as the desktop is drawn again. *)
let case =
  Gen.(
    pair
      (map (List.mapi (fun index on -> (on, index))) (list_size (int_range 0 5) (oneof_list ("" :: layouts))))
      (map List.concat (list_size (int_range 0 8) (map2 (fun layout times -> List.init times (fun _ -> layout)) (oneof_list layouts) (int_range 1 3)))))

let print (rules, seen) =
  Printf.sprintf "rules [%s] seen [%s]" (String.concat "; " (List.map (fun (on, id) -> Printf.sprintf "%d on %s" id (if on = "" then "start" else on)) rules)) (String.concat ", " seen)

let entries seen = List.filteri (fun index layout -> index = 0 || List.nth seen (index - 1) <> layout) seen
let count id ran = List.length (List.filter (fun found -> found = id) ran)

let () =
  Pbt.run
    [
      Test.make ~name:"a Started rule runs exactly once, when the desktop first comes up" ~count:(Pbt.count 300) ~print case (fun ((rules, seen) as case) ->
          let ran = fired case in
          List.for_all (fun (on, id) -> on <> "" || count id ran = if seen = [] then 0 else 1) rules);
      Test.make ~name:"an Entered rule runs once each time the person enters its layout, never while they stay" ~count:(Pbt.count 300) ~print case
        (fun ((rules, seen) as case) ->
          let ran = fired case in
          List.for_all (fun (on, id) -> on = "" || count id ran = List.length (List.filter (fun layout -> layout = on) (entries seen))) rules);
      Test.make ~name:"seeing the same layout again runs nothing" ~count:(Pbt.count 300) ~print case (fun ((rules, seen) as case) ->
          match List.rev seen with last :: _ -> fired (rules, seen @ [ last; last ]) = fired case | [] -> true);
    ]
