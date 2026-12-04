type source = Connected_before | Ssh_config | Known_hosts | Git_remote
type t = { alias : string; host : string option; jump : string option; sources : source list }

let gathered ~home ~project ~connected =
  let ssh = Filename.concat home ".ssh" in
  let configured =
    List.map
      (fun (entry : Ssh_config.entry) ->
        { alias = entry.alias; host = Option.bind entry.hostname (fun host -> match String.contains host '%' with true -> None | false -> Some host); jump = entry.jump; sources = [ Ssh_config ] })
      (Ssh_config.parsed ~home Ssh_config.on_disk (Filename.concat ssh "config"))
  in
  let hosted =
    List.map
      (fun (entry : Known_hosts.entry) -> { alias = entry.host; host = None; jump = None; sources = [ Known_hosts ] })
      (Option.fold ~none:[] ~some:Known_hosts.parsed (Ssh_config.on_disk.read (Filename.concat ssh "known_hosts")))
  in
  let remotes =
    let forges = [ "github.com"; "gitlab.com"; "bitbucket.org" ] in
    let host_of url =
      let after prefix = String.sub url (String.length prefix) (String.length url - String.length prefix) in
      let authority =
        match List.find_opt (fun prefix -> String.starts_with ~prefix url) [ "ssh://"; "git+ssh://"; "ssh+git://" ] with
        | Some prefix -> Some (List.hd (String.split_on_char '/' (after prefix)))
        | None -> (
            match (String.index_opt url ':', String.index_opt url '/', String.length url > 1 && url.[1] = ':') with
            | Some colon, None, false -> Some (String.sub url 0 colon)
            | Some colon, Some slash, false when colon < slash -> Some (String.sub url 0 colon)
            | _, _, _ -> None)
      in
      Option.bind authority (fun authority ->
          let hostport = match String.rindex_opt authority '@' with Some at -> String.sub authority (at + 1) (String.length authority - at - 1) | None -> authority in
          let host = match String.index_opt hostport ':' with Some at -> String.sub hostport 0 at | None -> hostport in
          match (host <> "" && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '.' | '_' | '-' -> true | _ -> false) host, List.mem (String.lowercase_ascii host) forges) with
          | true, false -> Some host
          | _, _ -> None)
    in
    match
      let reading, writing = Unix.pipe ~cloexec:true () in
      let quiet = Unix.openfile "/dev/null" [ O_WRONLY; O_CLOEXEC ] 0 in
      let started = Unix.create_process "git" [| "git"; "-C"; project; "remote"; "-v" |] Unix.stdin writing quiet in
      Unix.close writing;
      Unix.close quiet;
      let channel = Unix.in_channel_of_descr reading in
      let lines = In_channel.input_lines channel in
      In_channel.close channel;
      let rec reaped () = match Unix.waitpid [] started with _ -> () | exception Unix.Unix_error (EINTR, _, _) -> reaped () in
      reaped ();
      lines
    with
    | exception Unix.Unix_error _ -> []
    | lines ->
        List.filter_map
          (fun line ->
            match List.filter (fun word -> word <> "") (String.split_on_char ' ' (String.map (function '\t' -> ' ' | c -> c) line)) with
            | _ :: url :: _ -> Option.map (fun host -> { alias = host; host = None; jump = None; sources = [ Git_remote ] }) (host_of url)
            | _ -> None)
          lines
  in
  let before = List.map (fun (alias, host) -> { alias; host = (match host = alias with true -> None | false -> Some host); jump = None; sources = [ Connected_before ] }) connected in
  List.fold_left
    (fun kept place ->
      match List.partition (fun known -> known.alias = place.alias || known.host = Some place.alias) kept with
      | [], _ -> kept @ [ place ]
      | _ :: _, _ ->
          List.map
            (fun known ->
              match known.alias = place.alias || known.host = Some place.alias with
              | true ->
                  {
                    known with
                    host = (match known.host with Some _ -> known.host | None -> place.host);
                    jump = (match known.jump with Some _ -> known.jump | None -> place.jump);
                    sources = known.sources @ List.filter (fun source -> not (List.mem source known.sources)) place.sources;
                  }
              | false -> known)
            kept)
    [] (before @ configured @ hosted @ remotes)

let label place = place.alias ^ Option.fold ~none:"" ~some:(fun host -> match host = place.alias with true -> "" | false -> " (" ^ host ^ ")") place.host

let to_json place =
  `Assoc
    ([ ("alias", `String place.alias); ("label", `String (label place)) ]
    @ Option.fold ~none:[] ~some:(fun host -> [ ("host", `String host) ]) place.host
    @ Option.fold ~none:[] ~some:(fun jump -> [ ("jump", `String jump) ]) place.jump
    @ [
        ( "from",
          `List
            (List.map
               (fun source ->
                 `String (match source with Connected_before -> "connected before" | Ssh_config -> "ssh config" | Known_hosts -> "known_hosts" | Git_remote -> "git remote"))
               place.sources) );
      ])
