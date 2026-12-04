open QCheck2

let session = Protocol.Session_id "s"
let file dir = List.fold_left Filename.concat dir [ ".teaide"; "log"; "events.jsonl" ]

let content =
  let open Gen in
  oneof_weighted
    [
      (4, Pbt.utf8);
      (2, string_size ~gen:char (int_range 0 200));
      (1, map (fun size -> String.init size (fun at -> Char.chr ((at * 131) land 0xff))) (int_range 0 (Staging.side * 2)));
      (1, map (fun size -> String.make size 'x') (int_range (Staging.side - 10) (Staging.side + 10)));
    ]

let changes =
  let open Gen in
  list_size (int_range 0 12)
    (map3
       (fun at before after -> { Tools.path = Result.get_ok (Tools.Path.of_string (Printf.sprintf "src/f%d.ml" at)); before; after })
       (int_range 0 30) (option content) (option content))

let outputs = Gen.pair changes (Gen.list_size (Gen.int_range 0 4) (Gen.string_size ~gen:Gen.char (Gen.int_range 0 300)))

let print (changes, texts) =
  Printf.sprintf "%d changes (%s); texts %s"
    (List.length changes)
    (String.concat ", "
       (List.map
          (fun (change : Tools.change) ->
            let size = Option.fold ~none:"none" ~some:(fun text -> string_of_int (String.length text)) in
            Printf.sprintf "%s %s→%s" (change.path :> string) (size change.before) (size change.after))
          changes))
    (String.concat " | " (List.map String.escaped texts))

let lines dir = List.filter (fun line -> line <> "") (String.split_on_char '\n' (In_channel.with_open_bin (file dir) In_channel.input_all))

let () =
  Pbt.run
    [
      Test.make ~name:"a staged diff carries only readable text under the caps, and every other file as a typed note" ~count:(Pbt.count 200) ~print outputs
        (fun (changes, _) ->
          let staged = Staging.of_changes changes in
          let readable text = String.is_valid_utf_8 text && not (String.contains text '\000') && String.length text <= Staging.side in
          List.for_all (fun (hunk : Protocol.hunk) -> readable hunk.before && readable hunk.after) staged.hunks
          && List.fold_left (fun sum (hunk : Protocol.hunk) -> sum + String.length hunk.before + String.length hunk.after) 0 staged.hunks <= Staging.total
          && List.length staged.hunks + List.length staged.unshown = List.length changes
          || Test.fail_report "a hunk is binary, over a cap, or a file is lost");
      Test.make ~name:"no journal line is ever invalid UTF-8 or over the cap, for any agent output, and the journal reopens" ~count:(Pbt.count 60) ~print outputs
        (fun (changes, texts) ->
          let dir = Filename.temp_dir "teaide-pbt-journal" "" in
          let log = Result.get_ok (Log.open_ ~dir) in
          let agent = Protocol.Agent_id "a1" in
          let staged = Staging.of_changes changes in
          ignore
            (Log.append log ~session
               (Diff_staged { diff = Diff_id "d1"; author = By_agent agent; claim = "c"; hunks = staged.hunks; unshown = Some staged.unshown }));
          List.iter (fun text -> ignore (Log.append log ~session (Agent_finished { agent; summary = text }))) texts;
          ignore (Log.append log ~session (Agent_finished { agent; summary = String.make (Log.cap + 1) 'y' }));
          let written = lines dir in
          List.for_all (fun line -> String.is_valid_utf_8 line && String.length line <= Log.cap) written
          && (match Log.open_ ~dir with Ok reopened -> Log.since reopened 0 = Log.since log 0 | Error _ -> false)
          && (match List.rev (Log.since log 0) with { body = Log_set_aside { reason = Set_aside_too_large; _ }; _ } :: _ -> true | _ -> false)
          || Test.fail_report "a line is not UTF-8 or over the cap, the reopened log differs, or the giant event was not set aside");
      Test.make ~name:"a journal with corrupt lines still loads: each becomes a set-aside event at its seq, kept outside the journal"
        ~count:(Pbt.count 40)
        ~print:(fun lines -> String.concat "\n" (List.map (fun line -> String.escaped (String.sub line 0 (min 120 (String.length line)))) lines))
        Gen.(
          list_size (int_range 1 12)
            (oneof_weighted
               [
                 (4, pure `Good);
                 (2, map (fun text -> `Bad text) (string_size ~gen:char (int_range 1 80)));
                 (1, pure (`Bad "{\"seq\":\"x\"}"));
                 (1, map (fun size -> `Bad (String.make size '\xff')) (int_range 1 40));
               ])
          |> map (fun shapes ->
                 List.mapi
                   (fun at shape ->
                     match shape with
                     | `Good ->
                         Yojson.Safe.to_string
                           (Protocol.event_to_json { seq = at + 1; ts = 1.; session; body = Agent_finished { agent = Agent_id "a1"; summary = "ok" } })
                     | `Bad text -> String.map (function '\n' -> ' ' | c -> c) text)
                   shapes)
          |> map (fun lines -> List.filter (fun line -> String.trim line <> "") lines))
        (fun given ->
          let dir = Filename.temp_dir "teaide-pbt-journal" "" in
          ignore (Log.open_ ~dir);
          Out_channel.with_open_bin (file dir) (fun channel -> List.iter (fun line -> output_string channel (line ^ "\n")) given);
          match Log.open_ ~dir with
          | Error _ -> Test.fail_report "the journal did not open"
          | Ok log ->
              let events = Log.since log 0 in
              List.length events = List.length given
              && List.for_all2
                   (fun (event : Protocol.event) line ->
                     match event.body with
                     | Log_set_aside { file; _ } -> In_channel.with_open_bin file In_channel.input_all = line
                     | _ -> String.equal (Yojson.Safe.to_string (Protocol.event_to_json event)) line)
                   events given
              && List.for_all String.is_valid_utf_8 (lines dir)
              && (match Log.open_ ~dir with Ok again -> Log.since again 0 = events | Error _ -> false)
              || Test.fail_report "a line was lost, kept wrong, or the journal does not reopen the same");
    ]
