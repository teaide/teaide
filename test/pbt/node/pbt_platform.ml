open QCheck2

let platform = Gen.oneof_list Node.Platform.all
let hex = Gen.string_size ~gen:(Gen.oneof_list (List.init 16 (fun digit -> "0123456789abcdef".[digit]))) (Gen.pure 64)
let word = Gen.string_size ~gen:(Gen.oneof_list [ 'a'; 'z'; 'A'; 'Z'; '0'; '9'; '_'; '-'; '.' ]) (Gen.int_range 1 12)
let pad = Gen.oneof_list [ ""; " "; "\t"; "\n"; " \n" ]

let uname (platform : Node.Platform.t) =
  match String.split_on_char ' ' (Node.Platform.said platform) with [ os; machine ] -> (os, machine) | _ -> ("", "")

let version = Gen.map3 (Printf.sprintf "%d.%d.%d") (Gen.int_range 0 9) (Gen.int_range 0 99) (Gen.int_range 0 99)

let sums_line (name, digest, mode) = Printf.sprintf "%s %s%s" digest mode name

let tarball ~root ~folder ~files =
  let tree = Filename.concat root "tree" in
  List.iter
    (fun (path, text) ->
      let target = List.fold_left Filename.concat tree [ folder; path ] in
      ignore (Sys.command ("mkdir -p " ^ Filename.quote (Filename.dirname target)));
      Out_channel.with_open_bin target (fun channel -> output_string channel text))
    files;
  let archive = Filename.concat root "release.tar.gz" in
  ignore (Sys.command (Printf.sprintf "COPYFILE_DISABLE=1 tar -c -z -f %s -C %s %s" (Filename.quote archive) (Filename.quote tree) (Filename.quote folder)));
  archive

let installed ~home ~published ~digest archive =
  let script = Node.Bundle.release_script ~home ~work:(home ^ "/versions/.release-pbt") ~published ~digest Piped in
  let channel = Unix.open_process_args_in "/bin/sh" [| "/bin/sh"; "-c"; Printf.sprintf "sh -c %s < %s" (Filename.quote script) (Filename.quote archive) |] in
  let out = In_channel.input_all channel in
  ignore (Unix.close_process_in channel);
  Node.Bundle.outcome out

