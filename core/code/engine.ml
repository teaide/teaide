type t = Ripgrep of string | Scan

let found () =
  let beside = List.filter Sys.file_exists (List.map (fun folder -> Filename.concat folder "rg") (Integration.Hub.near Sys.executable_name)) in
  Option.fold ~none:Scan
    ~some:(fun program -> Ripgrep program)
    (List.find_map
       (fun program -> Option.bind (Program.folded program [ "--version" ] (fun () _ -> ()) ()) (fun (ran : unit Program.t) -> match ran.code with 0 -> Some program | _ -> None))
       (beside @ [ "rg" ]))
