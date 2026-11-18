type access = Reads | Changes

type tool = { name : string; about : string; access : access; schema : Yojson.Safe.t }

(** How requests reach the server. *)
type channel =
  | Pipe of { process : Lwt_process.process; waiting : (int, Yojson.Safe.t Lwt.u) Hashtbl.t }
  | Post of { url : string; token : string option; session : string option ref }

type t = { channel : channel; next : int ref }

let request t meth params =
  incr t.next;
  let id = !(t.next) in
  let message =
    Yojson.Safe.to_string (`Assoc [ ("jsonrpc", `String "2.0"); ("id", `Int id); ("method", `String meth); ("params", params) ])
  in
  let answered json =
    match Yojson.Safe.Util.member "error" json with
    | `Null -> Ok (Yojson.Safe.Util.member "result" json)
    | error -> Error (Option.value ~default:"ошибка сервера" Yojson.Safe.Util.(to_string_option (member "message" error)))
  in
  match t.channel with
  | Pipe { process; waiting } ->
      let reply, resolver = Lwt.wait () in
      Hashtbl.replace waiting id resolver;
      Lwt.catch
        (fun () ->
          Lwt.bind (Lwt_io.write_line process#stdin message) (fun () ->
              Lwt.pick
                [
                  Lwt.map answered reply;
                  Lwt.map (fun () -> Hashtbl.remove waiting id; Error "сервер не ответил за 20 с") (Lwt_unix.sleep 20.);
                ]))
        (fun _ ->
          Hashtbl.remove waiting id;
          Lwt.return_error "сервер закрылся")
  | Post { url; token; session } ->
      Lwt_preemptive.detach
        (fun () ->
          let body = Buffer.create 4096 and headers = ref [] in
          let curl = Curl.init () in
          Fun.protect
            ~finally:(fun () -> Curl.cleanup curl)
            (fun () ->
              Curl.set_url curl url;
              Curl.set_post curl true;
              Curl.set_postfields curl message;
              Curl.set_timeout curl 30;
              Curl.set_httpheader curl
                ([ "Content-Type: application/json"; "Accept: application/json, text/event-stream" ]
                @ Option.fold ~none:[] ~some:(fun token -> [ "Authorization: Bearer " ^ token ]) token
                @ Option.fold ~none:[] ~some:(fun id -> [ "Mcp-Session-Id: " ^ id ]) !session);
              Curl.set_writefunction curl (fun chunk -> Buffer.add_string body chunk; String.length chunk);
              Curl.set_headerfunction curl (fun line -> headers := line :: !headers; String.length line);
              match Curl.perform curl with
              | exception Curl.CurlException (_, _, reason) -> Error reason
              | () -> (
                  List.iter
                    (fun line ->
                      match String.index_opt line ':' with
                      | Some i when String.lowercase_ascii (String.sub line 0 i) = "mcp-session-id" ->
                          session := Some (String.trim (String.sub line (i + 1) (String.length line - i - 1)))
                      | _ -> ())
                    !headers;
                  match Curl.get_responsecode curl with
                  | 200 -> (
                      let text = Buffer.contents body in
                      let json =
                        List.find_map
                          (fun line ->
                            if String.starts_with ~prefix:"data:" line then
                              Some (String.trim (String.sub line 5 (String.length line - 5)))
                            else None)
                          (String.split_on_char '\n' text)
                      in
                      match Yojson.Safe.from_string (Option.value ~default:text json) with
                      | exception Yojson.Json_error reason -> Error reason
                      | json -> answered json)
                  | 401 | 403 -> Error "сервер не пустил: нужен вход или токен"
                  | code -> Error ("HTTP " ^ string_of_int code))))
        ()

let notify t meth =
  let message = Yojson.Safe.to_string (`Assoc [ ("jsonrpc", `String "2.0"); ("method", `String meth) ]) in
  match t.channel with
  | Pipe { process; _ } -> Lwt.catch (fun () -> Lwt_io.write_line process#stdin message) (fun _ -> Lwt.return_unit)
  | Post _ -> Lwt.return_unit

let connect ~cwd ~path transport =
  let open Lwt_result.Syntax in
  let channel =
    match transport with
    | Config.Http { url; token } -> Ok (Post { url; token; session = ref None })
    | Config.Stdio { command; args; env } -> (
        let found =
          if String.contains command '/' then Some command
          else
            List.find_map
              (fun dir ->
                let candidate = Filename.concat dir command in
                if Sys.file_exists candidate then Some candidate else None)
              (path @ String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH")))
        in
        match found with
        | None -> Error ("не найдена программа " ^ command)
        | Some program ->
            let environment =
              Array.append (Unix.environment ()) (Array.of_list (List.map (fun (key, value) -> key ^ "=" ^ value) env))
            in
            let process =
              Lwt_process.open_process ~cwd ~env:environment ~stderr:`Dev_null (program, Array.of_list (command :: args))
            in
            let waiting = Hashtbl.create 8 in
            let rec read () =
              Lwt.bind (Lwt_io.read_line_opt process#stdout) (function
                | None -> Lwt.return_unit
                | Some line ->
                    (match Yojson.Safe.from_string line with
                    | exception Yojson.Json_error _ -> ()
                    | json ->
                        Option.iter
                          (fun id ->
                            Option.iter
                              (fun resolver ->
                                Hashtbl.remove waiting id;
                                Lwt.wakeup_later resolver json)
                              (Hashtbl.find_opt waiting id))
                          Yojson.Safe.Util.(to_int_option (member "id" json)));
                    read ())
            in
            Lwt.async (fun () -> Lwt.catch read (fun _ -> Lwt.return_unit));
            Ok (Pipe { process; waiting }))
  in
  let* channel = Lwt.return channel in
  let t = { channel; next = ref 0 } in
  let* _ =
    request t "initialize"
      (`Assoc
         [
           ("protocolVersion", `String "2025-06-18");
           ("capabilities", `Assoc []);
           ("clientInfo", `Assoc [ ("name", `String "teaide"); ("version", `String "0.1") ]);
         ])
  in
  let* () = Lwt.map Result.ok (notify t "notifications/initialized") in
  let* listed = request t "tools/list" (`Assoc []) in
  let open Yojson.Safe.Util in
  let tools =
    List.map
      (fun json ->
        {
          name = Option.value ~default:"" (to_string_option (member "name" json));
          about = Option.value ~default:"" (to_string_option (member "description" json));
          access =
            (match member "readOnlyHint" (member "annotations" json) with `Bool true -> Reads | _ -> Changes);
          schema = member "inputSchema" json;
        })
      (Option.value ~default:[] (to_option to_list (member "tools" listed)))
  in
  Lwt.return_ok (t, tools)

let call t tool arguments =
  Lwt_result.bind (request t "tools/call" (`Assoc [ ("name", `String tool); ("arguments", arguments) ])) (fun result ->
      let open Yojson.Safe.Util in
      let text =
        String.concat "\n"
          (List.filter_map (fun part -> to_string_option (member "text" part)) (Option.value ~default:[] (to_option to_list (member "content" result))))
      in
      Lwt.return
        (match (member "isError" result, member "structuredContent" result) with
        | `Bool true, _ -> Error text
        | _, (`Assoc _ as structured) -> Ok structured
        | _ -> ( match Yojson.Safe.from_string text with exception Yojson.Json_error _ -> Ok (`String text) | json -> Ok json)))
