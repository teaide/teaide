(* The shell's reading of the start field with no project open (shell/src/Asked.elm), interpreted by teagent: the same
   Elm the shell compiles decides whether what was typed, bare or inside English or Russian words, is a recent project
   after @, a folder path, a git URL, an SSH target or the name left once verbs and fillers are dropped. *)
open QCheck2

let source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all

let harness =
  String.concat "\n"
    [
      "module Harness exposing (classify, sheet)";
      "";
      "import Asked exposing (..)";
      "";
      "";
      "classify : String -> ( String, String )";
      "classify text =";
      "    case read text of";
      "        Mention name ->";
      "            ( \"mention\", name )";
      "";
      "        FolderPath path ->";
      "            ( \"folder\", path )";
      "";
      "        GitUrl url ->";
      "            ( \"url\", url )";
      "";
      "        SshTarget target ->";
      "            ( \"ssh\", target )";
      "";
      "        Words wish words ->";
      "            ( \"words:\" ++ (case wish of";
      "                ToOpen -> \"open\"";
      "                ToClone -> \"clone\"";
      "                ToConnect -> \"connect\"";
      "                Unsaid -> \"unsaid\"), words )";
      "";
      "";
      "sheet : String -> ( String, String )";
      "sheet text =";
      "    case connecting [ \"devbox\", \"work-container\", \"pi\" ] text of";
      "        Just host ->";
      "            ( \"sheet\", host )";
      "";
      "        Nothing ->";
      "            ( \"none\", \"\" )";
      "";
    ]

let classify, sheet =
  let entry name = { Value.module_name = "Harness"; name } in
  match Lang.compile_modules Lang.Calls.pure [ ("Asked", source); ("Harness", harness) ] ~entries:[ entry "classify"; entry "sheet" ] with
  | Error report -> failwith report
  | Ok modules ->
      let program = Interp.load ~budget:(Each 2_000_000) modules in
      let made name =
      match Interp.lookup program (entry name) with
      | Ok (V_closure closure) -> (
          fun text ->
            match Result.map Wire.json (Interp.apply program closure (Value.V_string text)) with
            | Ok (`List [ `String kind; `String said ]) | Ok (`Assoc [ (_, `String kind); (_, `String said) ]) -> (kind, said)
            | Ok other -> failwith ("Harness answered " ^ Yojson.Safe.to_string other)
            | Error _ -> failwith "Harness stopped")
      | _ -> failwith "Harness is not a function"
      in
      (made "classify", made "sheet")

let word = Gen.(string_size ~gen:(oneof [ char_range 'a' 'z'; char_range '0' '9'; oneof_list [ '-'; '_'; '.' ] ]) (int_range 1 12))
let segment = Gen.map (fun text -> if String.ends_with ~suffix:".git" text then text ^ "x" else text) word
let spaces = Gen.(string_size ~gen:(oneof_list [ ' '; '\t' ]) (int_range 0 3))
let padded text = Gen.map2 (fun before after -> before ^ text ^ after) spaces spaces

let path =
  Gen.(
    map2
      (fun start parts -> start ^ String.concat "/" parts)
      (oneof_list [ "/"; "~/"; "./"; "../"; "~" ])
      (list_size (int_range 0 4) (oneof [ segment; map (fun (a, b) -> a ^ " " ^ b) (pair segment segment) ])))

let url =
  Gen.(
    oneof
      [
        map3 (fun scheme host (owner, name) -> scheme ^ host ^ "/" ^ owner ^ "/" ^ name) (oneof_list [ "https://"; "http://"; "ssh://"; "git://"; "file://" ]) segment (pair segment segment);
        map3 (fun host owner name -> "git@" ^ host ^ ":" ^ owner ^ "/" ^ name ^ ".git") segment segment segment;
        map (fun parts -> String.concat "/" parts ^ ".git") (list_size (int_range 1 3) segment);
      ])

let ssh = Gen.(map3 (fun user host port -> user ^ "@" ^ host ^ port) segment segment (oneof [ return ""; map (fun n -> ":" ^ string_of_int n) (int_range 1 65535) ]))

