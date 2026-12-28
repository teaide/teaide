open QCheck2

(** One block of a generated ssh config. *)
type block =
  | Host of { aliases : string list; patterns : string list; hostname : string option; user : string option; port : int option }
  | Match of { hostname : string }
  | Included of { file : string; aliases : string list }

let lower = Gen.string_size ~gen:(Gen.char_range 'a' 'z') (Gen.int_range 2 8)
let secret = Gen.map (fun digits -> "Sx" ^ String.concat "" (List.map string_of_int digits)) (Gen.list_size (Gen.int_range 6 10) (Gen.int_range 0 9))

let block =
  Gen.oneof
    [
      Gen.map
        (fun (aliases, patterns, hostname, user, port) -> Host { aliases; patterns; hostname; user; port })
        (Gen.tup5 (Gen.list_size (Gen.int_range 1 3) lower)
           (Gen.list_size (Gen.int_range 0 2) (Gen.map (fun name -> name ^ "*") lower))
           (Gen.option (Gen.map (fun name -> name ^ ".example.org") lower))
           (Gen.option lower) (Gen.option (Gen.int_range 1 65535)));
      Gen.map (fun hostname -> Match { hostname }) lower;
      Gen.map (fun (file, aliases) -> Included { file; aliases }) (Gen.pair lower (Gen.list_size (Gen.int_range 1 2) lower));
    ]

let written blocks ~secrets =
  let secretly index = List.nth secrets (index mod List.length secrets) in
  let main, included =
    List.fold_left
      (fun (main, included) (index, block) ->
        match block with
        | Host { aliases; patterns; hostname; user; port } ->
            ( main
              @ [ "Host " ^ String.concat " " (aliases @ patterns) ]
              @ Option.fold ~none:[] ~some:(fun name -> [ "  HostName " ^ name ]) hostname
              @ Option.fold ~none:[] ~some:(fun name -> [ "  User=" ^ name ]) user
              @ Option.fold ~none:[] ~some:(fun port -> [ "  Port " ^ string_of_int port ]) port
              @ [
                  "  IdentityFile ~/.ssh/" ^ secretly index;
                  "  CertificateFile \"/keys/" ^ secretly (index + 1) ^ "-cert.pub\"";
                  "  IdentityAgent " ^ secretly (index + 2);
                ],
              included )
        | Match { hostname } -> (main @ [ "Match host " ^ hostname; "  HostName " ^ secretly index; "  User " ^ secretly (index + 1) ], included)
        | Included { file; aliases } ->
            let file = file ^ string_of_int index in
            ( main @ [ "Include conf.d/" ^ file ],
              included @ [ ("conf.d/" ^ file, String.concat "\n" (List.concat_map (fun alias -> [ "Host " ^ alias; "  IdentityFile /root/.ssh/" ^ secretly index ]) aliases)) ] ))
      ([ "IdentityFile ~/.ssh/" ^ List.hd secrets ], [])
      (List.mapi (fun index block -> (index, block)) blocks)
  in
  (String.concat "\n" main, included)

