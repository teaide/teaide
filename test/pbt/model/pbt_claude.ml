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
          let run = Claude.run claude ~folder ~environment ~system:"the system" [ { Llm.role = User; parts = [ Text "the task" ] } ] in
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
                (history, runs @ [ (varying, Claude.run claude ~folder ~environment:[||] ?stable ~system history) ]))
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
    ]
