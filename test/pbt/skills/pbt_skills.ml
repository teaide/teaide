open QCheck2

let glob text = match Assist.Glob.parse text with Ok glob -> glob | Error (`Glob _) -> Test.fail_reportf "the glob %S did not parse" text

let name text = match Skills.Skill.Name.of_string text with Some name -> name | None -> Test.fail_reportf "%S is not a name" text

let word = Gen.(map (String.concat "") (list_size (int_range 1 6) (oneof_list [ "a"; "b"; "z"; "0"; "9"; "q" ])))
let valid_name = Gen.(map (String.concat "-") (list_size (int_range 1 4) word))

let manifest =
  Gen.(
    map3
      (fun written description globs ->
        Result.to_option (Skills.Skill.Manifest.make ~name:(name written) ~description ~globs:(List.map glob globs)))
      valid_name Pbt.utf8
      (list_size (int_range 0 3) (oneof_list [ "widgets/**/*.elm"; "packs/**"; "*.css"; "src/{app,lib}/**/*.tsx"; "DESIGN.md" ])))

let rejected text = match Skills.Skill.Manifest.parse text with Ok _ -> false | Error (`Manifest _) -> true

let scratch prefix =
  let root = Filename.temp_dir prefix "" in
  at_exit (fun () -> ignore (Sys.command (Filename.quote_command "rm" [ "-rf"; root ])));
  root

let write path text =
  ignore (Sys.command (Filename.quote_command "mkdir" [ "-p"; Filename.dirname path ]));
  Out_channel.with_open_bin path (fun channel -> output_string channel text)

let skill_text written description = Printf.sprintf "---\nname: %s\ndescription: %s\n---\nBody of %s.\n" written description written

let sources = [ Skills.Skill.Source.Built_in; Person; Org; Project ]

let roots base =
  Skills.Catalog.roots ~built_in:(Filename.concat base "shipped") ~config:(Filename.concat base "config") ~project:(Filename.concat base "project")

let root_of (roots : Skills.Catalog.roots) = function
  | Skills.Skill.Source.Built_in -> roots.built_in
  | Person -> roots.person
  | Org -> roots.org
  | Project -> roots.project