let () =
  Pbt.run
    [
      Test.make ~name:"uname's words, with the space around them, read back as the platform they name" ~count:(Pbt.count 200)
        Gen.(pair platform (quad pad pad pad pad))
        (fun (platform, (a, b, c, d)) ->
          let os, machine = uname platform in
          Result.equal ~ok:Node.Platform.equal ~error:( = ) (Node.Platform.of_uname ~os:(a ^ os ^ b) ~machine:(c ^ machine ^ d)) (Ok platform));
      Test.make ~name:"a system or a processor of no build is refused by name, as uname said it" ~count:(Pbt.count 200)
        Gen.(pair platform word)
        (fun (platform, other) ->
          let os, machine = uname platform in
          let known = List.concat_map (fun platform -> let os, machine = uname platform in [ os; machine ]) Node.Platform.all in
          List.mem other known
          || (Node.Platform.of_uname ~os:other ~machine = Error (`Platform (Unknown_os other))
             && Node.Platform.of_uname ~os ~machine:other = Error (`Platform (Unknown_machine other))));
      Test.make ~name:"each platform has its own bundle name, the lowercase os and the processor" ~count:1 Gen.unit (fun () ->
          let names = List.map Node.Platform.to_string Node.Platform.all in
          List.length (List.sort_uniq String.compare names) = List.length names
          && List.for_all (fun name -> String.equal name (String.lowercase_ascii name)) names
          && List.mem "linux-x86_64" names && List.mem "linux-aarch64" names && List.mem "darwin-arm64" names);
      Test.make ~name:"uname as Linux and macOS print it" ~count:1 Gen.unit (fun () ->
          Node.Platform.of_uname ~os:"Linux\n" ~machine:"x86_64\n" = Ok { os = Linux; machine = X86_64 }
          && Node.Platform.of_uname ~os:"Linux" ~machine:"aarch64" = Ok { os = Linux; machine = Aarch64 }
          && Node.Platform.of_uname ~os:"Darwin" ~machine:"arm64" = Ok { os = Darwin; machine = Arm64 }
          && Node.Platform.of_uname ~os:"FreeBSD" ~machine:"amd64" = Error (`Platform (Unknown_os "FreeBSD"))
          && Node.Platform.of_uname ~os:"Linux" ~machine:"riscv64" = Error (`Platform (Unknown_machine "riscv64")));
      Test.make ~name:"a Linux platform's tarball is named from the version and the release's processor; macOS has none" ~count:(Pbt.count 200)
        Gen.(pair platform version)
        (fun (platform, version) ->
          match (platform, Node.Published.of_platform ~version platform) with
          | { os = Darwin; _ }, None -> true
          | { os = Linux; machine }, Some published ->
              let arch = match machine with X86_64 -> "amd64" | Aarch64 | Arm64 -> "arm64" in
              String.equal published.folder (Printf.sprintf "teaide-%s-linux-%s" version arch)
              && String.equal published.name (published.folder ^ ".tar.gz")
              && String.equal published.url (Release.download version ^ "/" ^ published.name)
              && String.equal published.sums (Release.download version ^ "/SHA256SUMS")
          | _ -> false);
      Test.make ~name:"TEAIDE_DOWNLOAD_BASE moves where the tarball and its SHA256SUMS are" ~count:(Pbt.count 50)
        Gen.(pair version word)
        (fun (version, folder) ->
          let base = "http://127.0.0.1:8000/" ^ folder in
          Unix.putenv "TEAIDE_DOWNLOAD_BASE" base;
          let published = Node.Published.of_platform ~version { os = Linux; machine = X86_64 } in
          Unix.putenv "TEAIDE_DOWNLOAD_BASE" "";
          Option.fold ~none:false
            ~some:(fun (published : Node.Published.t) ->
              String.equal published.url (base ^ "/" ^ published.name) && String.equal published.sums (base ^ "/SHA256SUMS"))
            published);
      Test.make ~name:"SHA256SUMS gives the tarball's digest whatever else it lists, and none when it is not listed" ~count:(Pbt.count 300)
        Gen.(triple version (list_size (int_range 0 8) (triple word hex (oneof_list [ " "; "*" ]))) (pair hex (pair (oneof_list [ " "; "*" ]) (int_range 0 8))))
        (fun (version, others, (digest, (mode, at))) ->
          let published = Option.get (Node.Published.of_platform ~version { os = Linux; machine = Aarch64 }) in
          let others = List.filter (fun (name, _, _) -> not (String.equal name published.name)) others in
          let listed = List.filteri (fun index _ -> index < at) others @ [ (published.name, digest, mode) ] @ List.filteri (fun index _ -> index >= at) others in
          let text lines = String.concat "\n" (List.map sums_line lines) ^ "\n" in
          Node.Published.digest published (text listed) = Some digest && Node.Published.digest published (text others) = None);
      Test.make ~name:"a probe reads the platform, the version and the manifest past a login banner" ~count:(Pbt.count 200)
        Gen.(quad platform (list_size (int_range 0 3) word) (option version) (list_size (int_range 0 4) (pair hex word)))
        (fun (platform, banner, version, manifest) ->
          let os, machine = uname platform in
          let manifest = String.concat "" (List.map (fun (digest, path) -> Printf.sprintf "%s  www/%s\n" digest path) manifest) in
          let out = String.concat "\n" (banner @ [ os; machine; "---teaide---"; Option.value ~default:"" version; "---teaide---" ]) ^ "\n" ^ manifest in
          match Node.Bundle.probed out with
          | Some probed ->
              Result.equal ~ok:Node.Platform.equal ~error:( = ) probed.platform (Ok platform)
              && probed.version = version
              && probed.manifest = (match manifest with "" -> None | text -> Some text)
          | None -> false);
      Test.make ~name:"a release's tarball installs as a build whose manifest names it, and one that does not match its digest does not"
        ~count:(Pbt.count 5)
        Gen.(pair version (list_size (int_range 1 4) (pair word Pbt.utf8)))
        (fun (version, pages) ->
          let root = Pbt.temp_dir "teaide-release-" in
          let published = Option.get (Node.Published.of_platform ~version { os = Linux; machine = X86_64 }) in
          let files = [ ("bin/teaide", "core"); ("bin/teaide-mcp", "mcp"); ("VERSION", version ^ "\n"); ("packs/home/Home.elm", "module Home") ] @ List.map (fun (name, text) -> ("www/p" ^ name, text)) pages in
          let archive = tarball ~root ~folder:published.folder ~files in
          let digest = Digestif.SHA256.(to_hex (digest_string (In_channel.with_open_bin archive In_channel.input_all))) in
          let home = Filename.concat root "home" in
          let wrong = String.map (function '0' -> '1' | _ -> '0') digest in
          let refused = installed ~home ~published ~digest:wrong archive in
          let said = installed ~home ~published ~digest archive in
          let current = Filename.concat home "current" in
          let manifest = In_channel.with_open_bin (Filename.concat current "MANIFEST") In_channel.input_all in
          let listed = List.sort_uniq String.compare ("bin/teaide" :: "bin/teaide-mcp" :: List.map (fun (name, _) -> "www/p" ^ name) pages) in
          refused = Some Mismatched && said = Some Installed
          && String.equal (Unix.readlink current) ("versions/" ^ Node.Bundle.build_of_manifest manifest)
          && List.map (fun line -> String.sub line 66 (String.length line - 66)) (List.filter (fun line -> String.length line > 66) (String.split_on_char '\n' manifest)) = listed
          && String.equal (In_channel.with_open_bin (Filename.concat current "VERSION") In_channel.input_all) (version ^ "\n")
          && (Unix.stat (List.fold_left Filename.concat current [ "bin"; "teaide" ])).st_perm land 0o111 <> 0);
    ]
