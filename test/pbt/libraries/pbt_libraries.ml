open QCheck2

let tree =
  lazy
    (let base = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "teaide-pbt-libraries-%d" (Unix.getpid ())) in
     at_exit (fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote base)));
     let file path =
       let full = Filename.concat base path in
       ignore (Sys.command ("mkdir -p " ^ Filename.quote (Filename.dirname full)));
       Out_channel.with_open_bin full (fun channel -> output_string channel path)
     in
     List.iter file
       [
         "home/.npm/_npx/fd6c/node_modules/typescript/lib/lib.dom.d.ts";
         "home/.npm/_cacache/index";
         "home/notes.txt";
         "project/a.ts";
         "project/node_modules/x/index.d.ts";
       ];
     Unix.symlink (Filename.concat base "home/notes.txt") (Filename.concat base "home/.npm/_npx/fd6c/node_modules/escape");
     Unix.symlink (Filename.concat base "home/.npm/_npx") (Filename.concat base "project/npx");
     Unix.putenv "HOME" (Filename.concat base "home");
     Unix.putenv "npm_config_cache" "";
     let base = Unix.realpath base in
     (base, Toolchain.inherited (), Workspace.at (Filename.concat base "project")))

let part =
  Gen.oneof_list
    [
      "home"; ".npm"; "_npx"; "_cacache"; "index"; "fd6c"; "node_modules"; "typescript"; "lib"; "lib.dom.d.ts"; "escape"; "notes.txt"; "project"; "a.ts";
      "x"; "index.d.ts"; "npx"; ".."; ".";
    ]

let held =
  Test.make
    ~name:"a library source the toolchain holds is a real path in the npm cache's npx folder, never a link out of it nor a relative path"
    ~count:(Pbt.count 3000) ~print:Fun.id
    Gen.(map (fun (rooted, path) -> if rooted then "/" ^ path else path) (pair bool (map (String.concat "/") (list_size (int_range 1 8) part))))
    (fun text ->
      let base, toolchain, _ = Lazy.force tree in
      let text = if Filename.is_relative text then text else base ^ text in
      Option.fold ~none:true
        ~some:(fun real -> (not (Filename.is_relative text)) && String.starts_with ~prefix:(Filename.concat base "home/.npm/_npx/") real)
        (Toolchain.holds toolchain text))

let typescript =
  Test.make ~name:"the TypeScript server's lib.dom.d.ts, where a definition jump lands, is held, and the project's own list never offers it"
    ~count:1 Gen.unit (fun () ->
      let base, toolchain, workspace = Lazy.force tree in
      let lib = Filename.concat base "home/.npm/_npx/fd6c/node_modules/typescript/lib/lib.dom.d.ts" in
      Toolchain.holds toolchain lib = Some lib
      && Toolchain.holds toolchain (Filename.concat base "home/notes.txt") = None
      && Toolchain.holds toolchain (Filename.concat base "home/.npm/_npx/fd6c/node_modules/escape") = None
      && List.for_all
           (fun path -> Filename.is_relative path && not (List.mem ".." (String.split_on_char '/' path)))
           (Workspace.list workspace ~query:"" @ Workspace.list workspace ~query:"lib"))

let () = Pbt.run [ held; typescript ]
