open Lwt.Syntax

type perform = Surface.entry -> Yojson.Safe.t -> (Value.t, Value.t) result Lwt.t
type t = { socket : string; listening : Lwt_unix.file_descr; accepting : unit Lwt.t; connections : Lwt_unix.file_descr list ref }

let answer surface perform message =
  let field key = match message with `Assoc fields -> Option.value ~default:`Null (List.assoc_opt key fields) | _ -> `Null in
  let respond result = Lwt.return_some (`Assoc [ ("jsonrpc", `String "2.0"); ("id", field "id"); result ]) in
  let failed code message = respond ("error", `Assoc [ ("code", `Int code); ("message", `String message) ]) in
  let text value = match snd (Value.plain value) with Value.V_string text -> text | V_json json -> Yojson.Safe.to_string json | other -> Value.to_elm other in
  match (field "id", field "method") with
  | `Null, _ -> Lwt.return_none
  | _, `String "initialize" ->
      respond
        ( "result",
          `Assoc
            [
              ("protocolVersion", match Yojson.Safe.Util.member "protocolVersion" (field "params") with `String version -> `String version | _ -> `String "2025-06-18");
              ("capabilities", `Assoc [ ("tools", `Assoc []) ]);
              ("serverInfo", `Assoc [ ("name", `String "teaide"); ("version", `String "1") ]);
            ] )
  | _, `String "ping" -> respond ("result", `Assoc [])
  | _, `String "tools/list" -> respond ("result", `Assoc [ ("tools", `List (List.map Surface.listed (Surface.entries surface))) ])
  | _, `String "tools/call" -> (
      match Surface.called surface (field "params") with
      | Error No_name -> failed (-32602) "The call names no tool."
      | Error (Unknown name) -> failed (-32602) ("TeaIDE has no tool " ^ name ^ ".")
      | Error (Not_an_object name) -> failed (-32602) ("The arguments of " ^ name ^ " are not an object.")
      | Ok (entry, arguments) ->
          let* performed = Lwt.catch (fun () -> perform entry arguments) (fun problem -> Lwt.return_error (Value.V_string (Printexc.to_string problem))) in
          let content value = ("content", `List [ `Assoc [ ("type", `String "text"); ("text", `String (text value)) ] ]) in
          respond
            ( "result",
              `Assoc
                (match performed with
                | Ok value ->
                    (content value :: (match snd (Value.plain value) with Value.V_json (`Assoc _ as json) -> [ ("structuredContent", json) ] | _ -> []))
                    @ [ ("isError", `Bool false) ]
                | Error value -> [ content value; ("isError", `Bool true) ]) ))
  | _, `String other -> failed (-32601) ("Method not found: " ^ other)
  | _, _ -> failed (-32600) "The request names no method."

let forwarding answering =
  let socket =
    Filename.concat (Filename.get_temp_dir_name ())
      (Printf.sprintf "teaide-%s.sock" (String.sub (Digest.to_hex (Digest.string (Printf.sprintf "%d %.6f %d" (Unix.getpid ()) (Unix.gettimeofday ()) (Random.bits ())))) 0 12))
  in
  let listening = Lwt_unix.socket PF_UNIX SOCK_STREAM 0 in
  Lwt.catch
    (fun () ->
      let* () = Lwt_unix.bind listening (ADDR_UNIX socket) in
      Unix.chmod socket 0o600;
      Lwt_unix.listen listening 4;
      let connections = ref [] in
      let served connection =
        connections := connection :: !connections;
        let input = Lwt_io.of_fd ~mode:Input connection and output = Lwt_io.of_fd ~mode:Output connection in
        let writing = Lwt_mutex.create () in
        let rec lines () =
          let* line = Lwt_io.read_line_opt input in
          match line with
          | None -> Lwt.return_unit
          | Some line ->
              Lwt.async (fun () ->
                  let* answered =
                    match Yojson.Safe.from_string line with
                    | message -> answering message
                    | exception Yojson.Json_error report ->
                        Lwt.return_some
                          (`Assoc [ ("jsonrpc", `String "2.0"); ("id", `Null); ("error", `Assoc [ ("code", `Int (-32700)); ("message", `String report) ]) ])
                  in
                  Option.fold ~none:Lwt.return_unit
                    ~some:(fun json -> Lwt.catch (fun () -> Lwt_mutex.with_lock writing (fun () -> Lwt_io.write_line output (Yojson.Safe.to_string json))) (fun _ -> Lwt.return_unit))
                    answered);
              lines ()
        in
        Lwt.catch lines (fun _ -> Lwt.return_unit)
      in
      let rec accepting () =
        let* connection, _ = Lwt_unix.accept listening in
        Lwt.async (fun () -> served connection);
        accepting ()
      in
      Lwt.return_ok { socket; listening; accepting = Lwt.catch accepting (fun _ -> Lwt.return_unit); connections })
    (fun problem ->
      let* () = Lwt.catch (fun () -> Lwt_unix.close listening) (fun _ -> Lwt.return_unit) in
      Lwt.return_error (Printexc.to_string problem))

let opened surface perform = forwarding (answer surface perform)

let relay t =
  ( Option.value ~default:"teaide-mcp"
      (List.find_map
         (fun dir -> let program = Filename.concat dir "teaide-mcp" in if Sys.file_exists program then Some program else None)
         (Hub.near Sys.executable_name)),
    [ "chat"; t.socket ] )

let closed t =
  Lwt.cancel t.accepting;
  let* () = Lwt_list.iter_p (fun connection -> Lwt.catch (fun () -> Lwt_unix.close connection) (fun _ -> Lwt.return_unit)) (t.listening :: !(t.connections)) in
  (try Sys.remove t.socket with Sys_error _ -> ());
  Lwt.return_unit