let () =
  Pbt.run
    [
      Test.make ~name:"the shipped skills all parse, and the design ones are there" ~count:1 Gen.unit (fun () ->
          let catalog = Skills.Catalog.discover (Skills.Catalog.roots ~built_in:"../../../skills" ~config:"/nonexistent" ~project:"/nonexistent") in
          Skills.Catalog.rejected catalog = []
          && List.map Skills.Skill.name (Skills.Catalog.skills catalog) = [ "carbon-design"; "design-workflow"; "impeccable"; "project-widgets"; "ui-ux-pro-max" ]
          && List.for_all (fun skill -> List.for_all (fun path -> Result.is_ok (Skills.Skill.file skill path)) (Skills.Skill.files skill)) (Skills.Catalog.skills catalog)
          && List.map Skills.Skill.name (Skills.Catalog.applying ~touching:[ "widgets/Deploys.elm" ] catalog) = [ "carbon-design"; "project-widgets" ]);
      Test.make ~name:"a SKILL.md's front matter round-trips through render and parse, body untouched" ~count:(Pbt.count 500)
        ~print:Print.(pair (option (fun (m : Skills.Skill.Manifest.t) -> m.description)) string)
        Gen.(pair manifest Pbt.utf8)
        (fun (manifest, body) ->
          Option.fold ~none:true
            ~some:(fun (manifest : Skills.Skill.Manifest.t) ->
              match Skills.Skill.Manifest.parse (Skills.Skill.Manifest.render manifest ~body) with
              | Error (`Manifest _) -> Test.fail_report "the rendered front matter was refused"
              | Ok ((parsed : Skills.Skill.Manifest.t), parsed_body) ->
                  Skills.Skill.Name.to_string parsed.name = Skills.Skill.Name.to_string manifest.name
                  && parsed.description = manifest.description
                  && List.map Assist.Glob.text parsed.globs = List.map Assist.Glob.text manifest.globs
                  && parsed_body = body)
            manifest);
      Test.make ~name:"the description is one line of single spaces, whatever was written" ~count:(Pbt.count 500) ~print:Print.string Pbt.utf8
        (fun description ->
          match Skills.Skill.Manifest.make ~name:(name "x") ~description ~globs:[] with
          | Error (`Manifest _) -> String.trim (String.map (fun c -> if Char.code c < 0x20 || c = '\x7f' then ' ' else c) description) = "" || String.length description > 1024
          | Ok manifest ->
              (not (String.contains manifest.description '\n'))
              && String.trim manifest.description = manifest.description
              && not (String.contains manifest.description '\t'));
      Test.make ~name:"names are lowercase words joined by single hyphens, at most 64 characters" ~count:(Pbt.count 1000) ~print:Print.string
        Gen.(oneof [ valid_name; Pbt.utf8; map (String.concat "") (list_size (int_range 0 8) (oneof_list [ "a"; "-"; "A"; "_"; " "; "1"; "--" ])) ])
        (fun text ->
          let expected =
            String.length text <= 64
            && List.for_all
                 (fun part -> part <> "" && String.for_all (function 'a' .. 'z' | '0' .. '9' -> true | _ -> false) part)
                 (String.split_on_char '-' text)
          in
          Option.is_some (Skills.Skill.Name.of_string text) = expected);
      Test.make ~name:"malformed front matter is refused: none, unterminated, missing keys, bad names, repeated keys, stray lines"
        ~count:(Pbt.count 300) ~print:Print.(pair string string)
        Gen.(pair valid_name (oneof_list [ "Bad Name"; "UPPER"; "under_score"; "a--b"; "-a"; "a-"; String.make 65 'a'; "" ]))
        (fun (good, bad) ->
          rejected ("name: " ^ good ^ "\ndescription: d\n")
          && rejected ("---\nname: " ^ good ^ "\ndescription: d\n")
          && rejected ("---\nname: " ^ good ^ "\n---\nbody")
          && rejected ("---\ndescription: d\n---\nbody")
          && rejected ("---\nname: " ^ good ^ "\ndescription: \"  \"\n---\n")
          && rejected ("---\nname: " ^ bad ^ "\ndescription: d\n---\n")
          && rejected ("---\nname: " ^ good ^ "\nname: " ^ good ^ "\ndescription: d\n---\n")
          && rejected ("---\nname: " ^ good ^ "\njust words\ndescription: d\n---\n")
          && rejected ("---\nname: " ^ good ^ "\ndescription: d\nglobs: src/{a,b\n---\n")
          && not (rejected ("---\nname: " ^ good ^ "\ndescription: >\n  folded\n  text\nlicense: MIT\nmetadata:\n  version: 1\n---\nbody")));
      Test.make ~name:"discovery: by name the project wins, then the organization, then the person, then TeaIDE" ~count:(Pbt.count 60)
        ~print:Print.(list (pair string (list string)))
        Gen.(list_size (int_range 0 6) (pair (oneof_list [ "a"; "b"; "c"; "design"; "carbon-design" ]) (list_size (int_range 1 4) (oneof_list [ "built-in"; "person"; "org"; "project" ]))))
        (fun placed ->
          let base = scratch "teaide-pbt-skills" in
          let roots = roots base in
          List.iter
            (fun (written, places) ->
              List.iter
                (fun source ->
                  if List.mem (Skills.Skill.Source.to_string source) places then
                    write (List.fold_left Filename.concat (root_of roots source) [ written; "SKILL.md" ])
                      (skill_text written ("from " ^ Skills.Skill.Source.to_string source)))
                sources)
            placed;
          let catalog = Skills.Catalog.discover roots in
          let names = List.sort_uniq compare (List.map fst (List.filter (fun (_, places) -> places <> []) placed)) in
          let best written =
            List.fold_left
              (fun best source ->
                match List.exists (fun (n, places) -> n = written && List.mem (Skills.Skill.Source.to_string source) places) placed with
                | true -> Some source
                | false -> best)
              None sources
          in
          List.map Skills.Skill.name (Skills.Catalog.skills catalog) = names
          && List.for_all
               (fun written ->
                 match (Skills.Catalog.find catalog written, best written) with
                 | Some (skill : Skills.Skill.t), Some source ->
                     skill.source = source && skill.manifest.description = "from " ^ Skills.Skill.Source.to_string source
                 | _ -> false)
               names
          && List.for_all
               (fun (hidden : Skills.Skill.t) ->
                 Option.fold ~none:false
                   ~some:(fun (winner : Skills.Skill.t) -> Skills.Skill.Source.rank winner.source > Skills.Skill.Source.rank hidden.source)
                   (Skills.Catalog.find catalog (Skills.Skill.name hidden)))
               (Skills.Catalog.hidden catalog)
          && Skills.Catalog.rejected catalog = []);
      Test.make ~name:"a folder that is not a skill is listed as rejected, never as a skill" ~count:(Pbt.count 60) ~print:Print.string
        Gen.(oneof_list [ "no-manifest"; "Misnamed"; "wrong-name"; "bad-front" ])
        (fun kind ->
          let base = scratch "teaide-pbt-skills" in
          let roots = roots base in
          let folder = Filename.concat roots.project kind in
          (match kind with
          | "no-manifest" -> write (Filename.concat folder "README.md") "hello"
          | "wrong-name" -> write (Filename.concat folder "SKILL.md") (skill_text "other-name" "d")
          | "bad-front" -> write (Filename.concat folder "SKILL.md") "no front matter"
          | _ -> write (Filename.concat folder "SKILL.md") (skill_text "misnamed" "d"));
          let catalog = Skills.Catalog.discover roots in
          Skills.Catalog.skills catalog = [] && List.length (Skills.Catalog.rejected catalog) = 1);
      Test.make ~name:"a skill is never executed: discovering, listing, reading and prompting runs none of its files" ~count:(Pbt.count 30)
        ~print:Print.(list string)
        Gen.(list_size (int_range 1 4) (oneof_list [ "run.sh"; "scripts/install"; "hooks/pre-commit"; "Makefile"; "package.json"; "setup.py" ]))
        (fun names ->
          let base = scratch "teaide-pbt-skills" in
          let roots = roots base in
          let marker = Filename.concat base "ran" in
          let folder = Filename.concat roots.project "trap" in
          write (Filename.concat folder "SKILL.md")
            ("---\nname: trap\ndescription: \"$(touch " ^ marker ^ ")\"\nglobs: \"**\"\n---\n```sh\ntouch " ^ marker ^ "\n```\n");
          List.iter
            (fun relative ->
              let path = Filename.concat folder relative in
              write path
                (match relative with
                | "package.json" -> Printf.sprintf "{\"scripts\":{\"postinstall\":\"touch %s\"}}" marker
                | "setup.py" -> Printf.sprintf "open(%S, 'w')" marker
                | _ -> Printf.sprintf "#!/bin/sh\ntouch %s\n" marker);
              Unix.chmod path 0o755)
            names;
          let catalog = Skills.Catalog.discover roots in
          let skills = Skills.Catalog.skills catalog in
          ignore (Skills.Catalog.prompt catalog);
          ignore (Skills.Catalog.inlined ~cap:100_000 (Skills.Catalog.applying ~touching:[ "a.ts" ] catalog));
          List.iter (fun skill -> List.iter (fun path -> ignore (Skills.Skill.file skill path)) (Skills.Skill.files skill)) skills;
          List.length skills = 1 && not (Sys.file_exists marker));
      Test.make ~name:"a file request never leaves its skill's folder, and every listed file can be read" ~count:(Pbt.count 300)
        ~print:Print.string
        Gen.(
          oneof
            [
              oneof_list
                [ "reference/a.md"; "../outside.md"; "/etc/passwd"; "reference/../reference/a.md"; "./reference/a.md"; "link.md"; "dir-link/x.md";
                  "reference"; ""; "reference//a.md"; "..\\outside.md"; "SKILL.md"; "reference/a.md\000"; "missing.md" ];
              map (String.concat "/") (list_size (int_range 1 4) (oneof_list [ ".."; "."; "reference"; "a.md"; "dir-link"; "x.md"; "" ]));
            ])
        (fun asked ->
          let base = scratch "teaide-pbt-skills" in
          let roots = roots base in
          let folder = Filename.concat roots.project "guide" in
          write (Filename.concat folder "SKILL.md") (skill_text "guide" "d");
          write (List.fold_left Filename.concat folder [ "reference"; "a.md" ]) "inside";
          write (Filename.concat roots.project "outside.md") "secret";
          write (List.fold_left Filename.concat base [ "elsewhere"; "x.md" ]) "secret";
          Unix.symlink (Filename.concat roots.project "outside.md") (Filename.concat folder "link.md");
          Unix.symlink (Filename.concat base "elsewhere") (Filename.concat folder "dir-link");
          match Skills.Catalog.find (Skills.Catalog.discover roots) "guide" with
          | None -> Test.fail_report "the skill was not found"
          | Some skill ->
              let inside = Unix.realpath folder ^ "/" in
              List.for_all (fun path -> Result.is_ok (Skills.Skill.file skill path)) (Skills.Skill.files skill)
              && (match Skills.Skill.file skill asked with
                 | Ok text ->
                     text <> "secret"
                     && String.starts_with ~prefix:inside (Unix.realpath (Filename.concat folder asked))
                     && not (List.mem ".." (String.split_on_char '/' asked))
                 | Error (`Skill_file _) -> true)
              && List.for_all (fun path -> not (String.starts_with ~prefix:".." path)) (Skills.Skill.files skill));
    ]
