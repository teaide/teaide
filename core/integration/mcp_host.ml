open Lwt.Syntax

type perform = Surface.entry -> Yojson.Safe.t -> (Value.t, Value.t) result Lwt.t
type t = { socket : string; listening : Lwt_unix.file_descr; accepting : unit Lwt.t; connections : Lwt_unix.file_descr list ref }

let answer ?documents ?(image = fun _ _ -> None) surface perform message =
  let text value = match snd (Value.plain value) with Value.V_string text -> text | V_json json -> Yojson.Safe.to_string json | other -> Value.to_elm other in
  match message with
  | Json_rpc.Notification _ -> Lwt.return_none
  | Refusal { id = Foreign `Null; _ } -> Lwt.return_none
  | Answer { id; _ } | Refusal { id; _ } -> Lwt.return_some (Json_rpc.refusal ~id ~code:(-32600) "The request names no method.")
  | Request { id; method_; params } -> (
      let respond result = Lwt.return_some (Json_rpc.answer ~id result) in
      let failed code message = Lwt.return_some (Json_rpc.refusal ~id ~code message) in
      let given of_json = Option.bind params (fun params -> Result.to_option (Derived.Foreign.read of_json params)) in
      match method_ with
      | "initialize" ->
          respond
            (Mcp_wire.Initialized.to_json
               {
                 protocol_version =
                   Some
                     (Option.value ~default:"2025-06-18"
                        (Option.bind (given Mcp_wire.Initialize.of_json) (fun (initialize : Mcp_wire.Initialize.t) -> initialize.protocol_version)));
                 capabilities =
                   Some { tools = Some { subscribe = None; list_changed = None };
                          resources = Option.map (fun _ -> { Mcp_wire.Listing.subscribe = None; list_changed = None }) documents;
                          prompts = None };
                 server_info = Some { name = "teaide"; version = Some "1" };
                 instructions = None;
               })
      | "ping" -> respond (Yojson.Safe.to_basic Derived.no_fields)
      | "tools/list" -> respond (Mcp_wire.Tools.to_json { tools = List.map Surface.listed (Surface.entries surface); next_cursor = None })
      | "tools/call" -> (
          match Surface.called surface (Option.value ~default:{ Mcp_wire.Call.name = None; arguments = None; meta = None } (given Mcp_wire.Call.of_json)) with
          | Error No_name -> failed (-32602) "The call names no tool."
          | Error (Unknown name) -> failed (-32602) ("TeaIDE has no tool " ^ name ^ ".")
          | Error (Not_an_object name) -> failed (-32602) ("The arguments of " ^ name ^ " are not an object.")
          | Ok (entry, arguments) ->
              let* performed = Lwt.catch (fun () -> perform entry arguments) (fun problem -> Lwt.return_error (Value.V_string (Printexc.to_string problem))) in
              let answered outcome value structured =
                let content =
                  Mcp_wire.Part.Text (text value)
                  :: Option.to_list (Option.map (fun (mime_type, data) -> Mcp_wire.Part.Image { mime_type; data }) (image entry value))
                in
                Mcp_wire.Called.to_json { content; structured; outcome }
              in
              respond
                (match performed with
                | Ok value ->
                    answered Done value
                      (match snd (Value.plain value) with
                      | Value.V_json json -> Result.to_option (Result.map (fun _ -> Derived.Foreign.taken json) (Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) json))
                      | _ -> None)
                | Error value -> answered Failed value None))
      | other ->
          Option.fold ~none:(failed (-32601) ("Method not found: " ^ other)) ~some:Lwt.return_some
            (Option.bind documents (fun read -> read message)))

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
                    | json -> Option.fold ~none:Lwt.return_none ~some:answering (Json_rpc.read (Derived.Foreign.taken json))
                    | exception Yojson.Json_error report -> Lwt.return_some (Json_rpc.refusal ~id:(Foreign `Null) ~code:(-32700) report)
                  in
                  Option.fold ~none:Lwt.return_unit
                    ~some:(fun message ->
                      Lwt.catch
                        (fun () -> Lwt_mutex.with_lock writing (fun () -> Lwt_io.write_line output (Yojson.Basic.to_string (Json_rpc.to_json Versioned message))))
                        (fun _ -> Lwt.return_unit))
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

let opened ?documents ?image surface perform = forwarding (answer ?documents ?image surface perform)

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
