open QCheck2

let path =
  Gen.(
    map2
      (fun folder rest -> folder ^ rest)
      (oneof_list [ "LAYERS"; "/etc"; "OUTSIDE"; "LAYERS/.."; "" ])
      (oneof_list [ "/Mine.elm"; "/../../.ssh/authorized_keys"; "/x/../Mine.elm"; "/people.json"; "/sub/Deep.elm"; "Mine.elm" ]))

let accepted =
  Test.make ~name:"accepting a logged proposal writes only an .elm program inside a layer folder, whatever path the log holds" ~count:(Pbt.count 300) ~print:Fun.id
    path (fun template ->
      let base = Filename.temp_dir "teaide-pbt-proposal" "" in
      let layers = Filename.concat base "layers" and outside = Filename.concat base "outside" in
      Unix.mkdir layers 0o755;
      Unix.mkdir outside 0o755;
      let path = Str.global_replace (Str.regexp_string "OUTSIDE") outside (Str.global_replace (Str.regexp_string "LAYERS") layers template) in
      Fun.protect ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote base))) (fun () ->
          match Log.open_ ~dir:base with
          | Error _ -> false
          | Ok log ->
              Fun.protect ~finally:(fun () -> Log.close log) @@ fun () ->
              let session = Protocol.Session_id "s" in
              ignore (Log.append log ~session (Layer_proposed { proposal = Proposal_id "p1"; path; source = "module Mine exposing (layer)\n"; scope = Person_scope; changes = []; before = []; after = []; capabilities = [] }));
              let result = Layers.Proposal.accept log ~session ~within:[ layers ] (Proposal_id "p1") in
              let placed = Filename.extension path = ".elm" && (not (List.mem ".." (String.split_on_char '/' path))) && String.starts_with ~prefix:(layers ^ "/") path in
              let nothing_outside = Sys.readdir outside = [||] && not (Sys.file_exists "/etc/Mine.elm") in
              nothing_outside && (match result with Ok _ -> placed && Sys.file_exists path | Error _ -> not placed)))

let () = Pbt.run [ accepted ]
