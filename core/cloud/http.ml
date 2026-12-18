type error = Unreachable of string | Garbled of string
type request = Get | Post of Yojson.Safe.t

open Jsonkit.Primitives
open Lwt.Syntax

let exchange (origin : Cloud_wire.Origin.t) ~path ?authorization request =
  let limit = 10. in
  Lwt.pick
    [
      Lwt.map (fun () -> Error (`Http (Unreachable (Printf.sprintf "no answer from %s in %.0f s" (Cloud_wire.Origin.to_string origin) limit)))) (Lwt_unix.sleep limit);
      (let* connected = Line.open_ origin in
  match connected with
  | Error (`Line failure) -> Lwt.return_error (`Http (Unreachable (Line.describe failure)))
  | Ok line ->
      Lwt.finalize
        (fun () ->
          let body = match request with Get -> "" | Post json -> Yojson.Safe.to_string json in
          let head =
            String.concat "\r\n"
              ([ Printf.sprintf "%s %s HTTP/1.1" (match request with Get -> "GET" | Post _ -> "POST") path; "Host: " ^ Cloud_wire.Origin.authority origin; "Connection: close" ]
              @ Option.fold ~none:[] ~some:(fun value -> [ "Authorization: " ^ value ]) authorization
              @ Line.traceparent ()
              @ match request with Get -> [] | Post _ -> [ "Content-Type: application/json"; Printf.sprintf "Content-Length: %d" (String.length body) ])
          in
          let output = Line.output line and input = Line.input line in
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
        (fun () -> Line.close line));
    ]

type failure = { code : string; report : string } [@@deriving to_json]

let json_of_error error =
  let code, report = match error with Unreachable report -> ("cloud_unreachable", report) | Garbled report -> ("cloud_garbled", report) in
  (failure_to_json { code; report } :> Yojson.Safe.t)