let () =
  Pbt.run
    [
      Test.make ~name:"an ssh config yields each plain Host alias once, in order, through Includes, never a pattern or a Match block's"
        ~count:(Pbt.count 300)
        (Gen.pair (Gen.list_size (Gen.int_range 0 8) block) (Gen.list_size (Gen.int_range 1 4) secret))
        (fun (blocks, secrets) ->
          let expected =
            let first earlier later = Option.fold ~none:later ~some:Option.some earlier in
            let fresh found aliases = List.fold_left (fun found alias -> found @ (match List.mem_assoc alias found with true -> [] | false -> [ (alias, (None, None, None)) ])) found aliases in
            fst
              (List.fold_left
                 (fun (found, within) block ->
                   match (block, within) with
                   | Host { aliases; hostname; user; port; _ }, (`Hosts | `Match) ->
                       ( List.map
                           (fun (alias, (was_host, was_user, was_port)) ->
                             match List.mem alias aliases with
                             | true -> (alias, (first was_host hostname, first was_user user, first was_port port))
                             | false -> (alias, (was_host, was_user, was_port)))
                           (fresh found (List.sort_uniq compare aliases)),
                         `Hosts )
                   | Included { aliases; _ }, `Hosts -> (fresh found aliases, `Hosts)
                   | Included _, `Match | Match _, (`Hosts | `Match) -> (found, `Match))
                 ([], `Hosts) blocks)
          in
          let config, included = written blocks ~secrets in
          let files =
            {
              Machines.Ssh_config.read =
                (fun path ->
                  match path = "/home/.ssh/config" with
                  | true -> Some config
                  | false -> List.find_map (fun (name, text) -> match "/home/.ssh/" ^ name = path with true -> Some text | false -> None) included);
              matching = (fun pattern -> [ pattern ]);
            }
          in
          let entries = Machines.Ssh_config.parsed ~home:"/home" files "/home/.ssh/config" in
          List.map (fun (entry : Machines.Ssh_config.entry) -> (entry.alias, (entry.hostname, entry.user, entry.port))) entries = expected
          || Test.fail_reportf "config:\n%s\nread: %s" config (String.concat ", " (List.map (fun (entry : Machines.Ssh_config.entry) -> entry.alias) entries)));
      Test.make
        ~name:
          "no place told to a model ever holds a HostName, the host a connection reached, a name only known_hosts holds, an \
           IdentityFile, CertificateFile or IdentityAgent value, a hashed host or a path under ~/.ssh"
        ~count:(Pbt.count 100)
        (Gen.triple (Gen.list_size (Gen.int_range 0 6) block) (Gen.list_size (Gen.int_range 1 4) secret) (Gen.list_size (Gen.int_range 0 4) lower))
        (fun (blocks, secrets, known) ->
          let home = Filename.temp_dir "teaide-machines" "" in
          Sys.mkdir (Filename.concat home ".ssh") 0o700;
          Sys.mkdir (List.fold_left Filename.concat home [ ".ssh"; "conf.d" ]) 0o700;
          let saved path text = Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel text) in
          let config, included = written blocks ~secrets in
          saved (List.fold_left Filename.concat home [ ".ssh"; "config" ]) config;
          List.iter (fun (name, text) -> saved (List.fold_left Filename.concat home [ ".ssh"; name ]) text) included;
          saved
            (List.fold_left Filename.concat home [ ".ssh"; "known_hosts" ])
            (String.concat "\n"
               (List.map (fun name -> name ^ ".lan ssh-ed25519 AAAAC3Nza" ^ List.hd secrets) known
               @ List.map (fun secret -> "|1|" ^ secret ^ "=|c2VjcmV0= ssh-ed25519 AAAA") secrets
               @ [ "@cert-authority *.lan ssh-ed25519 AAAA" ^ List.hd secrets ]));
          let proposed =
            Yojson.Basic.to_string
              (Machines.Known.said (Machines.Known.gathered ~home ~project:home ~connected:[ ("old", "old.lan") ]))
          in
          let contains needle =
            let rec from at = at + String.length needle <= String.length proposed && (String.sub proposed at (String.length needle) = needle || from (at + 1)) in
            from 0
          in
          match (List.find_opt contains secrets, List.find_opt contains [ ".ssh"; "/keys/"; "ssh-ed25519"; "AAAA"; home; ".example.org"; ".lan" ]) with
          | None, None -> true
          | Some found, _ | None, Some found -> Test.fail_reportf "%S leaked into %s" found proposed);
      Test.make ~name:"a call to connect written from its type reads back the same, and an agent's call reads the same host, folder and access" ~count:(Pbt.count 300)
        Gen.(tup5 lower (option lower) (option lower) (option (oneof_list Node.Cli.[ Yes; No ])) (option (oneof_list Machines.Registry.[ Reads; Writes ])))
        (fun (host, path, jump, accept_new, access) ->
          let asked = { Machines.Registry.host = Option.get (Derived.Words.of_string host); path; jump; accept_new; access } in
          let json = Machines.Registry.connecting_to_json asked in
          let writes = match access with Some Writes -> Protocol.Machine_writes | Some Reads | None -> Machine_reads in
          Machines.Registry.connecting_of_json json = asked && Machines.Registry.approached (json :> Yojson.Safe.t) = Ok (Some host, path, writes));
      Test.make ~name:"ssh -G's lines read back as the host's user, address, port, jump and the first key file that exists, with ~ for the home folder"
        ~count:(Pbt.count 300)
        Gen.(
          quad (string_size ~gen:(char_range 'a' 'z') (int_range 1 10)) (string_size ~gen:(char_range 'a' 'z') (int_range 1 10)) (int_range 1 65535)
            (pair (option (string_size ~gen:(char_range 'a' 'z') (int_range 1 10))) (pair (list_size (int_range 0 4) (string_size ~gen:(char_range 'a' 'z') (int_range 1 6))) (int_range 0 4))))
        (fun (user, address, port, (jump, (keys, present))) ->
          let home = "/home/" ^ user in
          let files = List.map (fun key -> "~/.ssh/id_" ^ key) (List.sort_uniq String.compare keys) in
          let here = List.filteri (fun at _ -> at >= present) files in
          let text =
            String.concat "\n"
              ([ "user " ^ user; "hostname " ^ address; "port " ^ string_of_int port; "proxyjump " ^ Option.value ~default:"none" jump; "forwardagent no" ]
              @ List.map (fun file -> "identityfile " ^ file) files)
          in
          let host = Machines.Resolved.of_options ~home ~exists:(fun path -> List.exists (fun file -> String.equal path (home ^ String.sub file 1 (String.length file - 1))) here) ~alias:"box" text in
          host.alias = "box" && host.user = Some user && host.address = Some address && host.through = jump
          && host.key = List.nth_opt here 0
          && (match host.port with Ssh_default -> port = 22 | Port given -> given = port && port <> 22));
      Test.make ~name:"only a machine no build runs on is told there is none; an install that failed says so, names the machine and what it said, and no code of ours"
        ~count:(Pbt.count 200)
        Gen.(triple lower lower (oneof_list Node.Fault.Code.[ Binary_mismatch; Install_failed; Checksum_mismatch; Build_incomplete; Download_failed ]))
        (fun (host, said, code) ->
          let fault = Node.Fault.json { (Node.Fault.coded code) with report = Some said } in
          let why = Node.Failure.explained (Node.Failure.of_json ~host fault) in
          let holds words = Re.execp (Re.compile (Re.str words)) why in
          let leaked = holds (Derived.Word.said Node.Fault.Code.to_json code) in
          match code with
          | Binary_mismatch -> holds "There is no TeaIDE build"
          | Install_failed | Download_failed -> holds host && holds said && (not leaked) && not (holds "There is no TeaIDE build")
          | _ -> holds host && (not leaked) && not (holds "There is no TeaIDE build"));
      Test.make ~name:"a version that is not out yet is named with the machine and what it holds, never as a machine without a build" ~count:(Pbt.count 200)
        Gen.(triple lower lower (option lower))
        (fun (host, version, held) ->
          let fault = Node.Fault.json { (Node.Fault.coded Binary_mismatch) with expected = Some version; given = held; fix = Some "build it" } in
          let failure = Node.Failure.of_json ~host fault in
          let why = Node.Failure.explained failure in
          let holds words = Re.execp (Re.compile (Re.str words)) why in
          failure = Unpublished { host; version; held }
          && Node.Failure.exit_code failure = 12 && holds host && holds version
          && Option.fold ~none:true ~some:holds held
          && not (holds "There is no TeaIDE build" || holds "binary_mismatch"));
    ]
