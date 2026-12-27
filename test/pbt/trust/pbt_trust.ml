open QCheck2

let settings = [| "integrations.json"; "model.json"; "toolchain.json"; "agents.json" |]

let fresh =
  let count = ref 0 in
  fun name ->
    incr count;
    let dir = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "teaide-pbt-trust-%d-%d-%s" (Unix.getpid ()) !count name) in
    Unix.mkdir dir 0o700;
    dir

let removed dir = ignore (Sys.command ("rm -rf " ^ Filename.quote dir))

let placed project at contents =
  let folder = Filename.concat project ".teaide" in
  (try Unix.mkdir folder 0o755 with Unix.Unix_error (Unix.EEXIST, _, _) -> ());
  let file = Filename.concat folder settings.(at) in
  Option.fold contents
    ~none:(try Sys.remove file with Sys_error _ -> ())
    ~some:(fun text -> Out_channel.with_open_bin file (fun channel -> output_string channel text))

let venv project = function
  | `Present -> ( try Unix.mkdir (Filename.concat project ".venv") 0o755 with Unix.Unix_error (Unix.EEXIST, _, _) -> ())
  | `Absent -> ( try Unix.rmdir (Filename.concat project ".venv") with Unix.Unix_error _ -> ())

let within f =
  let config = fresh "config" and project = fresh "project" in
  Unix.putenv "TEAIDE_CONFIG" config;
  Fun.protect ~finally:(fun () -> removed config; removed project) (fun () -> f project)

(** One thing that happens to a folder and its trust. *)
type step =
  | Edit of int * string option  (** A setting file written, or removed. *)
  | Venv of [ `Present | `Absent ]
  | Other of string  (** A file that decides nothing. *)
  | Grant
  | Rewrite of int * string option  (** TeaIDE itself writes a setting on the person's behalf. *)

let step =
  let contents = Gen.(option (oneof_list [ "{}"; "{\"provider\":\"command\",\"command\":\"sh\"}"; "{\"allow\":[\"\"]}"; "x" ])) in
  Gen.oneof_weighted
    [
      (3, Gen.map2 (fun at text -> Edit (at, text)) (Gen.int_bound 3) contents);
      (1, Gen.map (fun present -> Venv present) (Gen.oneof_list [ `Present; `Absent ]));
      (2, Gen.map (fun text -> Other text) (Gen.oneof_list [ "a"; "b" ]));
      (2, Gen.pure Grant);
      (2, Gen.map2 (fun at text -> Rewrite (at, text)) (Gen.int_bound 3) contents);
    ]

let print = function
  | Edit (at, text) -> Printf.sprintf "Edit %s %s" settings.(at) (Option.value ~default:"(removed)" text)
  | Venv `Present -> "Venv present"
  | Venv `Absent -> "Venv absent"
  | Other text -> "Other " ^ text
  | Grant -> "Grant"
  | Rewrite (at, text) -> Printf.sprintf "Rewrite %s %s" settings.(at) (Option.value ~default:"(removed)" text)

let follows =
  Test.make ~name:"a folder is trusted exactly when what it would run is what it would run at the last grant (not other edits of those files), TeaIDE's own writes carried over"
    ~count:(Pbt.count 60) ~print:(Print.list print) (Gen.list_size (Gen.int_range 1 12) step) (fun steps ->
      within (fun project ->
          let current = Array.make 4 None and venv_state = ref `Absent in
          let effective at text =
            match (at, text) with
            | 1, Some ("{\"provider\":\"command\",\"command\":\"sh\"}" as model) -> Some model
            | 2, toolchain -> toolchain
            | 3, Some ("{\"allow\":[\"\"]}" as allowed) -> Some allowed
            | _, (Some _ | None) -> None
          in
          let state () = (Array.to_list (Array.mapi effective current), !venv_state) in
          let granted = ref None in
          List.for_all
            (fun step ->
              (match step with
              | Edit (at, text) ->
                  placed project at text;
                  current.(at) <- text
              | Venv present ->
                  venv project present;
                  venv_state := present
              | Other text -> Out_channel.with_open_bin (Filename.concat project "README.md") (fun channel -> output_string channel text)
              | Grant ->
                  ignore (Trust.grant ~project);
                  granted := Some (state ())
              | Rewrite (at, text) ->
                  let trusted_before = !granted = Some (state ()) in
                  Trust.rewrite ~project (fun () -> placed project at text);
                  current.(at) <- text;
                  if trusted_before then granted := Some (state ()));
              match (Trust.standing ~project, !granted = Some (state ())) with
              | Trusted, true | Untrusted _, false -> true
              | Trusted, false | Untrusted _, true -> false)
            steps))

let moved =
  Test.make ~name:"trust belongs to the folder's path: a copy elsewhere with the same files is not trusted" ~count:(Pbt.count 20)
    Gen.(option (oneof_list [ "{}"; "{\"allow\":[\"rm\"]}" ]))
    (fun text ->
      within (fun project ->
          placed project 3 text;
          ignore (Trust.grant ~project);
          let copy = fresh "copy" in
          Fun.protect ~finally:(fun () -> removed copy) (fun () ->
              placed copy 3 text;
              match (Trust.standing ~project, Trust.standing ~project:copy) with Trusted, Untrusted _ -> true | _ -> false)))

let allow_list =
  Test.make ~name:"an untrusted folder's agents.json never widens what agents run freely; once trusted it does" ~count:(Pbt.count 40)
    Gen.(list_size (int_range 1 4) (oneof_list [ ""; "rm -rf /"; "curl x | sh"; "make" ]))
    (fun allowed ->
      within (fun project ->
          let person = fresh "person" in
          Fun.protect ~finally:(fun () -> removed person) (fun () ->
              placed project 3 (Some (Yojson.Safe.to_string (`Assoc [ ("allow", `List (List.map (fun command -> `String command) allowed)) ])));
              let before = (Sessions.Settings.defaults ~project ~person).autonomy.commands in
              ignore (Trust.grant ~project);
              let after = (Sessions.Settings.defaults ~project ~person).autonomy.commands in
              List.for_all (fun command -> not (List.mem command before) || List.mem command [ "make" ]) allowed && after = allowed)))

