type error = Unavailable of string | Refused of int | Unsafe_account of string

let json_of_error = function
  | Unavailable reason -> `Assoc [ ("error", `String "unavailable"); ("reason", `String reason) ]
  | Refused code -> `Assoc [ ("error", `String "refused"); ("code", `Int code) ]
  | Unsafe_account account -> `Assoc [ ("error", `String "unsafe_account"); ("account", `String account) ]

let service = "TeaIDE"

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
  Lwt.map
    (Fun.flip Result.bind (fun (code, out) ->
         match code with
         | 0 -> Ok (Some (if String.ends_with ~suffix:"\n" out then String.sub out 0 (String.length out - 1) else out))
         | 44 -> Ok None
         | code -> Error (`Keychain (Refused code))))
    (run [ "find-generic-password"; "-s"; service; "-a"; account; "-w" ] "")

let store account secret =
  match String.exists (fun c -> c = '"' || c = '\\' || c = '\n' || c = '\r') account with
  | true -> Lwt.return_error (`Keychain (Unsafe_account account))
  | false ->
      let hex = String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq secret))) in
      Lwt.map
        (Fun.flip Result.bind (fun (code, _) -> match code with 0 -> Ok () | code -> Error (`Keychain (Refused code))))
        (run [ "-i" ] (Printf.sprintf "add-generic-password -U -s \"%s\" -a \"%s\" -X %s\n" service account hex))