let name = Gen.(map (fun text -> "z" ^ text) (string_size ~gen:(oneof [ char_range 'a' 'z'; char_range '0' '9' ]) (int_range 1 10)))
let words = Gen.(map (String.concat " ") (list_size (int_range 1 5) name))
let plain = Gen.(string_size ~gen:(oneof [ char_range 'a' 'z'; char_range '0' '9'; oneof_list [ '-'; '_' ] ]) (int_range 1 10))
let fillers = [ "проект"; "папку"; "пожалуйста"; "мой"; "the"; "project"; "please"; "my"; "folder"; "Проект"; "Please" ]

let verbs =
  [
    ("open", [ "открой"; "Открой"; "открыть"; "откройте"; "open"; "Open"; "покажи" ]);
    ("clone", [ "склонируй"; "Склонируй"; "клонировать"; "clone"; "Clone" ]);
    ("connect", [ "подключись"; "Подключись"; "connect"; "ssh"; "Connect" ]);
  ]

let word = Gen.(oneof [ oneof_list fillers; oneof_list (List.concat_map snd verbs); name ])
let surrounding = Gen.list_size (Gen.int_range 0 3) word
let leading = Gen.(map2 List.cons word surrounding)
let inside thing = Gen.(map3 (fun before thing after -> (thing, String.concat " " (before @ [ thing ] @ after))) leading thing surrounding)
let embedded_path = Gen.(map2 (fun start parts -> start ^ String.concat "/" parts) (oneof_list [ "/"; "~/"; "./"; "../" ]) (list_size (int_range 1 4) plain))

let embedded_url =
  Gen.(
    oneof
      [
        map3 (fun scheme host (owner, name) -> scheme ^ host ^ "/" ^ owner ^ "/" ^ name) (oneof_list [ "https://"; "ssh://"; "file:///" ]) plain (pair plain plain);
        map3 (fun host owner name -> "git@" ^ host ^ ":" ^ owner ^ "/" ^ name ^ ".git") plain plain plain;
      ])

let checked name gen print check = Test.make ~name ~count:(Pbt.count 300) ~print gen check

