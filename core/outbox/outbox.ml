open Jsonkit.Primitives

type failure = Unsubscribed | Undelivered of string

(** A push's message, as the service worker reads it. *)
type payload = {
  title : string;
  body : string;
  tag : string;
  target : Assist.Notice.Shown.target option;
  seq : int option; [@option] [@drop_default]
}
[@@deriving to_json]

type t = {
  log : Log.t;
  session : Protocol.session_id;
  file : string;
  keys : Push.Keys.t;
  subject : string;
  also : string option;
  mutable subscriptions : (Protocol.device_id * Push.Subscription.t) list;
}

let create ~log ~session ~dir ~keys ~subject ~also =
  let file = List.fold_left Filename.concat dir [ ".teaide"; "push"; "subscriptions.json" ] in
  let gone = List.filter_map (fun (event : Protocol.event) -> match event.body with Device_revoked { device; _ } -> Some device | _ -> None) (Log.since log 0) in
  let subscriptions =
    match Yojson.Safe.from_file file with
    | exception (Sys_error _ | Yojson.Json_error _) -> []
    | json ->
        match Derived.read (Derived.Keyed.of_json Derived.Foreign.of_json) json with
        | Error _ -> []
        | Ok (Derived.Keyed.Keyed entries) ->
            List.filter_map
              (fun (id, json) ->
                Option.bind (Result.to_option (Push.Subscription.parse ?also (Derived.Foreign.given json))) (fun subscription ->
                    if List.mem (Protocol.Device_id id) gone then None else Some (Protocol.Device_id id, subscription)))
              entries

  in
  { log; session; file; keys; subject; also; subscriptions }

let key t = Lwt.map (Result.map (fun (keys, kept) -> (Push.Vapid.public_key keys, kept))) (Push.Keys.get t.keys)

let save t =
  let temporary = t.file ^ ".tmp" in
  try
    List.iter
      (fun folder -> try Unix.mkdir folder 0o700 with Unix.Unix_error (Unix.EEXIST, _, _) -> ())
      [ Filename.dirname (Filename.dirname t.file); Filename.dirname t.file ];
    let entries = List.map (fun (Protocol.Device_id id, subscription) -> (id, Derived.Foreign.taken (Push.Subscription.to_json subscription))) t.subscriptions in
    Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 temporary (fun channel ->
        Out_channel.output_string channel (Yojson.Basic.to_string (Derived.Keyed.to_json Derived.Foreign.to_json (Derived.Keyed.Keyed entries))));
    Unix.chmod temporary 0o600;
    Unix.rename temporary t.file
  with Sys_error reason | Unix.Unix_error (_, reason, _) -> prerr_endline ("teaide: push subscriptions were not saved: " ^ reason)

let drop t device ending =
  match List.assoc_opt device t.subscriptions with
  | None -> ()
  | Some _ ->
      t.subscriptions <- List.remove_assoc device t.subscriptions;
      save t;
      ignore (Log.append t.log ~session:t.session (Push_unsubscribed { device; ending }))

let subscribe t ~device json =
  Result.map
    (fun subscription ->
      match List.assoc_opt device t.subscriptions with
      | Some known when Push.Subscription.to_json known = Push.Subscription.to_json subscription -> ()
      | Some _ | None ->
          t.subscriptions <- (device, subscription) :: List.remove_assoc device t.subscriptions;
          save t;
          ignore (Log.append t.log ~session:t.session (Push_subscribed { device })))
    (Push.Subscription.parse ?also:t.also json)

let unsubscribe t ~device ~endpoint =
  Option.iter
    (fun subscription -> if String.equal (Push.Subscription.endpoint subscription) endpoint then drop t device Turned_off)
    (List.assoc_opt device t.subscriptions)

let deliver t device ~urgency payload =
  Option.fold
    ~none:(Lwt.return (Error (`Outbox Unsubscribed)))
    ~some:(fun subscription ->
      Lwt.map
        (function
          | Ok () -> Ok ()
          | Error (`Delivery Push.Delivery.Gone) ->
              drop t device Expired;
              Error (`Outbox (Undelivered "the push service no longer knows this subscription"))
          | Error (`Delivery (Push.Delivery.Refused { status; reason })) -> Error (`Outbox (Undelivered (Printf.sprintf "status %d: %s" (Status.code status) reason)))
          | Error (`Delivery (Push.Delivery.Unreachable reason)) -> Error (`Outbox (Undelivered reason))
          | Error (`Message (Push.Message.Too_long length)) -> Error (`Outbox (Undelivered (Printf.sprintf "%d bytes do not fit one message" length))))
        (Lwt.bind (Push.Keys.get t.keys) (function
           | Ok (keys, _) -> Push.Delivery.send keys ~subject:t.subject ~urgency ~ttl:86_400 subscription (Yojson.Basic.to_string (payload_to_json payload))
           | Error (`Keys (Push.Keys.Unreadable reason | Unwritable reason)) -> Lwt.return_error (`Delivery (Push.Delivery.Unreachable ("the push key: " ^ reason)))
           | Error (`Keychain error) ->
               Lwt.return_error (`Delivery (Push.Delivery.Unreachable ("the Keychain: " ^ Yojson.Basic.to_string (Integration.Keychain.error_to_json error)))))))
    (List.assoc_opt device t.subscriptions)

let test t ~device =
  deliver t device ~urgency:Push.Delivery.Normal
    { title = "TeaIDE"; body = "Notifications reach this device."; tag = "teaide-test"; target = None; seq = None }

let announce t ~title ~body ~tag =
  Lwt_list.iter_p
    (fun (device, _) -> Lwt.map ignore (deliver t device ~urgency:Push.Delivery.Normal { title; body; tag; target = None; seq = None }))
    t.subscriptions

let run t =
  let pushed : Protocol.notice_kind list = [ About_question; About_consent; About_diff; About_conflict; About_failure; About_goal_end; About_answer ] in
  let message (notice : Assist.Notice.Shown.t) =
    let first_line text = List.hd (String.split_on_char '\n' text) in
    let words name = String.map (function '_' -> ' ' | c -> c) name in
    let detail =
      match notice.detail with
      | Said said -> first_line said
      | Called { integration; tool } -> "Allow " ^ integration ^ "." ^ tool ^ "?"
      | In_files files -> "In " ^ String.concat ", " files
      | Goal_ending ending -> Protocol.goal_ending_name ending
      | Faulted fault -> Protocol.agent_fault_name fault
    in
    let title, urgency =
      match notice.kind with
      | About_question -> ("An agent asks you", Push.Delivery.High)
      | About_consent -> (Option.fold ~none:"Your consent is asked" ~some:first_line notice.said, Push.Delivery.High)
      | About_diff -> ("A diff to review", Push.Delivery.High)
      | About_conflict -> ("A merge conflict", Push.Delivery.High)
      | About_finish -> ("An agent finished", Push.Delivery.Normal)
      | About_failure -> ("An agent failed", Push.Delivery.Normal)
      | About_goal_end -> ("A goal ended", Push.Delivery.Normal)
      | About_answer -> ("Your question is answered", Push.Delivery.Normal)
    in
    let body =
      match (notice.kind, Option.bind notice.agent (fun agent -> agent.task), Option.bind notice.goal (fun goal -> goal.text)) with
      | About_goal_end, _, Some goal -> first_line goal ^ " · " ^ words detail
      | _, Some task, _ -> detail ^ " · " ^ first_line task
      | _ -> detail
    in
    let clipped = if String.length body > 300 then String.sub body 0 297 ^ "..." else body in
    ({ title; body = clipped; tag = Printf.sprintf "teaide-%d" notice.seq; target = Some notice.target; seq = Some notice.seq }, urgency)
  in
  let rec follow seq =
    Lwt.bind (Log.after t.log seq) (fun events ->
        List.iter (fun (event : Protocol.event) -> match event.body with Device_revoked { device; _ } -> drop t device Revoked | _ -> ()) events;
        let all = Log.since t.log 0 in
        let fresh = Assist.Notice.shown all (List.rev (List.filter (fun (notice : Assist.Notice.t) -> notice.seq > seq) (Assist.Notice.feed all))) in
        let sends =
          List.concat_map
            (fun (notice : Assist.Notice.Shown.t) ->
              List.filter_map
                (fun (Protocol.Device_id id as device, _) ->
                  match (List.mem notice.kind pushed, Assist.Viewer.wanted (Assist.Viewer.fold ~viewer:("device:" ^ id) all) notice.kind) with
                  | true, Notify_on ->
                      Some
                        (fun () ->
                          let payload, urgency = message notice in
                          Lwt.map ignore (deliver t device ~urgency payload))
                  | _ -> None)
                t.subscriptions)
            fresh
        in
        Lwt.bind
          (Lwt_list.iter_s (fun send -> Lwt.catch send (fun failure -> Lwt.return (prerr_endline ("teaide: a push was not sent: " ^ Printexc.to_string failure)))) sends)
          (fun () -> follow (seq + List.length events)))
  in
  follow (Log.last t.log)
