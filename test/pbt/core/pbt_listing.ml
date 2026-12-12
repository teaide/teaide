open QCheck2

let () =
  let modules = [ "Slack"; "Sentry"; "Linear"; "Stripe"; "Terminal"; "Tests"; "Notion"; "Vercel" ] in
  let api name =
    Result.get_ok
      (Integration.Bridge.api ~module_name:name ~integration:(String.lowercase_ascii name)
         (List.map
            (fun verb ->
              {
                Integration.Client.name = String.lowercase_ascii name ^ "_" ^ verb;
                about = verb ^ " in " ^ name;
                access = Reads;
                schema = `Assoc [ ("type", `String "object"); ("properties", `Assoc [ ("query", `Assoc [ ("type", `String "string") ]) ]) ];
                answer = None;
              })
            [ "search"; "read"; "list" ]))
  in
  let header name = "module " ^ name ^ " exposing" in
  let within text piece =
    let n = String.length piece in
    let rec at i = i + n <= String.length text && (String.sub text i n = piece || at (i + 1)) in
    at 0
  in
  let picked = Gen.(list_size (int_range 0 (List.length modules)) (oneof_list modules)) in
  let case =
    Gen.(
      map3
        (fun granted unlisted (before, after) ->
          let os = Os.granted ~apis:(List.map api (List.sort_uniq compare granted)) "/tmp" ~net:[] in
          (os, List.sort_uniq compare granted, unlisted, (before, before ^ "\n```elm\n" ^ Lang.Calls.source (Os.table os) ^ "```\n" ^ after, after)))
        picked picked
        (pair (string_size ~gen:(oneof_list [ 'a'; ' '; '\n'; '#' ]) (int_range 0 30)) (string_size ~gen:(oneof_list [ 'b'; ' '; '\n' ]) (int_range 0 30))))
  in
  let print (_, granted, unlisted, _) = "granted " ^ String.concat " " granted ^ "; unlisted " ^ String.concat " " unlisted in
  Pbt.run
    [
      Test.make ~name:"an unlisted module's signatures leave the prompt, every other module stays, and the text around it is kept"
        ~count:(Pbt.count 200) ~print case
        (fun (os, granted, unlisted, (before, system, after)) ->
          let listed = Agents.listed ~unlisted os system in
          match
            ( List.find_opt (fun name -> List.mem name unlisted && within listed (header name)) granted,
              List.find_opt (fun name -> (not (List.mem name unlisted)) && not (within listed (header name))) granted,
              (within listed (header "Agent"), String.starts_with ~prefix:before listed && String.ends_with ~suffix:after listed) )
          with
          | Some name, _, _ -> Test.fail_reportf "%s is still listed" name
          | None, Some name, _ -> Test.fail_reportf "%s is no longer listed" name
          | None, None, (false, _) -> Test.fail_report "the Agent module is gone"
          | None, None, (true, false) -> Test.fail_report "the text around the listing changed"
          | None, None, (true, true) -> true);
      Test.make ~name:"with nothing unlisted the prompt is the same text" ~count:(Pbt.count 100) ~print case
        (fun (os, _, _, (_, system, _)) -> String.equal (Agents.listed ~unlisted:[] os system) system);
      Test.make ~name:"a prompt that is not teagent's listing is left as it is" ~count:(Pbt.count 100) ~print case
        (fun (os, _, unlisted, _) -> String.equal (Agents.listed ~unlisted os "Plan this goal.") "Plan this goal.");
    ]
