open Jsonkit.Primitives

module Wire = struct
  type problem = { code : string; said : string; detail : Derived.Foreign.t option; [@option] [@drop_default] } [@@deriving to_json]
  type refused = { refused : problem } [@@deriving to_json]
  type attach = { id : string; title : string } [@@deriving to_json]
  type attached = { attached : attach } [@@deriving to_json]
  type exit = { code : int option } [@@deriving to_json]
  type exited = { exited : exit } [@@deriving to_json]
  type stream_failure = { stream : string } [@@deriving to_json]
  type identified = { id : string } [@@deriving json]
  type opening = { cols : int; rows : int; cwd : string option; [@option] [@drop_default] } [@@deriving to_json]
  type stream = { port : int; key : string } [@@deriving of_json]
  type size = { cols : int; rows : int } [@@deriving of_json]
  type resizing = { resize : size } [@@deriving of_json] [@@disallow_extra_fields]
  type closing = { close : Derived.Foreign.t } [@@deriving of_json] [@@disallow_extra_fields]

  module Read = struct
    open Derived.Lenient
    type problem = { code : string option [@option] } [@@deriving of_json]
  end
end

(** What a socket asks for: a fresh session of a size, or one that already runs. *)
type target = Fresh of { cols : int; rows : int; cwd : string option } | Existing of string