let () =
  Pbt.run
    [
      checked "a folder path, with spaces around it or inside, is read as a folder path, trimmed" (Gen.bind path (fun p -> Gen.map (fun shown -> (p, shown)) (padded p)))
        (fun (p, shown) -> Printf.sprintf "%S typed as %S" p shown)
        (fun (p, shown) -> classify shown = ("folder", String.trim p));
      checked "a git URL (https, http, ssh, git, file, git@host:owner/name.git, anything ending in .git) is read as one to clone" (Gen.bind url (fun u -> Gen.map (fun shown -> (u, shown)) (padded u)))
        (fun (u, shown) -> Printf.sprintf "%S typed as %S" u shown)
        (fun (u, shown) -> classify shown = ("url", u));
      checked "user@host and user@host:port, with no space, are read as an SSH target" ssh (Printf.sprintf "%S") (fun target -> classify target = ("ssh", target));
      checked "@ then a name is a recent project by that name, the name trimmed" Gen.(pair segment spaces)
        (fun (name, gap) -> Printf.sprintf "@%s%s" gap name)
        (fun (name, gap) -> classify ("@" ^ gap ^ name) = ("mention", name));
      checked "words that hold no path, URL or @ are a name to match, never a path, a URL or a host" words (Printf.sprintf "%S") (fun text ->
          classify text = ("words:unsaid", String.trim text));
      checked "a path anywhere among English or Russian words is the folder to open, the words dropped" (inside embedded_path)
        (fun (_, text) -> Printf.sprintf "%S" text)
        (fun (p, text) -> classify text = ("folder", p));
      checked "a quoted path with spaces among words is read whole" Gen.(pair (map2 (fun a b -> a ^ " " ^ b) embedded_path plain) (oneof_list [ ("\"", "\""); ("'", "'"); ("«", "»") ]))
        (fun (p, _) -> Printf.sprintf "%S" p)
        (fun (p, (left, right)) -> classify ("открой проект " ^ left ^ p ^ right ^ " пожалуйста") = ("folder", p));
      checked "a git URL anywhere among words, as after склонируй or clone, is the repository to clone" (inside embedded_url)
        (fun (_, text) -> Printf.sprintf "%S" text)
        (fun (u, text) -> classify text = ("url", u));
      checked "github.com/owner/name among words is that repository over https" (inside Gen.(map2 (fun owner name -> "github.com/" ^ owner ^ "/" ^ name) plain plain))
        (fun (_, text) -> Printf.sprintf "%S" text)
        (fun (u, text) -> classify text = ("url", "https://" ^ u));
      checked "user@host anywhere among words, as after подключись к or connect to, is the host to connect to" (inside Gen.(map2 (fun user host -> user ^ "@" ^ host) plain plain))
        (fun (_, text) -> Printf.sprintf "%S" text)
        (fun (target, text) -> classify text = ("ssh", target));
      checked "verbs and fillers in either language drop out, the verb names the wish, and the name is what is left" Gen.(triple (oneof_list verbs) (list_size (int_range 0 3) (oneof_list fillers)) name)
        (fun ((_, forms), around, named) -> Printf.sprintf "%s %s %s" (List.hd forms) (String.concat " " around) named)
        (fun ((wish, forms), around, named) -> List.for_all (fun verb -> classify (String.concat " " ((verb :: around) @ [ named ])) = ("words:" ^ wish, named)) forms);
      checked "a verb still being typed before the name drops out too" name (Printf.sprintf "%S") (fun named ->
          classify ("откр " ^ named) = ("words:open", named) && classify ("ope " ^ named) = ("words:unsaid", named));
      checked "reading ignores the spaces around what was typed, and reads the same text the same way twice" Gen.(pair (oneof [ path; url; ssh; words ]) spaces)
        (fun (text, gap) -> Printf.sprintf "%S with %S around" text gap)
        (fun (text, gap) -> classify (gap ^ text ^ gap) = classify text && classify text = classify text);
      checked "connect ssh, with fillers in either language and no host named, opens the SSH sheet with an empty Host field"
        Gen.(pair (list_size (int_range 1 3) (oneof_list (List.assoc "connect" verbs))) (list_size (int_range 0 2) (oneof_list fillers)))
        (fun (said, around) -> String.concat " " (said @ around))
        (fun (said, around) -> sheet (String.concat " " (said @ around)) = ("sheet", ""));
      checked "an address among the words, or alone, opens the SSH sheet with it in the Host field" (inside Gen.(map2 (fun user host -> user ^ "@" ^ host) plain plain))
        (fun (_, text) -> Printf.sprintf "%S" text)
        (fun (target, text) -> sheet text = ("sheet", target) && sheet target = ("sheet", target));
      checked "a connect verb and a host of the person's ssh config opens the sheet on that host; any other name is not for the sheet"
        Gen.(triple (oneof_list (List.assoc "connect" verbs)) (oneof_list [ "devbox"; "work-container"; "pi" ]) name)
        (fun (verb, known, other) -> Printf.sprintf "%s %s / %s %s" verb known verb other)
        (fun (verb, known, other) -> sheet (verb ^ " " ^ known) = ("sheet", known) && sheet (verb ^ " to " ^ other) = ("none", ""));
      checked "words that ask to open or clone, or ask for nothing, never open the SSH sheet"
        Gen.(pair (oneof_list (List.assoc "open" verbs @ List.assoc "clone" verbs)) (oneof [ name; oneof_list [ "devbox"; "pi" ] ]))
        (fun (verb, named) -> verb ^ " " ^ named)
        (fun (verb, named) -> sheet (verb ^ " " ^ named) = ("none", "") && sheet named = ("none", ""));
      checked "a path that ends in .git is a repository to clone, not a folder to open" Gen.(list_size (int_range 1 3) segment)
        (fun parts -> String.concat "/" parts)
        (fun parts ->
          let text = "/" ^ String.concat "/" parts ^ ".git" in
          classify text = ("url", text));
    ]
