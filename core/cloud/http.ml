type error = Unreachable of string | Garbled of string
type request = Get | Post of Yojson.Safe.t

open Jsonkit.Primitives
open Lwt.Syntax

let connect (origin : Cloud_wire.Origin.t) =
  Lwt.catch
    (fun () ->
      let* addresses = Lwt_unix.getaddrinfo origin.host (string_of_int origin.port) [ Unix.AI_SOCKTYPE Unix.SOCK_STREAM ] in
      match addresses with
      | [] -> Lwt.return_error (`Http (Unreachable ("no address for " ^ origin.host)))
      | address :: _ ->
          let socket = Lwt_unix.socket address.ai_family Unix.SOCK_STREAM 0 in
          Lwt.catch
            (fun () ->
              let* () = Lwt_unix.connect socket address.ai_addr in
              (try Lwt_unix.setsockopt socket Unix.TCP_NODELAY true with Unix.Unix_error _ -> ());
              Lwt.return_ok socket)
            (fun failure ->
              let* () = Lwt.catch (fun () -> Lwt_unix.close socket) (fun _ -> Lwt.return_unit) in
              Lwt.fail failure))
    (function
      | Unix.Unix_error (code, _, _) -> Lwt.return_error (`Http (Unreachable (Unix.error_message code)))
      | failure -> Lwt.return_error (`Http (Unreachable (Printexc.to_string failure))))

let exchange (origin : Cloud_wire.Origin.t) ~path ?authorization request =
  let limit = 10. in
  Lwt.pick
    [
      Lwt.map (fun () -> Error (`Http (Unreachable (Printf.sprintf "no answer from %s:%d in %.0f s" origin.host origin.port limit)))) (Lwt_unix.sleep limit);
      (let* connected = connect origin in
  match connected with
  | Error failure -> Lwt.return_error failure
  | Ok socket ->
      Lwt.finalize
        (fun () ->
          let body = match request with Get -> "" | Post json -> Yojson.Safe.to_string json in
          let head =
            String.concat "\r\n"
              ([ Printf.sprintf "%s %s HTTP/1.1" (match request with Get -> "GET" | Post _ -> "POST") path; Printf.sprintf "Host: %s:%d" origin.host origin.port; "Connection: close" ]
              @ Option.fold ~none:[] ~some:(fun value -> [ "Authorization: " ^ value ]) authorization
              @ match request with Get -> [] | Post _ -> [ "Content-Type: application/json"; Printf.sprintf "Content-Length: %d" (String.length body) ])
          in
          let output = Lwt_io.of_fd ~mode:Lwt_io.output socket and input = Lwt_io.of_fd ~mode:Lwt_io.input socket in
          Lwt.catch
            (fun () ->
              let* () = Lwt_io.write output (head ^ "\r\n\r\n" ^ body) in
              let* () = Lwt_io.flush output in
              let* answer = Lwt_io.read input in
              Lwt.return
                (let garbled report = Error (`Http (Garbled report)) in
                 match Re.exec_opt (Re.compile (Re.str "\r\n\r\n")) answer with
                 | None -> garbled "no end of headers"
                 | Some found -> (
                     let headers = String.split_on_char '\n' (String.sub answer 0 (Re.Group.start found 0)) in
                     let rest = String.sub answer (Re.Group.stop found 0) (String.length answer - Re.Group.stop found 0) in
                     let chunked =
                       List.exists
                         (fun line ->
                           let line = String.lowercase_ascii (String.trim line) in
                           String.starts_with ~prefix:"transfer-encoding:" line && Re.execp (Re.compile (Re.str "chunked")) line)
                         headers
                     in
                     let rec unchunk text pieces =
                       match String.index_opt text '\r' with
                       | None -> String.concat "" (List.rev pieces)
                       | Some at -> (
                           match int_of_string_opt ("0x" ^ String.trim (String.sub text 0 at)) with
                           | Some 0 | None -> String.concat "" (List.rev pieces)
                           | Some size when at + 2 + size <= String.length text ->
                               unchunk (String.sub text (at + 2 + size + 2) (max 0 (String.length text - at - 2 - size - 2))) (String.sub text (at + 2) size :: pieces)
                           | Some _ -> String.concat "" (List.rev pieces))
                     in
                     let body = match chunked with true -> unchunk rest [] | false -> rest in
                     match (String.split_on_char ' ' (String.trim (List.hd headers)), Yojson.Safe.from_string body) with
                     | _ :: status :: _, json when Option.is_some (int_of_string_opt status) -> Ok (int_of_string status, json)
                     | _, _ -> garbled "no status line"
                     | exception Yojson.Json_error report -> garbled ("the body is not JSON: " ^ report))))
            (function
              | Unix.Unix_error (code, _, _) -> Lwt.return_error (`Http (Unreachable (Unix.error_message code)))
              | End_of_file -> Lwt.return_error (`Http (Garbled "the connection ended early"))
              | failure -> Lwt.fail failure))
        (fun () -> Lwt.catch (fun () -> Lwt_unix.close socket) (fun _ -> Lwt.return_unit)));
    ]

type failure = { code : string; report : string } [@@deriving to_json]

let json_of_error error =
  let code, report = match error with Unreachable report -> ("cloud_unreachable", report) | Garbled report -> ("cloud_garbled", report) in
  (failure_to_json { code; report } :> Yojson.Safe.t)
