type t = { dir : string; log : Log.t; hub : Integration.Hub.t; skills : Skills.Catalog.roots; agents : Agents.t; converse : Converse.t }

let session = Protocol.Session_id "s"

let make ~before =
  let dir = Filename.temp_dir "teaide-pbt-converse" "" in
  at_exit (fun () -> ignore (Sys.command (Filename.quote_command "rm" [ "-rf"; dir ])));
  List.iter (fun folder -> Unix.mkdir (Filename.concat dir folder) 0o755) [ ".teaide"; "data"; "config"; "general" ];
  Out_channel.with_open_bin (List.fold_left Filename.concat dir [ ".teaide"; "model.json" ]) (fun channel -> Out_channel.output_string channel {|{"provider": "replay"}|});
  let log = Result.get_ok (Log.open_ ~dir) in
  let home = Chat.Home.resolve dir in
  let seeded = before ~home ~identity:(Result.get_ok (Chat.Home.identity ~home)) in
  let hub = Integration.Hub.start ~project:dir ~path:[] in
  let skills = Skills.Catalog.roots ~built_in:dir ~config:dir ~project:dir in
  let core = Servers.Core.started ~widest:(Agents.widest ~project:dir hub) in
  let studio = Studio.create log ~session ~project:dir ~core ~data:dir ~shell:(fst (Lwt.wait ())) in
  let agents =
    Agents.create log ~session ~project:dir ~toolchain:(Toolchain.inherited ()) ~hub ~skills ~studio ~core
      ~sight:(fun _ -> Lwt.return_none)
      ~outlines:(fun () -> [])
      ~thoughts:(Widgets.Thoughts.create ()) ~person:dir ~arranged:(fst (Lwt.wait ()))
      ~machines:(Machines.Registry.create log ~session ~project:"." ~socket:None (Servers.Core.mounts core))
  in
  let converse =
    Result.get_ok
      (Converse.create log ~session ~project:dir
         ~machine:{ data = Filename.concat dir "data"; config = Filename.concat dir "config"; general = Filename.concat dir "general"; registered = (fun () -> []) }
         ~agents ~hub)
  in
  ({ dir; log; hub; skills; agents; converse }, seeded)