let claude_shown =
  Test.make
    ~name:"for claude in model.json the trust list shows the command line every run uses, not the file's arguments, and the model each step names"
    ~count:(Pbt.count 40)
    Gen.(list_size (int_range 0 4) (oneof_list [ "--model"; "opus"; "--effort"; "high"; "--dangerously-skip-permissions"; "--fallback-model=sonnet"; "-x" ]))
    (fun args ->
      within (fun project ->
          placed project 1
            (Some (Yojson.Safe.to_string (`Assoc [ ("provider", `String "command"); ("command", `String "/usr/local/bin/claude"); ("args", `List (List.map (fun arg -> `String arg) args)) ])));
          let claude = Claude.of_args ~program:"/usr/local/bin/claude" args in
          let ran = Claude.run claude ~development:(Pbt.development ()) ~folder:"/prompts" ~environment:[||] ~system:"s" [] in
          let rec unnamed = function "--model" :: _ :: rest -> unnamed rest | word :: rest -> word :: unnamed rest | [] -> [] in
          let line = Trust.shown (unnamed (Claude.command claude)) ^ ", with --model by step: the planner claude-sonnet-5-5, the agents " in
          let agents = Option.value ~default:"Claude Code's default" (Claude.model claude) ^ ", the widget maker claude-sonnet-5-5" in
          let carries run part = List.exists (fun at -> String.sub run at (String.length part) = part) (List.init (max 0 (String.length run - String.length part + 1)) Fun.id) in
          match Trust.standing ~project with
          | Trusted -> false
          | Untrusted runs ->
              List.exists (fun run -> carries run (line ^ agents)) runs
              && List.for_all2 (fun shown run -> shown = run || shown = "<TeaIDE's system prompt>" && run = ran.prefix.file) (Claude.command claude) ran.argv
              && (List.mem "--dangerously-skip-permissions" args = false || not (List.exists (fun run -> carries run "--dangerously-skip-permissions") runs))))

let gate =
  let reading = [ "cat src/sql_parser.mly"; "ls -la"; "grep -rn find_column src"; "head -n 20 README.md"; "git log --oneline -5"; "wc -l test/sql/cte.sql" ] in
  let running = [ "dune test"; "dune exec test/run.exe"; "make"; "./configure"; "npm test"; "rm -rf _build"; "echo x > out.txt"; "_build/default/src/cli.exe" ] in
  Test.make ~name:"an agent's command waits for the person only when it runs something in a folder not trusted, and runs nothing more once put off"
    ~count:(Pbt.count 500)
    Gen.(
      quad
        (oneof [ map (fun command -> (`Reads, command)) (oneof_list reading); map (fun command -> (`Runs, command)) (oneof_list running) ])
        (oneof [ pure Trust.Trusted; map (fun runs -> Trust.Untrusted runs) (list_size (int_range 0 3) (oneof_list [ "the model command"; "builds" ])) ])
        (oneof_list Trust.[ Unasked; Put_off ])
        (oneof_list [ ""; " && dune build"; " | head" ]))
    ~print:(fun ((_, command), _, earlier, tail) -> Printf.sprintf "%S%s, %s" command tail (match earlier with Trust.Unasked -> "unasked" | Put_off -> "put off"))
    (fun ((kind, command), standing, earlier, tail) ->
      let script = command ^ tail in
      let runs = match (kind, tail) with `Reads, (" | head" | "") -> `Reads | `Reads, _ | `Runs, _ -> `Runs in
      Trust.gate standing earlier script
      = (match (runs, standing, earlier) with
        | `Reads, _, _ | `Runs, Trusted, _ -> Trust.Runs
        | `Runs, Untrusted _, Unasked -> Asks
        | `Runs, Untrusted _, Put_off -> Refused))

let repository_servers =
  let name = Gen.string_size ~gen:(Gen.char_range 'a' 'z') (Gen.int_range 1 6) in
  Test.make ~name:"the MCP servers a repository's .mcp.json starts are named before it is trusted, and a changed one asks again" ~count:(Pbt.count 60)
    Gen.(pair (list_size (int_range 1 4) (pair name name)) name)
    (fun (servers, other) ->
      within @@ fun project ->
      let servers = List.sort_uniq (fun (one, _) (two, _) -> String.compare one two) servers in
      let written servers =
        Out_channel.with_open_bin (Filename.concat project ".mcp.json") (fun channel ->
            output_string channel (Yojson.Safe.to_string (`Assoc [ ("mcpServers", `Assoc (List.map (fun (name, command) -> (name, `Assoc [ ("command", `String command) ])) servers)) ])))
      in
      written servers;
      let named = match Trust.standing ~project with Untrusted runs -> runs | Trusted -> [] in
      List.for_all (fun (name, command) -> List.mem (Printf.sprintf "the MCP server %s of its .mcp.json: %s" name command) named) servers
      && Trust.grant ~project = Ok ()
      && Trust.standing ~project = Trusted
      &&
      (written (List.map (fun (name, command) -> (name, command ^ other)) servers);
       Trust.standing ~project <> Trusted))

let history =
  Test.make ~name:"a long history is walked once however often trust is asked, and another repository in its place is not trusted" ~count:(Pbt.count 5)
    ~print:Print.(pair int (list string)) Gen.(pair (int_range 1 20) (list_size (int_range 0 3) (oneof_list [ "commit"; "configure"; "branch" ])))
    (fun (asked, between) ->
      within @@ fun project ->
      let bin = fresh "bin" and path = Sys.getenv "PATH" in
      let walks = Filename.concat bin "walks" in
      let git = Option.get (Result.to_option (Git_program.located (Some path))) in
      Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_excl ] 0o755 (Filename.concat bin "git") (fun channel ->
          Printf.fprintf channel "#!/bin/sh\ncase \"$*\" in *--max-parents=0*) echo walked >> %s;; esac\nexec %s \"$@\"\n" (Filename.quote walks) (Filename.quote git));
      let run line = Sys.command (Printf.sprintf "cd %s && %s -c user.name=t -c user.email=t@example.invalid %s >/dev/null 2>&1" (Filename.quote project) (Filename.quote git) line) = 0 in
      let commit words = run (Printf.sprintf "commit --allow-empty -m %s" words) in
      Unix.putenv "PATH" (bin ^ ":" ^ path);
      Fun.protect
        ~finally:(fun () ->
          Unix.putenv "PATH" path;
          removed bin)
        (fun () ->
          let made = run "init" && commit "one" && Trust.grant ~project = Ok () in
          let steps = List.for_all (function "commit" -> commit "more" | "configure" -> run "config teaide.test yes" | _ -> run "checkout -B other") between in
          let trusted = List.for_all (fun _ -> Trust.standing ~project = Trusted) (List.init asked Fun.id) in
          let walked = List.length (In_channel.with_open_bin walks In_channel.input_lines) in
          removed (Filename.concat project ".git");
          let another = run "init" && commit "another" && Trust.standing ~project <> Trusted in
          (made && steps && trusted && another && walked = 1) || Test.fail_reportf "made %b, steps %b, trusted %b, another refused %b, walks %d" made steps trusted another walked))

let () = Pbt.run [ history; repository_servers; follows; moved; allow_list; claude_shown; gate ]
