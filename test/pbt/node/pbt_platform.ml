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
  let script = Node.Bundle.release_script ~home ~work:(home ^ "/versions/.release-pbt") ~published ~digest (Piped { from = 0; whole = (Unix.stat archive).st_size }) in
  let channel = Unix.open_process_args_in "/bin/sh" [| "/bin/sh"; "-c"; Printf.sprintf "sh -c %s < %s" (Filename.quote script) (Filename.quote archive) |] in
  let out = In_channel.input_all channel in
  ignore (Unix.close_process_in channel);
  Node.Bundle.outcome out

(** A download of a release that breaks: how much an earlier try left, in percent, and after how much each piece breaks. *)
type broken = { left : int; piece : int }

let resumed =
  Test.make ~name:"a download that breaks goes on from where it was, also after an earlier try was lost, and takes each byte once" ~count:(Pbt.count 12)
    ~print:(fun { left; piece } -> Printf.sprintf "%d%% left, breaks each %d%%" left piece)
    Gen.(map2 (fun left piece -> { left; piece }) (int_range 0 100) (int_range 40 100))
    (fun { left; piece } ->
      let root = Pbt.temp_dir "teaide-pbt-resumed" in
      let folder = "teaide-1.0.0-linux-amd64" in
      let noise = String.init 40_000 (fun at -> Char.chr (Hashtbl.hash (at, "noise") land 0xff)) in
      let archive = tarball ~root ~folder ~files:[ ("bin/teaide", noise); ("bin/teaide-mcp", "mcp"); ("www/index.html", "page"); ("VERSION", "1.0.0") ] in
      let whole = In_channel.with_open_bin archive In_channel.input_all in
      let digest = Digestif.SHA256.(to_hex (digest_string whole)) and size = String.length whole in
      let home = Filename.concat root "home" and bin = Filename.concat root "bin" and sent = Filename.concat root "sent" in
      let old = Filename.concat home "versions/.release-old" in
      ignore (Sys.command (Printf.sprintf "mkdir -p %s %s" (Filename.quote old) (Filename.quote bin)));
      let write path text = Out_channel.with_open_bin path (fun channel -> output_string channel text) in
      let kept = size * left / 100 in
      write (Filename.concat old "release.tar.gz") (String.sub whole 0 kept);
      write (Filename.concat old "digest") (digest ^ "\n");
      write (Filename.concat old "pid") "none\n";
      write (Filename.concat bin "curl")
        (Printf.sprintf
           "#!/bin/sh\nwhile [ \"$1\" != -o ]; do shift; done\nhad=$(wc -c < \"$2\" 2>/dev/null || echo 0)\ntail -c +$((had + 1)) %s | head -c %d >> \"$2\"\nnow=$(wc -c < \"$2\")\necho $((now - had)) >> %s\n[ $now -eq %d ] || exit 18\n"
           (Filename.quote archive) (max 1 (size * piece / 100)) (Filename.quote sent) size);
      Unix.chmod (Filename.concat bin "curl") 0o755;
      write sent "";
      let published = Option.get (Node.Published.of_platform ~version:"1.0.0" { os = Linux; machine = X86_64 }) in
      let script = Node.Bundle.release_script ~home ~work:(home ^ "/versions/.release-new") ~published ~digest Fetched in
      let channel = Unix.open_process_args_in "/bin/sh" [| "/bin/sh"; "-c"; Printf.sprintf "PATH=%s:$PATH sh -c %s 2>&1" (Filename.quote bin) (Filename.quote script) |] in
      let out = In_channel.input_all channel in
      ignore (Unix.close_process_in channel);
      let taken = List.fold_left (fun sum line -> sum + Option.value ~default:0 (int_of_string_opt (String.trim line))) 0 (String.split_on_char '\n' (In_channel.with_open_bin sent In_channel.input_all)) in
      let over = List.filter (String.starts_with ~prefix:".release-") (Array.to_list (Sys.readdir (Filename.concat home "versions"))) in
      (Node.Bundle.outcome out = Some Installed && taken = size - kept && over = [])
      || Test.fail_reportf "%s; took %d of %d with %d kept; left over: %s" out taken size kept (String.concat ", " over))

(** A release the host cannot download whole, so the rest comes over ssh, which breaks too: how much the host got by
    itself and after how much each piece breaks, in percent. *)
type handed = { alone : int; over_ssh : int }