(** Why there is no session to relay. *)
type refusal =
  | Refused of string  (** The terminal integration's error code. *)
  | Untrusted  (** The person has not let TeaIDE run code from this folder. *)
  | Failed of string  (** Its server did not start, and why. *)
  | Unreachable of { said : string; detail : Yojson.Safe.t }

(** Whether a browser was told the session's id: nobody can come back to one that was never told. *)
type acquaintance = Told | Untold

(** What the browser sends as text. *)
type request = Resize of { cols : int; rows : int } | Close | Unknown

let route hub ~path ~query =
  let unreachable error = Unreachable { said = Integration.Hub.said error; detail = (Integration.Hub.error_to_json error :> Yojson.Safe.t) } in
  let call tool arguments =
    Lwt.map
      (function
        | Ok answer -> Ok answer
        | Error (`Client (Integration.Client.Tool_failed { error; _ }) as refusal) -> (
            match Derived.read Wire.Read.problem_of_json error with
            | Ok { code } -> Error (Refused (Option.value ~default:"tool_failed" code))
            | Error _ -> Error (unreachable refusal))
        | Error (`Hub (Integration.Hub.Untrusted _)) -> Error Untrusted
        | Error other -> (
            match Integration.Hub.absent hub ~module_name:(Integration.Hub.module_name "terminal") with
            | Some (Unlinked { report; _ }) -> Error (Failed report)
            | Some (Connecting _ | Switched_off _ | Held _) | None -> Error (unreachable other)))
      (Integration.Hub.call hub ~integration:"terminal" ~tool arguments)
  in
  let serve target socket =
    let open Lwt.Syntax in
    let say json = Collab.Socket.send socket (Collab.Socket.Text (Yojson.Basic.to_string json)) in
    let refused refusal =
      let refused : Wire.problem =
        match refusal with
        | Refused code -> { code; said = code; detail = None }
        | Untrusted -> { code = "untrusted"; said = "TeaIDE has not run anything from this project before."; detail = None }
        | Failed said -> { code = "failed"; said; detail = None }
        | Unreachable { said; detail } -> { code = "unreachable"; said; detail = Some (Derived.Foreign.taken detail) }
      in
      Lwt.map (fun () -> `Ours) (say (Wire.refused_to_json { refused }))
    in
    let acquaintance = ref (match target with Fresh _ -> Untold | Existing _ -> Told) in
    let relay id port key =
      let fd = Stream_socket.opened Unix.PF_INET in
      let input = Lwt_io.of_fd ~mode:Lwt_io.input fd and output = Lwt_io.of_fd ~mode:Lwt_io.output fd in
      let frame kind payload =
        let head = Bytes.create 5 in
        Bytes.set head 0 kind;
        Bytes.set_int32_be head 1 (Int32.of_int (String.length payload));
        Lwt.catch
          (fun () -> Lwt.bind (Lwt_io.write output (Bytes.to_string head ^ payload)) (fun () -> Lwt_io.flush output))
          (function Unix.Unix_error _ -> Lwt.return_unit | other -> Lwt.reraise other)
      in
      let rec downstream () =
        let head = Bytes.create 5 in
        let* () = Lwt_io.read_into_exactly input head 0 5 in
        let payload = Bytes.create (Int32.to_int (Bytes.get_int32_be head 1)) in
        let* () = Lwt_io.read_into_exactly input payload 0 (Bytes.length payload) in
        let text = Bytes.to_string payload in
        match Bytes.get head 0 with
        | 'a' ->
            let* () = say (Wire.attached_to_json { attached = { id; title = text } }) in
            acquaintance := Told;
            downstream ()
        | 'o' -> Lwt.bind (Collab.Socket.send socket (Collab.Socket.Binary text)) downstream
        | 'x' ->
            Lwt.map
              (fun () -> `Ours)
              (say (Wire.exited_to_json { exited = { code = int_of_string_opt text } }))
        | 'u' -> refused (Refused "unknown_session")
        | _ -> downstream ()
      in
      let rec upstream () =
        Lwt.bind (Collab.Socket.receive socket) (function
          | None -> Lwt.return `Theirs
          | Some (Collab.Socket.Binary data) -> Lwt.bind (frame 'i' data) upstream
          | Some (Collab.Socket.Text text) -> (
              let request =
                match Yojson.Safe.from_string text with
                | exception Yojson.Json_error _ -> Unknown
                | json -> (
                    match Derived.read Wire.resizing_of_json json with
                    | Ok { resize = { cols; rows } } -> Resize { cols; rows }
                    | Error _ -> Result.fold ~ok:(fun { Wire.close = _ } -> Close) ~error:(fun _ -> Unknown) (Derived.read Wire.closing_of_json json))
              in
              match request with
              | Resize { cols; rows } -> Lwt.bind (frame 's' (Printf.sprintf "%d %d" cols rows)) upstream
              | Close -> Lwt.bind (call "pty_close" (Wire.identified_to_json { id } :> Yojson.Safe.t)) (fun _ -> upstream ())
              | Unknown -> upstream ()))
      in
      Lwt.finalize
        (fun () ->
          Lwt.catch
            (fun () ->
              let* () = Lwt_unix.connect fd (Unix.ADDR_INET (Unix.inet_addr_loopback, port)) in
              Lwt_unix.setsockopt fd Unix.TCP_NODELAY true;
              let* () = Lwt_io.write output (key ^ " " ^ id ^ "\n") in
              let* () = Lwt_io.flush output in
              Lwt.pick [ downstream (); upstream () ])
            (function
              | Unix.Unix_error (error, _, _) -> refused (Unreachable { said = Unix.error_message error; detail = (Wire.stream_failure_to_json { stream = Unix.error_message error } :> Yojson.Safe.t) })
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
                  Result.fold ~ok:(fun ({ id } : Wire.identified) -> Ok id) ~error:(fun _ -> Error (Unreachable { said = "The terminal answered in another shape."; detail = answer })) (Derived.read Wire.identified_of_json answer)))
            (call "pty_open" (Wire.opening_to_json { cols; rows; cwd } :> Yojson.Safe.t))
    in
    let* ending =
      let* opened = opened in
      match opened with
      | Error refusal -> refused refusal
      | Ok id ->
          Lwt.finalize
            (fun () ->
              let* streamed = call "pty_stream" (Derived.Empty.to_json Derived.Empty.Empty :> Yojson.Safe.t) in
              match streamed with
              | Error refusal -> refused refusal
              | Ok answer -> (
                  match Derived.read Wire.stream_of_json answer with
                  | Ok { port; key } -> relay id port key
                  | Error _ -> refused (Unreachable { said = "The terminal answered in another shape."; detail = answer })))
            (fun () ->
              match !acquaintance with
              | Told -> Lwt.return_unit
              | Untold -> Lwt.map ignore (call "pty_close" (Wire.identified_to_json { id } :> Yojson.Safe.t)))
    in
    match ending with `Ours -> Collab.Socket.close socket Collab.Socket.Done | `Theirs -> Lwt.return_unit
  in
  let prefix = "/pty/" in
  Option.map serve
    (if String.starts_with ~prefix path then
       match String.sub path (String.length prefix) (String.length path - String.length prefix) with
       | "new" ->
           let number key fallback = Option.value ~default:fallback (Option.bind (List.assoc_opt key query) int_of_string_opt) in
           Some (Fresh { cols = number "cols" 120; rows = number "rows" 30; cwd = Option.bind (List.find_map (function "cwd", value -> Some value | _ -> None) query) (function "" -> None | cwd -> Some cwd) })
       | id when id <> "" && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_' -> true | _ -> false) id -> Some (Existing id)
       | _ -> None
     else None)
