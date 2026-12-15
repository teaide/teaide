open Jsonkit.Primitives
open Lwt.Syntax

type t = { port : int; token : string }
type refusal = Not_loopback of string | No_token of string

let of_address address ~token =
  let rest = match String.starts_with ~prefix:"http://" address with true -> String.sub address 7 (String.length address - 7) | false -> address in
  let authority, query =
    match String.index_opt rest '/' with
    | Some at -> (String.sub rest 0 at, String.sub rest at (String.length rest - at))
    | None -> (rest, "")
  in
  let queried =
    Option.bind (String.index_opt query '?') (fun at ->
        List.find_map
          (fun pair -> match String.split_on_char '=' pair with [ "token"; value ] -> Some value | _ -> None)
          (String.split_on_char '&' (String.sub query (at + 1) (String.length query - at - 1))))
  in
  match String.split_on_char ':' authority with
  | [ ("127.0.0.1" | "localhost"); port ] ->
      Option.fold (int_of_string_opt port) ~none:(Error (Not_loopback address)) ~some:(fun port ->
          Option.fold (Option.fold ~none:queried ~some:Option.some token) ~none:(Error (No_token address)) ~some:(fun token -> Ok { port; token }))
  | _ -> Error (Not_loopback address)

let explained = function
  | Not_loopback address -> address ^ " is not a core on this computer: give http://127.0.0.1:PORT, as teaide open prints it"
  | No_token address -> address ^ " carries no token: give --token, the owner's from teaide open or a member's from their invite link"

(** How Cursor's settings start a server. *)
type started = { command : string; args : string list } [@@deriving to_json]

(** The servers of Cursor's settings. *)
type servers = { teaide : started } [@@deriving to_json]

(** Cursor's settings that add TeaIDE. *)
type cursor = { mcp_servers : servers [@key "mcpServers"] } [@@deriving to_json]

(** The lines that set up each client. *)
type setup = { claude_code : string; codex : string; cursor : string } [@@deriving to_json]

(** What a client needs to reach the endpoint. *)
type reach = { endpoint : string; authorization : string; setup : setup } [@@deriving to_json]

let shown t ~project =
  let flags = Option.fold ~none:"" ~some:(fun project -> " --project " ^ Filename.quote project) project in
  (reach_to_json
     {
       endpoint = Printf.sprintf "http://127.0.0.1:%d/mcp" t.port;
       authorization = "Bearer " ^ t.token;
       setup =
         {
           claude_code = "claude mcp add teaide -- teaide mcp" ^ flags;
           codex =
             Printf.sprintf "[mcp_servers.teaide]\ncommand = \"teaide\"\nargs = [\"mcp\"%s]"
               (Option.fold ~none:"" ~some:(fun project -> ", \"--project\", " ^ Yojson.Basic.to_string (string_to_json project)) project);
           cursor =
             Yojson.Basic.to_string
               (cursor_to_json { mcp_servers = { teaide = { command = "teaide"; args = "mcp" :: Option.fold ~none:[] ~some:(fun project -> [ "--project"; project ]) project } } });
         };
     }
    :> Yojson.Safe.t)

let bridged t =
  let session = ref None in
  let written = Lwt_mutex.create () in
  let emit line = Lwt_mutex.with_lock written (fun () -> Lwt.bind (Lwt_io.write_line Lwt_io.stdout line) (fun () -> Lwt_io.flush Lwt_io.stdout)) in
  let opened verb body =
    let* input, output = Lwt_io.open_connection (Unix.ADDR_INET (Unix.inet_addr_loopback, t.port)) in
    let headers =
      [ ("Host", Printf.sprintf "127.0.0.1:%d" t.port); ("Authorization", "Bearer " ^ t.token); ("Accept", "application/json, text/event-stream"); ("Connection", "close") ]
      @ Option.fold ~none:[] ~some:(fun id -> [ ("Mcp-Session-Id", id) ]) !session
      @ Option.fold ~none:[] ~some:(fun body -> [ ("Content-Type", "application/json"); ("Content-Length", string_of_int (String.length body)) ]) body
    in
    let* () =
      Lwt_io.write output
        (Printf.sprintf "%s /mcp HTTP/1.1\r\n%s\r\n%s" verb (String.concat "" (List.map (fun (key, value) -> key ^ ": " ^ value ^ "\r\n") headers)) (Option.value ~default:"" body))
    in
    let* () = Lwt_io.flush output in
    let* status = Lwt_io.read_line input in
    let rec headed found =
      let* line = Lwt_io.read_line input in
      match String.trim line with
      | "" -> Lwt.return found
      | line ->
          headed
            (Option.fold ~none:found
               ~some:(fun at -> (String.lowercase_ascii (String.sub line 0 at), String.trim (String.sub line (at + 1) (String.length line - at - 1))) :: found)
               (String.index_opt line ':'))
    in
    let* found = headed [] in
    Lwt.return (status, found, input, output)
  in
  let followed () =
    Lwt.catch
      (fun () ->
        let* _, _, input, _ = opened "GET" None in
        let rec read () =
          let* line = Lwt_io.read_line_opt input in
          match line with
          | None -> Lwt.return_unit
          | Some line when String.starts_with ~prefix:"data:" line -> Lwt.bind (emit (String.trim (String.sub line 5 (String.length line - 5)))) read
          | Some _ -> read ()
        in
        read ())
      (fun _ -> Lwt.return_unit)
  in
  let posted line =
    let* status, found, input, output = opened "POST" (Some line) in
    let* text = Lwt_io.read input in
    let* () = Lwt.join [ Lwt_io.close input; Lwt_io.close output ] in
    (match (!session, List.find_map (function "mcp-session-id", value -> Some value | _ -> None) found) with
    | None, Some id ->
        session := Some id;
        Lwt.async followed
    | Some _, _ | None, None -> ());
    match (String.split_on_char ' ' status, String.trim text) with
    | _, "" -> Lwt.return_unit
    | _ :: "200" :: _, text -> emit text
    | _, text ->
        Option.fold ~none:Lwt.return_unit
          ~some:(fun id -> emit (Yojson.Basic.to_string (Json_rpc.to_json Versioned (Json_rpc.refusal ~id ~code:(-32603) (String.trim status ^ " " ^ text)))))
          (Option.bind (Json_rpc.parsed line) (function Json_rpc.Request { id; _ } | Answer { id; _ } | Refusal { id; _ } -> Some id | Notification _ -> None))
  in
  let rec served () =
    let* line = Lwt_io.read_line_opt Lwt_io.stdin in
    match Option.map String.trim line with
    | None -> Lwt.return_unit
    | Some "" -> served ()
    | Some line ->
        let sent =
          Lwt.catch
            (fun () -> posted line)
            (fun error -> Lwt.map ignore (Lwt_io.eprintf "teaide mcp: the core did not answer: %s\n%!" (Printexc.to_string error)))
        in
        Lwt.bind (match !session with None -> sent | Some _ -> Lwt.return (Lwt.async (fun () -> sent))) served
  in
  served ()
