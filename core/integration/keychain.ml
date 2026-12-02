type error = Unavailable of string | Missing of string | Turned_off | Refused of int | Unsafe_account of string

let json_of_error = function
  | Unavailable reason -> `Assoc [ ("error", `String "unavailable"); ("reason", `String reason) ]
  | Missing place -> `Assoc [ ("error", `String "missing"); ("looked", `String place) ]
  | Turned_off -> `Assoc [ ("error", `String "turned_off") ]
  | Refused code -> `Assoc [ ("error", `String "refused"); ("code", `Int code) ]
  | Unsafe_account account -> `Assoc [ ("error", `String "unsafe_account"); ("account", `String account) ]

let service = "TeaIDE"
let held : (string, string) Hashtbl.t = Hashtbl.create 8
let quotable text = not (String.exists (fun c -> c = '"' || c = '\\' || c = '\n' || c = '\r') text)

let login () =
  match Sys.getenv_opt "TEAIDE_KEYCHAIN" with
  | Some "off" -> Error (`Keychain Turned_off)
  | Some _ | None ->
      let folder =
        List.fold_left Filename.concat (Option.value ~default:"" (Option.bind (Sys.getenv_opt "HOME") (function "" -> None | home -> Some home))) [ "Library"; "Keychains" ]
      in
      Option.to_result
        ~none:(`Keychain (Missing (Filename.concat folder "login.keychain-db")))
        (List.find_map
           (fun name ->
             let path = Filename.concat folder name in
             match (Filename.is_relative path, quotable path, Unix.stat path) with
             | false, true, { Unix.st_kind = S_REG; _ } -> Some path
             | _ -> None
             | exception Unix.Unix_error _ -> None)
           [ "login.keychain-db"; "login.keychain" ])

let run arguments input =
  Lwt.catch
    (fun () ->
      Lwt_process.with_process_full ("security", Array.of_list ("security" :: arguments)) (fun process ->
          Lwt.bind (Lwt_io.write process#stdin input) (fun () ->
              Lwt.bind (Lwt_io.close process#stdin) (fun () ->
                  Lwt.bind (Lwt_io.read process#stdout) (fun out ->
                      Lwt.bind (Lwt_io.read process#stderr) (fun _ ->
                          Lwt.map
                            (function
                              | Unix.WEXITED code -> Ok (code, out)
                              | Unix.WSIGNALED signal | Unix.WSTOPPED signal -> Ok (128 + signal, out))
                            process#status))))))
    (fun error -> Lwt.return_error (`Keychain (Unavailable (Printexc.to_string error))))

let find account =
  match Sys.getenv_opt "TEAIDE_KEYCHAIN" with
  | Some "memory" -> Lwt.return_ok (Hashtbl.find_opt held account)
  | Some _ | None ->
      Result.fold ~error:Lwt.return_error
        ~ok:(fun keychain ->
          Lwt.map
            (Fun.flip Result.bind (fun (code, out) ->
                 match code with
                 | 0 -> Ok (Some (if String.ends_with ~suffix:"\n" out then String.sub out 0 (String.length out - 1) else out))
                 | 44 -> Ok None
                 | code -> Error (`Keychain (Refused code))))
            (run [ "find-generic-password"; "-s"; service; "-a"; account; "-w"; keychain ] ""))
        (login ())

let store account secret =
  match (quotable account, Sys.getenv_opt "TEAIDE_KEYCHAIN") with
  | false, _ -> Lwt.return_error (`Keychain (Unsafe_account account))
  | true, Some "memory" -> Lwt.return_ok (Hashtbl.replace held account secret)
  | true, (Some _ | None) -> (
      match login () with
      | Error missing -> Lwt.return_error missing
      | Ok keychain ->
          let hex = String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq secret))) in
          Lwt.map
            (Fun.flip Result.bind (fun (code, _) -> match code with 0 -> Ok () | code -> Error (`Keychain (Refused code))))
            (run [ "-i" ] (Printf.sprintf "add-generic-password -U -s \"%s\" -a \"%s\" -X %s \"%s\"\n" service account hex keychain)))
