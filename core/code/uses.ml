let counted engine ~root names =
  let counts = Hashtbl.create (List.length names) in
  List.iter (fun name -> match String.length name with 0 -> () | _ -> Hashtbl.replace counts name 0) names;
  let seen () name = Option.iter (fun count -> Hashtbl.replace counts name (count + 1)) (Hashtbl.find_opt counts name) in
  (match (Hashtbl.length counts, engine) with
  | 0, _ -> ()
  | _, Engine.Ripgrep program ->
      ignore
        (Program.folded program
           ([ "--no-config"; "--only-matching"; "--no-line-number"; "--no-filename"; "--color"; "never"; "--hidden"; "--no-ignore-dot"; "--no-ignore-parent"; "--fixed-strings" ]
           @ [ "--word-regexp"; "--case-sensitive"; "--max-filesize"; string_of_int Files.most_read; "--glob"; "!.git"; "--glob"; "!.teaide" ]
           @ List.concat_map (fun name -> [ "-e"; name ]) (List.sort (fun one other -> compare other one) (Hashtbl.fold (fun name _ names -> name :: names) counts []))
           @ [ "--"; Filename.concat root "" ])
           seen ())
  | _, Scan ->
      let part = Re.(alt [ alnum; set "_'" ]) in
      let word = Re.(compile (alt [ group (seq [ alt [ alpha; char '_' ]; rep part ]); rep1 part ])) in
      let read text = Seq.iter (fun groups -> Option.iter (seen ()) (Re.Group.get_opt groups 1)) (Re.Seq.all word text) in
      List.iter (fun path -> Option.iter read (Files.text root path)) (Files.listed root));
  fun name -> Option.value ~default:0 (Hashtbl.find_opt counts name)
