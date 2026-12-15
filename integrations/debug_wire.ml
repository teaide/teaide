open Jsonkit.Primitives

(** Why a DAP request got no answer. *)
type error =
  | Closed  (** The connection ended first. *)
  | Refused of { command : string; message : string }  (** The adapter answered with an error; its message. *)
  | Silent of { command : string; seconds : float }  (** No answer in time. *)

(** What an adapter sends unasked: an event, a request the client must answer, or the end of the connection. *)
type incoming =
  | Event of { event : string; body : Derived.Foreign.t }
  | Reverse of { seq : int; command : string; arguments : Derived.Foreign.t }
  | Hangup

(** A request on its way: its sequence number and command. *)
type pending = { seq : int; command : string }

(** Whether the connection still carries messages. *)
type link = Open | Shut

(** One DAP connection, framed with Content-Length headers, read by its own thread. *)
type t = {
  input : Unix.file_descr;
  output : Unix.file_descr;
  lock : Mutex.t;
  writing : Mutex.t;
  mutable next : int;
  mutable link : link;
  answers : (int, (Derived.Foreign.t, string) result) Hashtbl.t;
  abandoned : (int, unit) Hashtbl.t;
}

(** What a DAP message is. *)
type kind =
  | Request_kind [@name "request"]
  | Response_kind [@name "response"]
  | Event_kind [@name "event"]
  | Other_kind of Jsonkit.unknown_variant_case [@catch_all]
[@@deriving json] [@@compact_variants]

(** A request the client sends. *)
type request = { seq : int; kind : kind; [@key "type"] command : string; arguments : Derived.Foreign.t } [@@deriving to_json]

(** The client's answer to an adapter's request: its body, or why it refused. *)
type response = {
  seq : int;
  kind : kind; [@key "type"]
  request_seq : int;
  command : string;
  success : bool;
  body : Derived.Foreign.t option; [@option] [@drop_default]
  message : string option; [@option] [@drop_default]
}
[@@deriving to_json]

(** A message an adapter sends, of any kind. *)
type message = {
  kind : kind option; [@key "type"] [@option]
  seq : int option; [@option]
  request_seq : int option; [@option]
  success : bool option; [@option]
  body : Derived.Foreign.t option; [@option]
  message : string option; [@option]
  event : string option; [@option]
  command : string option; [@option]
  arguments : Derived.Foreign.t option; [@option]
}
[@@deriving of_json]

