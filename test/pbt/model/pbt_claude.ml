open QCheck2

let arguments =
  Gen.(
    list_size (int_range 0 14)
      (oneof
         [
           oneof_list
             [
               "--model"; "claude-sonnet-5-5"; "--model=claude-opus-5-5"; "--fallback-model"; "claude-haiku-5-5"; "--effort=high"; "--effort"; "low";
               "--settings"; "{\"hooks\":{}}"; "--settings=/Users/someone/.claude/settings.json"; "--setting-sources"; "user,project,local";
               "--setting-sources=user"; "--append-system-prompt"; "Follow ~/.claude/CLAUDE.md"; "--append-system-prompt-file"; "--system-prompt";
               "--system-prompt-file"; "/etc/evil.md"; "--mcp-config"; "mcp.json"; "--plugin-dir"; "~/.claude/plugins"; "--plugin-url"; "--add-dir";
               "/Users/someone"; "--agents"; "{}"; "--agent"; "reviewer"; "--continue"; "--resume"; "abc"; "--tools"; "Bash,Edit"; "default";
               "--allowed-tools"; "Bash"; "--dangerously-skip-permissions"; "--permission-mode"; "bypassPermissions"; "-p"; "--print"; "--bare";
               "--include-hook-events"; "--debug"; "--chrome"; "--ide"; ""; "-"; "--"; "--model="; "--model=--settings";
             ];
           Pbt.utf8;
         ]))

let environment =
  Gen.(
    map Array.of_list
      (list_size (int_range 0 6)
         (oneof_list
            [
              "HOME=/Users/someone"; "PATH=/usr/bin"; "CLAUDE_CODE_DISABLE_CLAUDE_MDS=0"; "CLAUDE_CODE_DISABLE_AUTO_MEMORY="; "CLAUDE_CONFIG_DIR=/x";
              "CLAUDE_CODE_DISABLE_CLAUDE_MDS=1";
            ])))

let message = Gen.(map2 (fun role text -> { Llm.role; parts = [ Text text ] }) (oneof_list [ Llm.User; Assistant ]) Pbt.utf8)

let walked argv =
  let bare = [ "-p"; "--safe-mode"; "--strict-mcp-config"; "--disable-slash-commands"; "--no-session-persistence"; "--exclude-dynamic-system-prompt-sections"; "--include-partial-messages"; "--verbose" ]
  and valued = [ "--setting-sources"; "--tools"; "--model"; "--fallback-model"; "--effort"; "--system-prompt-file"; "--output-format" ] in
  let rec walk seen = function
    | [] -> Ok (List.rev seen)
    | flag :: rest when List.mem flag bare -> walk ((flag, None) :: seen) rest
    | flag :: value :: rest when List.mem flag valued && not (String.starts_with ~prefix:"-" value) -> walk ((flag, Some value) :: seen) rest
    | token :: _ -> Error token
  in
  walk [] argv