let handed_over =
  Test.make ~name:"what the host downloaded is kept when the rest comes over a breaking ssh, and each byte is sent once" ~count:(Pbt.count 15)
    ~print:(fun { alone; over_ssh } -> Printf.sprintf "%d%% alone, then ssh breaks each %d%%" alone over_ssh)
    Gen.(map2 (fun alone over_ssh -> { alone; over_ssh }) (int_range 0 100) (int_range 20 100))
    (fun { alone; over_ssh } ->
      let root = Pbt.temp_dir "teaide-pbt-handed" in
      let folder = "teaide-1.0.0-linux-amd64" in
      let noise = String.init 40_000 (fun at -> Char.chr (Hashtbl.hash (at, "noise") land 0xff)) in
      let archive = tarball ~root ~folder ~files:[ ("bin/teaide", noise); ("bin/teaide-mcp", "mcp"); ("www/index.html", "page"); ("VERSION", "1.0.0") ] in
      let whole = (Unix.stat archive).st_size and digest = Digestif.SHA256.(to_hex (digest_string (In_channel.with_open_bin archive In_channel.input_all))) in
      let home = Filename.concat root "home" and bin = Filename.concat root "bin" in
      let got = whole * alone / 100 in
      Unix.mkdir bin 0o755;
      Out_channel.with_open_gen [ Open_wronly; Open_creat ] 0o755 (Filename.concat bin "curl") (fun channel ->
          Printf.fprintf channel "#!/bin/sh\nwhile [ \"$1\" != -o ]; do shift; done\n%s > \"$2\"\nexit 28\n"
            (match got with 0 -> ":" | _ -> Printf.sprintf "head -c %d %s" got (Filename.quote archive)));
      Out_channel.with_open_gen [ Open_wronly; Open_creat ] 0o755 (Filename.concat bin "sleep") (fun channel -> output_string channel "#!/bin/sh\n");
      let published = Option.get (Node.Published.of_platform ~version:"1.0.0" { os = Linux; machine = X86_64 }) in
      let ran ?(feed = ":") script =
        let channel = Unix.open_process_args_in "/bin/sh" [| "/bin/sh"; "-c"; Printf.sprintf "%s | PATH=%s:$PATH sh -c %s 2>&1" feed (Filename.quote bin) (Filename.quote script) |] in
        let out = In_channel.input_all channel in
        ignore (Unix.close_process_in channel);
        out
      in
      let script = Node.Bundle.release_script ~home ~work:(home ^ "/versions/.release-pbt") ~published ~digest in
      let rec sent tries total =
        let from = int_of_string (String.trim (ran (Node.Bundle.arrived_script ~home ~digest))) in
        let piece = min (whole - from) (max 1 (whole * over_ssh / 100)) in
        let out = ran ~feed:(Printf.sprintf "tail -c +%d %s | head -c %d" (from + 1) (Filename.quote archive) piece) (script (Piped { from; whole })) in
        match Node.Bundle.outcome out with
        | Some Installed -> total + piece
        | Some Unfetched when tries > 0 -> sent (tries - 1) (total + piece)
        | Some (Unfetched | Mismatched) | None -> Test.fail_reportf "not installed: %s" out
      in
      let alone_out = ran (script Fetched) in
      let total = match Node.Bundle.outcome alone_out with Some Installed -> 0 | Some Unfetched -> sent 8 0 | Some Mismatched | None -> Test.fail_reportf "the download said %s" alone_out in
      let over = List.filter (String.starts_with ~prefix:".release-") (Array.to_list (Sys.readdir (Filename.concat home "versions"))) in
      (total = whole - got && over = []) || Test.fail_reportf "sent %d of %d with %d there; left over: %s" total whole got (String.concat ", " over))

let () =
  Pbt.run
    [
      resumed;
      handed_over;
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
          let heard = Node.Published.heard published (Status.of_named Success) in
          heard (text listed) = Out digest && (others = [] || heard (text others) = Not_out));
      Test.make ~name:"a release is called not out only when the site says there is none; any other failure stays a failure" ~count:(Pbt.count 300)
        Gen.(triple version (int_range 300 599) Pbt.utf8)
        (fun (version, code, page) ->
          let published = Option.get (Node.Published.of_platform ~version { os = Linux; machine = X86_64 }) in
          match (code, Node.Published.heard published (Status.of_code code) page, Node.Published.heard published (Status.of_named Success) ("<html>" ^ page)) with
          | (404 | 410), Not_out, Unclear _ -> true
          | (404 | 410), _, _ -> false
          | _, Unclear why, Unclear _ -> String.equal why (Printf.sprintf "HTTP %d" code)
          | _ -> false);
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
