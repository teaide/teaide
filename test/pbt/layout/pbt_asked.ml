(* The shell's reading of the start field with no project open (shell/src/Asked.elm), interpreted by teagent: the same
   Elm the shell compiles decides whether what was typed is a recent project after @, a folder path, a git URL, an SSH
   target or words to match. *)
open QCheck2

let source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all

let harness =
  String.concat "\n"
    [
      "module Harness exposing (classify)";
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
      "        Words words ->";
      "            ( \"words\", words )";
      "";
    ]

let classify =
  let entry = { Value.module_name = "Harness"; name = "classify" } in
  match Lang.compile_modules Lang.Calls.pure [ ("Asked", source); ("Harness", harness) ] ~entries:[ entry ] with
  | Error report -> failwith report
  | Ok modules -> (
      let program = Interp.load ~budget:(Each 2_000_000) modules in
      match Interp.lookup program entry with
      | Ok (V_closure closure) -> (
          fun text ->
            match Result.map Wire.json (Interp.apply program closure (Value.V_string text)) with
            | Ok (`List [ `String kind; `String said ]) | Ok (`Assoc [ (_, `String kind); (_, `String said) ]) -> (kind, said)
            | Ok other -> failwith ("Harness.classify answered " ^ Yojson.Safe.to_string other)
            | Error _ -> failwith "Harness.classify stopped")
      | _ -> failwith "Harness.classify is not a function")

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

let words =
  Gen.(
    map
      (fun parts -> String.concat " " parts)
      (list_size (int_range 1 5)
         (map (fun text -> if String.length text > 0 && List.mem text.[0] [ '/'; '~'; '.'; '@' ] then "w" ^ text else text) segment)))
  |> Gen.map (fun text -> if String.ends_with ~suffix:".git" text then text ^ "s" else text)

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
      checked "words that start with no path, URL or @ and hold no @ are words to match, never a path, a URL or a host" words (Printf.sprintf "%S") (fun text ->
          classify text = ("words", String.trim text));
      checked "reading ignores the spaces around what was typed, and reads the same text the same way twice" Gen.(pair (oneof [ path; url; ssh; words ]) spaces)
        (fun (text, gap) -> Printf.sprintf "%S with %S around" text gap)
        (fun (text, gap) -> classify (gap ^ text ^ gap) = classify text && classify text = classify text);
      checked "a path that ends in .git is a repository to clone, not a folder to open" Gen.(list_size (int_range 1 3) segment)
        (fun parts -> String.concat "/" parts)
        (fun parts ->
          let text = "/" ^ String.concat "/" parts ^ ".git" in
          classify text = ("url", text));
    ]