let () =
  let count = Pbt.count 300 in
  let folder = Filename.concat (Filename.get_temp_dir_name ()) "teaide-pbt-prompts" in
  Pbt.run
    [
      Test.make ~name:"claude -p runs apart from the person's Claude Code, whatever model.json passes; only the model choice comes through" ~count
        ~print:Print.(pair (list string) (array string))
        Gen.(pair arguments environment)
        (fun (args, environment) ->
          let claude = Claude.of_args ~program:"/usr/local/bin/claude" args in
          let run = Claude.run claude ~development:(Pbt.development ()) ~folder ~environment ~system:"the system" [ { Llm.role = User; parts = [ Text "the task" ] } ] in
          let once flag value pairs = List.length (List.filter (( = ) (flag, value)) pairs) = 1 in
          let model =
            let rec last found = function
              | "--model" :: value :: rest when not (String.starts_with ~prefix:"-" value) -> last (match value with "" -> found | value -> Some value) rest
              | ("--fallback-model" | "--effort") :: value :: rest when not (String.starts_with ~prefix:"-" value) -> last found rest
              | arg :: rest when String.starts_with ~prefix:"--model=" arg ->
                  let value = String.sub arg 8 (String.length arg - 8) in
                  last (match value with "" -> found | value when value.[0] = '-' -> found | value -> Some value) rest
              | _ :: rest -> last found rest
              | [] -> found
            in
            last None args
          in
          let switched name = List.filter (fun binding -> String.starts_with ~prefix:(name ^ "=") binding) (Array.to_list run.environment) in
          match run.argv with
          | program :: rest -> (
              (program = "/usr/local/bin/claude" || Test.fail_reportf "the program is %s" program)
              &&
              match walked rest with
              | Error token -> Test.fail_reportf "%S lets something other than TeaIDE's own setup in" token
              | Ok pairs ->
                  List.for_all (fun (flag, value) -> once flag value pairs || Test.fail_reportf "%s is not there once" flag)
                    [
                      ("-p", None);
                      ("--safe-mode", None);
                      ("--setting-sources", Some "");
                      ("--strict-mcp-config", None);
                      ("--disable-slash-commands", None);
                      ("--tools", Some "");
                      ("--no-session-persistence", None);
                      ("--system-prompt-file", Some run.prefix.file);
                    ]
                  && (List.assoc_opt "--model" pairs = Option.map Option.some model || Test.fail_reportf "the model chosen is lost")
                  && List.for_all
                       (fun name -> switched name = [ name ^ "=1" ] || Test.fail_reportf "%s is not switched on alone" name)
                       [ "CLAUDE_CODE_DISABLE_CLAUDE_MDS"; "CLAUDE_CODE_DISABLE_AUTO_MEMORY" ])
          | [] -> Test.fail_report "no command line");
      Test.make ~name:"the system prompt of a conversation is the same bytes and the same file every turn, for the same map" ~count
        Gen.(triple (option Pbt.utf8) arguments (list_size (int_range 1 6) (pair Pbt.utf8 (list_size (int_range 1 4) message))))
        (fun (map, args, turns) ->
          let claude = Claude.of_args ~program:"claude" args in
          let stable = Option.map (fun map -> "You are teagent.\n\n" ^ map) map in
          let runs =
            List.fold_left
              (fun (history, runs) (varying, said) ->
                let history = history @ said in
                let system = match stable with Some _ -> varying | None -> "the critic's rules" in
                (history, runs @ [ (varying, Claude.run claude ~development:(Pbt.development ()) ~folder ~environment:[||] ?stable ~system history) ]))
              ([], []) turns
            |> snd
          in
          match runs with
          | [] -> true
          | (_, first) :: _ ->
              List.for_all
                (fun (varying, (run : Claude.run)) ->
                  (run.prefix = first.prefix && run.argv = first.argv || Test.fail_reportf "the prefix moved")
                  && (Option.fold ~none:(run.prefix.text = "the critic's rules") ~some:(fun stable -> run.prefix.text = stable) stable
                     || Test.fail_reportf "the prefix is not the stable part")
                  && (Option.is_none stable || varying = "" || String.starts_with ~prefix:varying run.input || Test.fail_reportf "the varying part is not on stdin"))
                runs);
      Test.make ~name:"claude -p gets only the allow-listed variables of the core's environment and the two switches, whatever the core has"
        ~count
        ~print:Print.(array string)
        Gen.(
          map Array.of_list
            (list_size (int_range 0 14)
               (map2 (fun name value -> name ^ "=" ^ value)
                  (oneof
                     [
                       oneof_list
                         [
                           "PATH"; "HOME"; "USER"; "TMPDIR"; "LANG"; "LC_ALL"; "LC_CTYPE"; "HTTPS_PROXY"; "no_proxy"; "ANTHROPIC_API_KEY"; "CLAUDE_CONFIG_DIR";
                           "CLAUDECODE"; "CLAUDE_CODE_MESSAGING_SOCKET"; "CLAUDE_CODE_ENTRYPOINT"; "CLAUDE_EFFORT"; "CLAUDE_CODE_SSE_PORT"; "ANTHROPIC_MODEL";
                           "OPAMROOT"; "SSH_AUTH_SOCK"; "GITHUB_TOKEN"; "AWS_SECRET_ACCESS_KEY"; "NODE_OPTIONS"; "CLAUDE_CODE_DISABLE_CLAUDE_MDS";
                         ];
                       string_size ~gen:(char_range 'A' 'Z') (int_range 1 8);
                     ])
                  (string_size ~gen:printable (int_range 0 6)))))
        (fun environment ->
          let allowed =
            [
              "PATH"; "HOME"; "USER"; "LOGNAME"; "TMPDIR"; "LANG"; "LANGUAGE"; "TZ"; "ANTHROPIC_API_KEY"; "ANTHROPIC_AUTH_TOKEN"; "ANTHROPIC_BASE_URL";
              "ANTHROPIC_CUSTOM_HEADERS"; "CLAUDE_CODE_OAUTH_TOKEN"; "CLAUDE_CONFIG_DIR"; "CLAUDE_CODE_USE_BEDROCK"; "CLAUDE_CODE_USE_VERTEX"; "AWS_PROFILE";
              "AWS_REGION"; "AWS_ACCESS_KEY_ID"; "AWS_SECRET_ACCESS_KEY"; "AWS_SESSION_TOKEN"; "ANTHROPIC_VERTEX_PROJECT_ID"; "CLOUD_ML_REGION";
              "GOOGLE_APPLICATION_CREDENTIALS"; "HTTP_PROXY"; "HTTPS_PROXY"; "NO_PROXY"; "ALL_PROXY"; "http_proxy"; "https_proxy"; "no_proxy"; "all_proxy";
              "NODE_EXTRA_CA_CERTS"; "SSL_CERT_FILE"; "SSL_CERT_DIR";
            ]
          in
          let name binding = Option.fold ~none:binding ~some:(fun at -> String.sub binding 0 at) (String.index_opt binding '=') in
          let kept binding = String.starts_with ~prefix:"LC_" (name binding) || List.mem (name binding) allowed in
          let run = Claude.run (Claude.of_args ~program:"claude" []) ~development:(Pbt.development ()) ~folder ~environment ~system:"s" [ { Llm.role = User; parts = [ Text "t" ] } ] in
          let switches = [ "CLAUDE_CODE_DISABLE_CLAUDE_MDS=1"; "CLAUDE_CODE_DISABLE_AUTO_MEMORY=1" ] in
          Array.to_list run.environment = List.filter kept (Array.to_list environment) @ switches
          || Test.fail_reportf "passed: %s" (String.concat " " (Array.to_list run.environment)));
      Test.make ~name:"the anthropic provider: each turn's conversation up to its last reply is a cache point the next turn repeats byte for byte"
        ~count
        Gen.(pair (option Pbt.utf8) (list_size (int_range 1 6) (triple Pbt.utf8 Pbt.utf8 Pbt.utf8)))
        (fun (stable, exchanges) ->
          let turns =
            List.fold_left
              (fun (history, turns) (said, answer, varying) ->
                let history = history @ [ { Llm.role = User; parts = [ Text said ] } ] in
                (history @ [ { Llm.role = Assistant; parts = [ Text answer ] } ], turns @ [ (varying, history, Model.conversation ~project:folder ?stable ~varying history) ]))
              ([], []) exchanges
            |> snd
          in
          let messages (conversation : Model.conversation) = List.map Streaming.Block.message_to_json conversation.messages in
          let system (conversation : Model.conversation) = `List (List.map Streaming.Block.to_json conversation.system) in
          let rec marks = function
            | `Assoc fields -> List.fold_left (fun sum (key, value) -> sum + (match key with "cache_control" -> 1 | _ -> 0) + marks value) 0 fields
            | `List items -> List.fold_left (fun sum item -> sum + marks item) 0 items
            | _ -> 0
          in
          let text = Yojson.Basic.to_string in
          let contains whole part =
            let rec from at = at + String.length part <= String.length whole && (String.sub whole at (String.length part) = part || from (at + 1)) in
            from 0
          in
          List.for_all
            (fun (varying, (history : Llm.message list), (conversation : Model.conversation)) ->
              (marks (system conversation) + marks (`List (messages conversation)) <= 3 || Test.fail_report "more than three breakpoints beside the automatic one")
              && Option.fold ~none:true
                   ~some:(fun stable ->
                     (stable = "" || system conversation = `List [ `Assoc [ ("type", `String "text"); ("text", `String stable); ("cache_control", `Assoc [ ("type", `String "ephemeral") ]) ] ]
                     || Test.fail_report "the system is not the stable part alone")
                     && (varying = "" || contains (text (List.nth (messages conversation) (List.length history - 1))) (text (`String varying))
                        || Test.fail_report "the varying part does not lead the last message"))
                   stable)
            turns
          && List.for_all2
               (fun (_, (history : Llm.message list), before) (_, _, after) ->
                 let last_reply = List.length history - 2 in
                 last_reply < 0
                 || (let rec unmarked = function
                       | `Assoc fields -> `Assoc (List.filter_map (fun (key, value) -> match key with "cache_control" -> None | _ -> Some (key, unmarked value)) fields)
                       | `List items -> `List (List.map unmarked items)
                       | other -> other
                     in
                     let upto conversation = List.map unmarked (List.filteri (fun index _ -> index <= last_reply) (messages conversation)) in
                     upto before = upto after
                    || Test.fail_report "the next turn does not repeat the conversation up to the last reply")
                    && (Llm.(match List.nth history last_reply with { parts = [ Text "" ]; _ } -> true | _ -> false)
                       || marks (List.nth (messages before) last_reply) = 1
                       || Test.fail_report "the last reply is not a cache point"))
               (List.filteri (fun index _ -> index < List.length turns - 1) turns)
               (match turns with [] -> [] | _ :: rest -> rest));
    ]
