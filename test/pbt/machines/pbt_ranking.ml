open QCheck2

let source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all

let harness =
  String.concat "\n"
    [
      "module Harness exposing (ranked)";
      "";
      "import Ranking";
      "";
      "";
      "ranked : String -> String";
      "ranked asked =";
      "    let";
      "        query =";
      "            Maybe.withDefault \"\" (List.head (String.lines asked))";
      "    in";
      "    List.drop 1 (String.lines asked)";
      "        |> List.filterMap (\\name -> Maybe.map (\\( tier, points ) -> ( Ranking.order tier, negate points, name )) (Ranking.matched query name))";
      "        |> List.sortBy (\\( tier, points, _ ) -> ( tier, points ))";
      "        |> List.map (\\( _, _, name ) -> name)";
      "        |> String.join \"\\n\"";
    ]

let ranked =
  let entry = { Value.module_name = "Harness"; name = "ranked" } in
  match Lang.compile_modules Lang.Calls.pure [ ("Ranking", source); ("Harness", harness) ] ~entries:[ entry ] with
  | Error report -> failwith report
  | Ok modules -> (
      let program = Interp.load ~budget:(Each 10_000_000) modules in
      match Interp.lookup program entry with
      | Ok (V_closure ranked) ->
          fun query names ->
            Result.map
              (fun value -> match Wire.json value with `String text -> List.filter (fun name -> name <> "") (String.split_on_char '\n' text) | _ -> [])
              (Interp.apply program ranked (V_string (String.concat "\n" (query :: names))))
      | _ -> failwith "Harness.ranked is not a function")

(** How a generated name holds the query. *)
type held = Whole | Start | Inside | Spread


let () =
  let query = Gen.string_size ~gen:(Gen.char_range 'a' 'm') (Gen.int_range 2 5) in
  let filler = Gen.string_size ~gen:(Gen.char_range 'n' 'z') (Gen.int_range 1 6) in
  let named query =
    Gen.oneof
      [
        Gen.map2 (fun before after -> (Whole, before ^ " " ^ String.uppercase_ascii query ^ " " ^ after)) filler filler;
        Gen.map (fun before -> (Whole, before ^ "_" ^ query)) filler;
        Gen.map2 (fun before after -> (Start, before ^ ": " ^ query ^ after)) filler filler;
        Gen.map (fun before -> (Start, before ^ String.capitalize_ascii query ^ "tail")) filler;
        Gen.map2 (fun before after -> (Inside, before ^ query ^ after)) filler filler;
        Gen.map (fun gap -> (Spread, String.concat gap (List.map (String.make 1) (List.of_seq (String.to_seq query))))) filler;
      ]
  in
  Pbt.run
    [
      Test.make ~name:"the palette puts whole words, then word starts, then substrings before letters scattered through a name"
        ~count:(Pbt.count 300)
        (Gen.bind query (fun query -> Gen.pair (Gen.return query) (Gen.list_size (Gen.int_range 1 12) (named query))))
        (fun (query, names) ->
          let names = List.sort_uniq compare names in
          match ranked query (List.map snd names) with
          | Error _ -> Test.fail_report "Ranking.matched failed to run"
          | Ok order ->
              let ranks = List.filter_map (fun name -> Option.map (function Whole -> 0 | Start -> 1 | Inside -> 2 | Spread -> 3) (List.assoc_opt name (List.map (fun (held, name) -> (name, held)) names))) order in
              (List.length order = List.length (List.sort_uniq compare (List.map snd names)) && ranks = List.sort compare ranks)
              || Test.fail_reportf "%S ranked %s" query (String.concat " | " order));
      Test.make ~name:"\">ssh\" puts the command that says SSH before tools whose letters only scatter it" ~count:1 Gen.unit (fun () ->
          match ranked "ssh" [ "slack: slack_search_messages"; "linear: search_issues"; "Connect to a machine over SSH"; "Show Projects" ] with
          | Ok ("Connect to a machine over SSH" :: _) -> true
          | Ok order -> Test.fail_reportf "ranked %s" (String.concat " | " order)
          | Error _ -> Test.fail_report "Ranking.matched failed to run");
    ]
