type error = Unknown_switch of string | Unwritable of { path : string; report : string }

(** Whether a toolchain holds the OCaml language server: where, not, or no switch folder to look in. *)
type serving = Serves of string | Lacks | Unchecked

let server = "ocamllsp"

let explained = function
  | Unknown_switch name -> "There is no opam switch named " ^ name ^ " under the opam root."
  | Unwritable { path; report } -> "Could not write " ^ path ^ ": " ^ report

let serving (toolchain : Toolchain.t) =
  let executable path = match Unix.access path [ Unix.X_OK ] with () -> Some path | exception Unix.Unix_error _ -> None in
  let served found = Option.fold ~none:Lacks ~some:(fun path -> Serves path) found in
  match toolchain.source with
  | Prefixed _ -> Unchecked
  | Configured _ | Local _ -> served (Option.bind toolchain.prefix (fun prefix -> executable (List.fold_left Filename.concat prefix [ "bin"; server ])))
  | Inherited ->
      served
        (List.find_map
           (fun directory -> executable (Filename.concat directory server))
           (String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH"))))

let suggested (switch : Switch.t) =
  Printf.sprintf "%s is not in the environment TeaIDE started in. Opam switch %s (OCaml %s) has it: say “use switch %s” to use it for this project." server
    switch.name (Version.to_string switch.ocaml) switch.name

let unfound = Printf.sprintf "No OCaml language server: neither this project's environment nor an opam switch with an OCaml it builds with has %s. Install it with: opam install ocaml-lsp-server" server

let used ~project hub name =
  match List.find_opt (fun (switch : Switch.t) -> String.equal switch.name name) (Switch.found ~servers:[ server ]) with
  | None -> Error (`Offer (Unknown_switch name))
  | Some switch -> (
      let path = List.fold_left Filename.concat project [ ".teaide"; "toolchain.json" ] in
      match
        Trust.rewrite ~project (fun () ->
            Out_channel.with_open_bin path (fun channel -> output_string channel (Toolchain.Config.to_string (Opam_switch name) ^ "\n")))
      with
      | exception Sys_error report -> Error (`Offer (Unwritable { path; report }))
      | () ->
          Integration.Hub.noted hub ~integration:"lsp"
            (match (Toolchain.adopt project, switch.servers) with
            | Fallen_back { error; _ }, _ -> [ "The toolchain is not used: " ^ Yojson.Safe.to_string (Toolchain.json_of_error error) ]
            | Adopted _, [] -> [ Printf.sprintf "Opam switch %s has no %s. Install it with: opam install --switch=%s ocaml-lsp-server" name server name ]
            | Adopted _, _ :: _ -> []);
          Integration.Hub.restarted hub [ "lsp"; "ocaml"; "tests"; "debug"; "terminal" ];
          Ok switch)

let run log ~session ~project hub (toolchain : Toolchain.t) =
  match (Sys.file_exists (Filename.concat project "dune-project"), toolchain.source, serving toolchain) with
  | false, _, _ | true, _, (Serves _ | Unchecked) -> Lwt.return_unit
  | true, (Configured switch | Local switch), Lacks ->
      Integration.Hub.noted hub ~integration:"lsp"
        [ Printf.sprintf "The project's opam switch %s has no %s. Install it with: opam install --switch=%s ocaml-lsp-server" switch server switch ];
      Lwt.return_unit
  | true, (Prefixed _ | Inherited), Lacks -> (
      match Switch.chosen ~server (Wanted.read project) (Switch.found ~servers:[ server ]) with
      | None ->
          Integration.Hub.noted hub ~integration:"lsp" [ unfound ];
          Lwt.return_unit
      | Some switch -> (
          Integration.Hub.noted hub ~integration:"lsp" [ suggested switch ];
          let call = Protocol.Toolchain_switch { switch = switch.name; ocaml = Version.to_string switch.ocaml; server } in
          let asked events =
            List.find_map
              (fun (event : Protocol.event) ->
                match event.body with Consent_asked { consent; call = known; _ } when known = call -> Some (consent, event.seq) | _ -> None)
              (List.rev events)
          in
          let answer consent (body : Protocol.body) = match body with Consent_answered { consent = known; grant; _ } when known = consent -> Some grant | _ -> None in
          let events = Log.since log 0 in
          let awaited (consent, seq) =
            Lwt.map
              (function
                | Protocol.Once | Always -> (
                    match used ~project hub switch.name with
                    | Ok _ -> ()
                    | Error (`Offer error) -> Integration.Hub.noted hub ~integration:"lsp" [ explained error ])
                | Deny | Grant_revoked -> ())
              (Log.awaited log ~from:seq (answer consent))
          in
          match Option.map (fun (consent, seq) -> ((consent, seq), List.find_map (fun (event : Protocol.event) -> answer consent event.body) events)) (asked events) with
          | Some (_, Some _) -> Lwt.return_unit
          | Some (pending, None) -> awaited pending
          | None ->
              let from = Log.last log in
              Consent.offer log ~session For_teaide call;
              Option.fold ~none:Lwt.return_unit ~some:awaited (asked (Log.since log from))))

let told ~project =
  let lsp (toolchain : Toolchain.t) =
    match (Sys.file_exists (Filename.concat project "dune-project"), serving toolchain) with
    | false, _ -> ""
    | true, Serves path -> " Its OCaml language server is " ^ path ^ "."
    | true, Unchecked -> " TeaIDE cannot tell from here whether that command has " ^ server ^ "."
    | true, Lacks ->
        " "
        ^ Option.fold ~none:unfound ~some:suggested
            (Switch.chosen ~server (Wanted.read project) (Switch.found ~servers:[ server ]))
  in
  match Toolchain.detect project with
  | Error (`Toolchain error) -> "The project's toolchain is not used: " ^ Yojson.Safe.to_string (Toolchain.json_of_error error)
  | Ok found ->
      (match found.source with
      | Configured switch -> "This project builds with opam switch " ^ switch ^ ", as .teaide/toolchain.json says."
      | Prefixed { program; arguments } -> "This project builds through " ^ String.concat " " (program :: arguments) ^ ", as .teaide/toolchain.json says."
      | Local _ -> "This project builds with its own opam switch, in _opam."
      | Inherited -> "This project builds in the environment TeaIDE started in; it has no .teaide/toolchain.json and no _opam.")
      ^ lsp found
