module Text = struct
  type t = string
  type refusal = Empty | Too_long

  let of_string text =
    match String.trim text with
    | "" -> Error (`Text Empty)
    | text when String.length text > 16_384 -> Error (`Text Too_long)
    | text -> Ok text
end

(** Where a thread stands. *)
type standing = Open | Resolved

type refusal = Unknown_thread | Resolved_thread
type t = { log : Log.t; session : Protocol.session_id; threads : (string, Protocol.target * standing) Hashtbl.t }

let create log ~session =
  let threads = Hashtbl.create 16 in
  List.iter
    (fun (event : Protocol.event) ->
      match event.body with
      | Comment_added { comment = Comment_id id; thread = None; target; _ } -> Hashtbl.replace threads id (target, Open)
      | Thread_resolved { thread = Comment_id id; _ } ->
          Option.iter (fun (target, _) -> Hashtbl.replace threads id (target, Resolved)) (Hashtbl.find_opt threads id)
      | _ -> ())
    (Log.since log 0);
  { log; session; threads }

let added t ~author ~thread target text =
  let id = Printf.sprintf "c%d" (Log.last t.log + 1) in
  ignore
    (Log.append t.log ~session:t.session
       (Protocol.Comment_added { comment = Comment_id id; thread; target; author; text }));
  id

let start t ~author target text = Hashtbl.replace t.threads (added t ~author ~thread:None target text) (target, Open)

let opened t (Protocol.Comment_id id) =
  match Hashtbl.find_opt t.threads id with
  | Some (target, Open) -> Ok target
  | Some (_, Resolved) -> Error (`Thread Resolved_thread)
  | None -> Error (`Thread Unknown_thread)

let reply t ~author thread text =
  Result.map (fun target -> ignore (added t ~author ~thread:(Some thread) target text)) (opened t thread)

let resolve t ~by (Protocol.Comment_id id as thread) =
  Result.map
    (fun target ->
      ignore (Log.append t.log ~session:t.session (Protocol.Thread_resolved { thread; by }));
      Hashtbl.replace t.threads id (target, Resolved))
    (opened t thread)
