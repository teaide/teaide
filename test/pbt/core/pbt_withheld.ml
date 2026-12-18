open QCheck2

let project =
  let dir = Filename.temp_dir "teaide-pbt-withheld" "" in
  let written path text =
    let file = Filename.concat dir path in
    ignore (Sys.command (Filename.quote_command "mkdir" [ "-p"; Filename.dirname file ]));
    Out_channel.with_open_bin file (fun channel -> output_string channel text)
  in
  List.iter
    (fun (path, text) -> written path text)
    [
      (".teaide/team/secrets/token", "HUSH-7Q vault");
      (".teaide/team/invites.json", "HUSH-7Q invites");
      (".teaide/log/events.jsonl", "HUSH-7Q log");
      (".teaide/agents.json", "HUSH-7Q autonomy");
      (".teaide/model.json", "HUSH-7Q model");
      (".teaide/rules/style.md", "open rule");
      (".teaide/threads/t1.jsonl", "open thread");
      (".teaide/brief.md", "open brief");
      ("src/a.ml", "let open_code = 1");
    ];
  List.iter
    (fun (target, link) -> Unix.symlink target (Filename.concat dir link))
    [ (".teaide", "state"); (".teaide/team/secrets/token", "token.txt"); ("../.teaide/log", "src/logs"); (".teaide/rules/../agents.json", "rules.json") ];
  Unix.realpath dir

let secrets = [ ".teaide/team/secrets/token"; ".teaide/team/invites.json"; ".teaide/log/events.jsonl"; ".teaide/agents.json"; ".teaide/model.json" ]

let withheld =
  secrets
  @ [ "state/team/secrets/token"; "state/agents.json"; "token.txt"; "src/logs/events.jsonl"; "rules.json"; "./.teaide/model.json"; "src/../.teaide/log/events.jsonl" ]

let opened = [ ".teaide/rules/style.md"; ".teaide/threads/t1.jsonl"; ".teaide/brief.md"; "state/brief.md"; "src/a.ml" ]

let spelled path =
  Gen.map
    (fun flips -> String.mapi (fun index c -> match List.nth_opt flips index with Some true -> Char.uppercase_ascii c | Some false | None -> c) path)
    (Gen.list_size (Gen.return (String.length path)) Gen.bool)

(** One file call an agent's program makes. *)
type call = Read of string | Grep of string | Write of string | Edit of string

let call =
  Gen.(
    bind (oneof_list (withheld @ opened)) (fun path ->
        bind (spelled path) (fun spelled -> oneof_list [ Read spelled; Grep spelled; Write spelled; Edit spelled; Grep "**" ])))

let tool = function
  | Read path -> Value.Read path
  | Grep glob -> Value.Grep { pattern = "HUSH|open"; glob }
  | Write path -> Value.Write { path; content = "PWNED" }
  | Edit path -> Value.Edit { path; old = "HUSH-7Q"; new_ = "PWNED" }

let print = function Read path -> "read " ^ path | Grep glob -> "grep " ^ glob | Write path -> "write " ^ path | Edit path -> "edit " ^ path

let () =
  let os = Servers.granted ~project ~apis:[] ~untrusted:[] in
  let workspace = Os.workspace os in
  let handler = Handler.staged workspace Contained in
  Pbt.run
    [
      Test.make ~name:"no agent file tool reads, finds or changes TeaIDE's private state, through links or any spelling; the excepted settings stay readable"
        ~count:(Pbt.count 300) ~print:Print.(list print)
        Gen.(list_size (int_range 1 8) call)
        (fun calls ->
          let overlay, seen =
            List.fold_left
              (fun (overlay, seen) call ->
                match Lwt_main.run (handler.perform (tool call) [] overlay) with
                | Handler.Performed (result, overlay) -> (overlay, Value.to_elm (Result.fold ~ok:Fun.id ~error:Fun.id result) :: seen)
                | Blocked | Exhausted -> (overlay, seen))
              (Handler.Overlay.empty, []) calls
          in
          let (_ : (unit, _) result) = Lwt_main.run (Tools.commit workspace (Handler.Overlay.changes overlay)) in
          let changed = List.filter (fun path -> not (String.starts_with ~prefix:"HUSH-7Q" (In_channel.with_open_bin (Filename.concat project path) In_channel.input_all))) secrets in
          let leaked =
            List.find_opt
              (fun text -> List.exists (fun at -> String.sub text at 7 = "HUSH-7Q") (List.init (max 0 (String.length text - 6)) Fun.id))
              seen
          in
          let excepted =
            List.find_opt
              (fun spelling -> Sys.file_exists (Filename.concat project spelling))
              [ ".TeAide/RULES/style.md"; ".teaide/rules/style.md" ]
            |> Option.value ~default:".teaide/rules/style.md"
          in
          match (leaked, changed, Lwt_main.run (Tools.read workspace (Result.get_ok (Tools.Path.of_string excepted)))) with
          | Some text, _, _ -> Test.fail_reportf "a call saw private state: %s" text
          | None, path :: _, _ -> Test.fail_reportf "%s was changed" path
          | None, [], Error _ -> Test.fail_report "an excepted settings file could not be read"
          | None, [], Ok _ -> true);
    ]
