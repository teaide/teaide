(** What a socket asks for: a fresh session of a size, or one that already runs. *)
type target = Fresh of { cols : int; rows : int; cwd : string option } | Existing of string

(** Why there is no session to relay: the terminal integration's error code, or why it could not be reached. *)
type refusal = Refused of string | Unreachable of Yojson.Safe.t

(** What the browser sends as text. *)
type request = Resize of { cols : int; rows : int } | Close | Unknown

let route hub ~path ~query =
  let call tool arguments =
    Lwt.map
      (function
        | Ok answer -> Ok answer
        | Error (`Client (Integration.Client.Tool_failed { error = `Assoc fields; _ })) ->
            Error (Refused (match List.assoc_opt "code" fields with Some (`String code) -> code | Some _ | None -> "tool_failed"))
        | Error other -> Error (Unreachable (Integration.Hub.error_to_json other :> Yojson.Safe.t)))
      (Integration.Hub.call hub ~integration:"terminal" ~tool arguments)
  in
  let serve target socket =
    let say json = Collab.Socket.send socket (Collab.Socket.Text (Yojson.Safe.to_string json)) in
    let refused refusal =
      Lwt.map
        (fun () -> `Ours)
        (say
           (`Assoc
             [
               ( "refused",
                 match refusal with
                 | Refused code -> `Assoc [ ("code", `String code) ]
                 | Unreachable detail -> `Assoc [ ("code", `String "unreachable"); ("detail", detail) ] );
             ]))
    in
    let relay id port key =
      let fd = Lwt_unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
      let input = Lwt_io.of_fd ~mode:Lwt_io.input fd and output = Lwt_io.of_fd ~mode:Lwt_io.output fd in
      let frame kind payload =
        let head = Bytes.create 5 in
        Bytes.set head 0 kind;
        Bytes.set_int32_be head 1 (Int32.of_int (String.length payload));
        Lwt.bind (Lwt_io.write output (Bytes.to_string head ^ payload)) (fun () -> Lwt_io.flush output)
      in
      let rec downstream () =
        let head = Bytes.create 5 in
        Lwt.bind (Lwt_io.read_into_exactly input head 0 5) (fun () ->
            let payload = Bytes.create (Int32.to_int (Bytes.get_int32_be head 1)) in
            Lwt.bind (Lwt_io.read_into_exactly input payload 0 (Bytes.length payload)) (fun () ->
                let text = Bytes.to_string payload in
                match Bytes.get head 0 with
                | 'a' -> Lwt.bind (say (`Assoc [ ("attached", `Assoc [ ("id", `String id); ("title", `String text) ]) ])) downstream
                | 'o' -> Lwt.bind (Collab.Socket.send socket (Collab.Socket.Binary text)) downstream
                | 'x' ->
                    Lwt.map
                      (fun () -> `Ours)
                      (say (`Assoc [ ("exited", `Assoc [ ("code", Option.fold ~none:`Null ~some:(fun code -> `Int code) (int_of_string_opt text)) ]) ]))
                | 'u' -> refused (Refused "unknown_session")
                | _ -> downstream ()))
      in
      let rec upstream () =
        Lwt.bind (Collab.Socket.receive socket) (function
          | None -> Lwt.return `Theirs
          | Some (Collab.Socket.Binary data) -> Lwt.bind (frame 'i' data) upstream
          | Some (Collab.Socket.Text text) -> (
              let request =
                match Yojson.Safe.from_string text with
                | exception Yojson.Json_error _ -> Unknown
                | `Assoc [ ("resize", `Assoc fields) ] -> (
                    match (List.assoc_opt "cols" fields, List.assoc_opt "rows" fields) with
                    | Some (`Int cols), Some (`Int rows) -> Resize { cols; rows }
                    | _ -> Unknown)
                | `Assoc [ ("close", _) ] -> Close
                | _ -> Unknown
              in
              match request with
              | Resize { cols; rows } -> Lwt.bind (frame 's' (Printf.sprintf "%d %d" cols rows)) upstream
              | Close -> Lwt.bind (call "pty_close" (`Assoc [ ("id", `String id) ])) (fun _ -> upstream ())
              | Unknown -> upstream ()))
      in
      Lwt.finalize
        (fun () ->
          Lwt.catch
            (fun () ->
              Lwt.bind (Lwt_unix.connect fd (Unix.ADDR_INET (Unix.inet_addr_loopback, port))) (fun () ->
                  Lwt_unix.setsockopt fd Unix.TCP_NODELAY true;
                  Lwt.bind (Lwt_io.write output (key ^ " " ^ id ^ "\n")) (fun () ->
                      Lwt.bind (Lwt_io.flush output) (fun () -> Lwt.pick [ downstream (); upstream () ]))))
            (function
              | Unix.Unix_error (error, _, _) -> refused (Unreachable (`Assoc [ ("stream", `String (Unix.error_message error)) ]))
              | End_of_file -> Lwt.return `Ours
              | other -> Lwt.reraise other))
        (fun () -> Lwt.catch (fun () -> Lwt_unix.close fd) (fun _ -> Lwt.return_unit))
    in
    let opened =
      match target with
      | Existing id -> Lwt.return (Ok id)
      | Fresh { cols; rows; cwd } ->
          Lwt.map
            (fun answered ->
              Result.bind answered (fun answer ->
                  match answer with
                  | `Assoc fields -> (
                      match List.assoc_opt "id" fields with Some (`String id) -> Ok id | Some _ | None -> Error (Unreachable answer))
                  | _ -> Error (Unreachable answer)))
            (call "pty_open" (`Assoc ([ ("cols", `Int cols); ("rows", `Int rows) ] @ Option.fold ~none:[] ~some:(fun cwd -> [ ("cwd", `String cwd) ]) cwd)))
    in
    Lwt.bind
      (Lwt.bind opened (function
        | Error refusal -> refused refusal
        | Ok id ->
            Lwt.bind (call "pty_stream" (`Assoc [])) (function
              | Error refusal -> refused refusal
              | Ok (`Assoc fields) -> (
                  match (List.assoc_opt "port" fields, List.assoc_opt "key" fields) with
                  | Some (`Int port), Some (`String key) -> relay id port key
                  | _ -> refused (Unreachable (`Assoc fields)))
              | Ok other -> refused (Unreachable other))))
      (function `Ours -> Collab.Socket.close socket Collab.Socket.Done | `Theirs -> Lwt.return_unit)
  in
  let prefix = "/pty/" in
  Option.map serve
    (if String.starts_with ~prefix path then
       match String.sub path (String.length prefix) (String.length path - String.length prefix) with
       | "new" ->
           let number key fallback = Option.value ~default:fallback (Option.bind (List.assoc_opt key query) int_of_string_opt) in
           Some (Fresh { cols = number "cols" 120; rows = number "rows" 30; cwd = Option.bind (List.assoc_opt "cwd" query) (function "" -> None | cwd -> Some cwd) })
       | id when id <> "" && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_' -> true | _ -> false) id -> Some (Existing id)
       | _ -> None
     else None)
