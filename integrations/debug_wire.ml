(** Why a DAP request got no answer. *)
type error =
  | Closed  (** The connection ended first. *)
  | Refused of { command : string; message : string }  (** The adapter answered with an error; its message. *)
  | Silent of { command : string; seconds : float }  (** No answer in time. *)

(** What an adapter sends unasked: an event, a request the client must answer, or the end of the connection. *)
type incoming =
  | Event of { event : string; body : Yojson.Safe.t }
  | Reverse of { seq : int; command : string; arguments : Yojson.Safe.t }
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
  answers : (int, (Yojson.Safe.t, string) result) Hashtbl.t;
  abandoned : (int, unit) Hashtbl.t;
}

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

let write t fields =
  let body = Yojson.Safe.to_string (`Assoc fields) in
  let frame = Printf.sprintf "Content-Length: %d\r\n\r\n%s" (String.length body) body in
  Mutex.protect t.writing (fun () ->
      match Mutex.protect t.lock (fun () -> t.link) with
      | Shut -> ()
      | Open -> ( try ignore (Unix.write_substring t.output frame 0 (String.length frame)) with Unix.Unix_error _ -> ()))

let send t command arguments =
  let seq = numbered t in
  write t [ ("seq", `Int seq); ("type", `String "request"); ("command", `String command); ("arguments", arguments) ];
  { seq; command }

let respond t ~seq ~command answer =
  write t
    ([ ("seq", `Int (numbered t)); ("type", `String "response"); ("request_seq", `Int seq); ("command", `String command) ]
    @ match answer with Ok body -> [ ("success", `Bool true); ("body", body) ] | Error message -> [ ("success", `Bool false); ("message", `String message) ])

let poll t { seq; command } =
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

let await t pending ~seconds =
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
    match Yojson.Safe.from_string body with
    | exception Yojson.Json_error _ -> ()
    | message -> (
        let member key = Lsp_json.member key message in
        match (Lsp_json.text (member "type"), Lsp_json.number (member "seq")) with
        | "response", _ ->
            Option.iter
              (fun seq ->
                let answer =
                  match member "success" with
                  | `Bool true -> Ok (member "body")
                  | _ ->
                      Error
                        (Option.value ~default:(Lsp_json.text (member "message"))
                           (Option.map Lsp_json.text (Lsp_json.present (Lsp_json.member "format" (Lsp_json.member "error" (member "body"))))))
                in
                Mutex.protect t.lock (fun () ->
                    match Hashtbl.find_opt t.abandoned seq with
                    | Some () -> Hashtbl.remove t.abandoned seq
                    | None -> Hashtbl.replace t.answers seq answer))
              (Lsp_json.number (member "request_seq"))
        | "event", _ -> heard (Event { event = Lsp_json.text (member "event"); body = member "body" })
        | "request", Some seq -> heard (Reverse { seq; command = Lsp_json.text (member "command"); arguments = member "arguments" })
        | _ -> ())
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
