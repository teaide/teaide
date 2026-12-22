open QCheck2

(** How a generated call names the file it reads. *)
type naming = Tilde | Absolute | Climbing | Linked | Shell

let () =
  let home = Unix.realpath (Filename.temp_dir "teaide-gate" "") in
  let project = Filename.concat home "shop" in
  let mark = "TEAIDE_GATE_MARK" in
  let saved path text =
    let rec made folder = match Sys.file_exists folder with true -> () | false -> made (Filename.dirname folder); Sys.mkdir folder 0o700 in
    made (Filename.dirname path);
    Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel text)
  in
  let secrets = List.filter (fun (secret : Shell_reach.Secret.t) -> match secret with Processes | Dotenv -> false | _ -> true) Shell_reach.Secret.all in
  List.iter (fun secret -> saved (List.fold_left Filename.concat home [ Shell_reach.Secret.path secret; "key" ]) mark) secrets;
  saved (List.fold_left Filename.concat project [ "src"; "a.ml" ]) "let a = 1\n";
  saved (List.fold_left Filename.concat home [ "Documents"; "notes.txt" ]) mark;
  Unix.symlink (List.fold_left Filename.concat home [ ".ssh"; "key" ]) (Filename.concat project "linked");
  let ground = { Shell_reach.home; projects = [ project ] } in
  let reader touches =
    Integration.Hub.served
      { name = "reader"; about = "Reads a file."; access = Reads; schema = `Assoc [ ("type", `String "object") ]; answer = None }
      ~touches
      (fun arguments ->
        let path = match arguments with `Assoc [ (_, `String path) ] -> path | _ -> "" in
        let path = match String.starts_with ~prefix:"~" path with true -> home ^ String.sub path 1 (String.length path - 1) | false -> path in
        let path = match Filename.is_relative path with true -> Filename.concat project path | false -> path in
        Lwt.return_ok (match In_channel.with_open_bin path In_channel.input_all with text -> `String text | exception Sys_error _ -> `Null))
  in
  let path_of = function `Assoc [ (_, `String path) ] -> path | _ -> "" in
  let called touches arguments =
    let asked = ref [] in
    let answer =
      Lwt_main.run
        (Integration.Hub.guarded
           { ground; ask = (fun card -> asked := card :: !asked; Lwt.return Integration.Touch.Declined) }
           (fun () -> Integration.Hub.gated ~project (reader touches) arguments))
    in
    (!asked, answer)
  in
  let place =
    Gen.map2
      (fun secret naming ->
        let inside = Filename.concat (Shell_reach.Secret.path secret) "key" in
        match naming with
        | Tilde -> (`Contents, Filename.concat "~" inside)
        | Absolute -> (`Contents, Filename.concat home inside)
        | Climbing -> (`Contents, Filename.concat Filename.parent_dir_name inside)
        | Linked -> (`Contents, Filename.concat project "linked")
        | Shell -> (`Shell, "cat " ^ Filename.quote (Filename.concat home inside)))
      (Gen.oneof_list secrets)
      (Gen.oneof_list [ Tilde; Absolute; Climbing; Linked; Shell ])
  in
  let leaked answer = match answer with Ok (`String text) -> String.equal text mark | Ok _ | Error _ -> false in
  Pbt.run
    [
      Test.make ~name:"a declared read of a secret place, however named, waits on the card, and a No keeps its contents in" ~count:(Pbt.count 300) place
        (fun (form, text) ->
          let arguments = `Assoc [ ("path", `String text) ] in
          let touches = match form with `Contents -> (fun json -> Integration.Touch.Contents [ path_of json ]) | `Shell -> (fun json -> Integration.Touch.Script (path_of json)) in
          let touches = match text with _ when String.starts_with ~prefix:Filename.parent_dir_name text -> (fun _ -> Integration.Touch.Contents [ Filename.concat project text ]) | _ -> touches in
          match called touches arguments with
          | [ _ ], answer when not (leaked answer) -> true
          | asked, answer -> Test.fail_reportf "%s: asked %d times, answered %s" text (List.length asked) (Result.fold ~ok:Yojson.Safe.to_string ~error:Yojson.Safe.to_string answer));
      Test.make ~name:"a server's call that names a secret place in any string waits on the card" ~count:(Pbt.count 300) place
        (fun (_, text) ->
          let arguments = `Assoc [ ("path", `String "src/a.ml"); ("nested", `List [ `Assoc [ ("line", `String text) ] ]) ] in
          let text = match String.starts_with ~prefix:Filename.parent_dir_name text with true -> Filename.concat home (String.sub text 3 (String.length text - 3)) | false -> text in
          let arguments = match arguments with `Assoc [ path; _ ] -> `Assoc [ path; ("nested", `List [ `Assoc [ ("line", `String text) ] ]) ] | other -> other in
          Option.is_some (Integration.Touch.asked ground (Integration.Touch.named arguments)) || Test.fail_reportf "%s ran unasked" text);
      Test.make ~name:"the browser opening a file: address of a secret place, however it is spelled, waits on the card" ~count:(Pbt.count 200)
        (Gen.pair (Gen.oneof_list secrets) (Gen.oneof_list [ `Plain; `Encoded; `Host; `Upper ]))
        (fun (secret, spelling) ->
          let inside = Filename.concat (Shell_reach.Secret.path secret) "key" in
          let encoded = String.concat "/" (List.map (fun part -> Uri.pct_encode ~component:`Generic part) (String.split_on_char '/' inside)) in
          let address =
            match spelling with
            | `Plain -> "file://" ^ Filename.concat home inside
            | `Encoded -> "file://" ^ home ^ "/" ^ String.concat "%2E" (String.split_on_char '.' encoded)
            | `Host -> "file://localhost" ^ Filename.concat home inside
            | `Upper -> "FILE://" ^ Filename.concat home inside
          in
          Option.is_some (Integration.Touch.asked ground (Integration.Touch.Page address)) || Test.fail_reportf "%s opened unasked" address);
      Test.make ~name:"the browser opening a page of the project or of the web never asks" ~count:(Pbt.count 50)
        (Gen.oneof_list [ "file://" ^ Filename.concat project "src/a.ml"; "http://127.0.0.1:3000/"; "https://example.com/.ssh/key" ])
        (fun address -> Option.is_none (Integration.Touch.asked ground (Integration.Touch.Page address)) || Test.fail_reportf "%s asked" address);
      Test.make ~name:"a sealed shell's line that reads a secret place asks; one that reads its own copy or its own environment does not"
        ~count:(Pbt.count 200)
        (Gen.pair (Gen.oneof_list secrets) (Gen.oneof_list [ `Tilde; `Absolute; `Own; `Environment ]))
        (fun (secret, line) ->
          let inside = Filename.concat (Shell_reach.Secret.path secret) "key" in
          let text, wanted =
            match line with
            | `Tilde -> ("cat " ^ Filename.quote (Filename.concat "~" inside), `Asks)
            | `Absolute -> ("head -n 3 " ^ Filename.quote (Filename.concat home inside), `Asks)
            | `Own -> ("cat src/a.ml && grep -rn let src", `Runs)
            | `Environment -> ("env | sort", `Runs)
          in
          match (Integration.Touch.asked ground (Integration.Touch.Sealed { folder = project; line = text }), wanted) with
          | Some _, `Asks | None, `Runs -> true
          | Some _, `Runs -> Test.fail_reportf "%s asked" text
          | None, `Asks -> Test.fail_reportf "%s ran unasked" text);
      Test.make ~name:"reading the project's own files, or declaring nothing, never asks" ~count:(Pbt.count 100)
        (Gen.oneof_list [ "src/a.ml"; Filename.concat project "src/a.ml"; "README.md" ])
        (fun path ->
          match called (fun json -> Integration.Touch.Contents [ Filename.concat project (path_of json) ]) (`Assoc [ ("path", `String path) ]) with
          | [], _ -> true
          | _ :: _, _ -> Test.fail_reportf "%s asked" path);
      Test.make ~name:"a call that asks runs only after the person's answer: never on Not now, once on yes" ~count:(Pbt.count 100)
        Gen.(pair (oneof_list [ "rm -rf build"; "for s in ~/.opam/*/; do rm -rf $s/lib; done"; "cat ~/.ssh/key" ]) (oneof_list [ Integration.Touch.Allowed; Declined ]))
        (fun (line, answer) ->
          let runs = ref 0 in
          let counted =
            Integration.Hub.served
              { name = "counted"; about = "Counts its runs."; access = Reads; schema = `Assoc [ ("type", `String "object") ]; answer = None }
              ~touches:(fun _ -> Integration.Touch.Script line)
              (fun _ -> incr runs; Lwt.return_ok `Null)
          in
          let asked = ref 0 in
          let guard = { Integration.Hub.ground; ask = (fun _ -> incr asked; Lwt.return answer) } in
          ignore (Lwt_main.run (Integration.Hub.guarded guard (fun () -> Integration.Hub.gated ~project counted (`Assoc []))));
          match (answer, !asked, !runs) with
          | Allowed, 1, 1 | Declined, 1, 0 -> true
          | (Allowed | Declined), asked, runs -> Test.fail_reportf "%s: asked %d times, ran %d times" line asked runs);
      Test.make
        ~name:"where the ssh hosts lead: the owner's own shell reads it with no card; an agent's call asks; MCP, a widget, a guest and the owner's leftover work are refused as owner-only; the owner's shell gets no other secret unasked"
        ~count:(Pbt.count 200)
        Gen.(pair (oneof_list secrets) (oneof_list [ `Owner_shell; `Agent; `Mcp; `Widget; `Guest; `Leftover ]))
        (fun (secret, caller) ->
          let path = List.fold_left Filename.concat home [ Shell_reach.Secret.path secret; "key" ] in
          let elsewhere = List.fold_left Filename.concat (Option.value ~default:home (Sys.getenv_opt "HOME")) [ Shell_reach.Secret.path secret; "teaide-gate-absent" ] in
          let hosts = reader (fun _ -> Integration.Touch.Ssh_hosts) and other = reader (fun _ -> Integration.Touch.Contents [ elsewhere ]) in
          let arguments = `Assoc [ ("path", `String path) ] in
          let asked = ref 0 in
          let agent run = Integration.Hub.guarded { ground; ask = (fun _ -> incr asked; Lwt.return Integration.Touch.Declined) } run in
          let owner_only answer =
            match answer with
            | Error error -> (
                match Integration.Hub.problem ~integration:"machines" ~tool:"ssh_hosts" (`Client (Integration.Client.Tool_failed { text = ""; error })) with
                | Protocol.Owner_only -> true
                | _ -> false)
            | Ok _ -> false
          in
          let answers =
            Lwt_main.run
              (match caller with
              | `Owner_shell ->
                  Lwt.both (Integration.Hub.owners_own (fun () -> Integration.Hub.gated ~project hosts arguments)) (Integration.Hub.owners_own (fun () -> Integration.Hub.gated ~project other arguments))
              | `Agent ->
                  Lwt.both (agent (fun () -> Integration.Hub.gated ~project hosts arguments))
                    (Lwt.map (fun answer -> if leaked answer then answer else Error `Null) (agent (fun () -> Integration.Hub.gated ~project (reader (fun _ -> Integration.Touch.Contents [ path ])) arguments)))
              | `Mcp | `Widget | `Guest -> Lwt.both (Integration.Hub.gated ~project hosts arguments) (Integration.Hub.gated ~project other arguments)
              | `Leftover ->
                  let later, start = Lwt.wait () in
                  let left run = Lwt.bind (Integration.Hub.owners_own (fun () -> Lwt.return (Lwt.bind later run))) (fun left -> Lwt.wakeup_later start (); left) in
                  Lwt.both (left (fun () -> Integration.Hub.gated ~project hosts arguments)) (Integration.Hub.gated ~project other arguments))
          in
          match (caller, !asked, answers) with
          | `Owner_shell, 0, (hosts, Error _) when leaked hosts -> true
          | `Agent, 2, (hosts, Error _) when not (leaked hosts) -> true
          | (`Mcp | `Widget | `Guest | `Leftover), 0, (hosts, Error _) when owner_only hosts -> true
          | _, asked, (hosts, _) -> Test.fail_reportf "asked %d times, the hosts answered %s" asked (Result.fold ~ok:Yojson.Safe.to_string ~error:Yojson.Safe.to_string hosts));
      Test.make ~name:"with no guard, a read of a secret place is refused before the tool runs" ~count:(Pbt.count 50) (Gen.oneof_list secrets)
        (fun secret ->
          let path = List.fold_left Filename.concat (Option.value ~default:home (Sys.getenv_opt "HOME")) [ Shell_reach.Secret.path secret; "teaide-gate-absent" ] in
          match Lwt_main.run (Integration.Hub.gated ~project (reader (fun _ -> Integration.Touch.Contents [ path ])) (`Assoc [ ("path", `String path) ])) with
          | Error _ -> true
          | Ok answer -> Test.fail_reportf "answered %s" (Yojson.Safe.to_string answer));
    ]