(** The error an adapter's failed response may carry in its body. *)
type formatted = { format : string option [@option] } [@@deriving of_json]

type refusal = { error : formatted option [@option] } [@@deriving of_json]

let make ~input ~output =
  {
    input;
    output;
    lock = Mutex.create ();
    writing = Mutex.create ();
    next = 1;
    link = Open;
    answers = Hashtbl.create 16;
    abandoned = Hashtbl.create 4;
  }

let numbered t =
  Mutex.protect t.lock (fun () ->
      let seq = t.next in
      t.next <- seq + 1;
      seq)

let write t message =
  let body = Yojson.Basic.to_string message in
  let frame = Printf.sprintf "Content-Length: %d\r\n\r\n%s" (String.length body) body in
  Mutex.protect t.writing (fun () ->
      match Mutex.protect t.lock (fun () -> t.link) with
      | Shut -> ()
      | Open -> ( try ignore (Unix.write_substring t.output frame 0 (String.length frame)) with Unix.Unix_error _ -> ()))

let send t command arguments =
  let seq = numbered t in
  write t (request_to_json { seq; kind = Request_kind; command; arguments = Derived.Foreign.Foreign arguments });
  ({ seq; command } : pending)

let respond t ~seq ~command answer =
  let answered = { seq = numbered t; kind = Response_kind; request_seq = seq; command; success = true; body = None; message = None } in
  write t
    (response_to_json
       (match answer with
       | Ok body -> { answered with body = Some (Derived.Foreign.Foreign body) }
       | Error message -> { answered with success = false; message = Some message }))

let poll t ({ seq; command } : pending) =
  match
    Mutex.protect t.lock (fun () ->
        let answer = Hashtbl.find_opt t.answers seq in
        Hashtbl.remove t.answers seq;
        (answer, t.link))
  with
  | Some (Ok body), _ -> Some (Ok body)
  | Some (Error message), _ -> Some (Error (`Wire (Refused { command; message })))
  | None, Shut -> Some (Error (`Wire Closed))
  | None, Open -> None

let await t (pending : pending) ~seconds =
  let deadline = Unix.gettimeofday () +. seconds in
  let rec wait () =
    match poll t pending with
    | Some answer -> answer
    | None when Unix.gettimeofday () >= deadline ->
        Mutex.protect t.lock (fun () -> Hashtbl.replace t.abandoned pending.seq ());
        Error (`Wire (Silent { command = pending.command; seconds }))
    | None ->
        Thread.delay 0.01;
        wait ()
  in
  wait ()

let request t command arguments ~seconds = await t (send t command arguments) ~seconds

let listen t heard =
  let delivered body =
    let nothing = Derived.Foreign.Foreign `Null in
    match
      match Yojson.Basic.from_string body with
      | exception Yojson.Json_error _ -> Error (`Derived Derived.Misshapen)
      | json -> Derived.Foreign.read message_of_json (Foreign json)
    with
    | Error (`Derived _) -> ()
    | Ok { kind = Some Response_kind; request_seq = Some seq; success; body; message; _ } ->
        let answer =
          match success with
          | Some true -> Ok (Option.value ~default:nothing body)
          | Some false | None ->
              Error
                (Option.value ~default:(Option.value ~default:"" message)
                   (Option.bind body (fun body ->
                        Option.bind (Result.to_option (Derived.Foreign.read refusal_of_json body)) (fun { error } ->
                            Option.bind error (fun { format } -> format)))))
        in
        Mutex.protect t.lock (fun () ->
            match Hashtbl.find_opt t.abandoned seq with
            | Some () -> Hashtbl.remove t.abandoned seq
            | None -> Hashtbl.replace t.answers seq answer)
    | Ok { kind = Some Event_kind; event; body; _ } -> heard (Event { event = Option.value ~default:"" event; body = Option.value ~default:nothing body })
    | Ok { kind = Some Request_kind; seq = Some seq; command; arguments; _ } ->
        heard (Reverse { seq; command = Option.value ~default:"" command; arguments = Option.value ~default:nothing arguments })
    | Ok { kind = Some (Response_kind | Request_kind | Other_kind _) | None; _ } -> ()
  in
  let rec framed unread =
    let rec header i =
      if i + 4 > String.length unread then None
      else if unread.[i] = '\r' && unread.[i + 1] = '\n' && unread.[i + 2] = '\r' && unread.[i + 3] = '\n' then Some i
      else header (i + 1)
    in
    match header 0 with
    | None -> unread
    | Some finish -> (
        let length =
          List.find_map
            (fun line ->
              match String.split_on_char ':' line with
              | [ key; value ] when String.lowercase_ascii (String.trim key) = "content-length" -> int_of_string_opt (String.trim value)
              | _ -> None)
            (String.split_on_char '\n' (String.sub unread 0 finish))
        in
        let start = finish + 4 in
        match length with
        | None -> framed (String.sub unread start (String.length unread - start))
        | Some size when String.length unread < start + size -> unread
        | Some size ->
            delivered (String.sub unread start size);
            framed (String.sub unread (start + size) (String.length unread - start - size)))
  in
  let read () =
    let chunk = Bytes.create 65536 in
    let rec loop unread =
      match Unix.read t.input chunk 0 (Bytes.length chunk) with
      | exception Unix.Unix_error (Unix.EINTR, _, _) -> loop unread
      | exception Unix.Unix_error _ -> ()
      | 0 -> ()
      | count -> loop (framed (unread ^ Bytes.sub_string chunk 0 count))
    in
    loop "";
    Mutex.protect t.writing (fun () ->
        Mutex.protect t.lock (fun () -> t.link <- Shut);
        List.iter (fun descriptor -> try Unix.close descriptor with Unix.Unix_error _ -> ()) (List.sort_uniq compare [ t.input; t.output ]));
    heard Hangup
  in
  ignore (Thread.create read ())
