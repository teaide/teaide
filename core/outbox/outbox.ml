type failure = Unsubscribed | Undelivered of string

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
    | `Assoc entries ->
        List.filter_map
          (fun (id, json) ->
            Option.bind (Result.to_option (Push.Subscription.parse ?also json)) (fun subscription ->
                if List.mem (Protocol.Device_id id) gone then None else Some (Protocol.Device_id id, subscription)))
          entries
    | _ -> []
  in
  { log; session; file; keys; subject; also; subscriptions }

let key t = Lwt.map (Result.map (fun (keys, kept) -> (Push.Vapid.public_key keys, kept))) (Push.Keys.get t.keys)

let save t =
  let temporary = t.file ^ ".tmp" in
  try
    List.iter
      (fun folder -> try Unix.mkdir folder 0o700 with Unix.Unix_error (Unix.EEXIST, _, _) -> ())
      [ Filename.dirname (Filename.dirname t.file); Filename.dirname t.file ];
    Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 temporary (fun channel ->
        Out_channel.output_string channel
          (Yojson.Safe.to_string
             (`Assoc (List.map (fun (Protocol.Device_id id, subscription) -> (id, Push.Subscription.to_json subscription)) t.subscriptions))));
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
          | Error (`Delivery (Push.Delivery.Refused { status; reason })) -> Error (`Outbox (Undelivered (Printf.sprintf "status %d: %s" status reason)))
          | Error (`Delivery (Push.Delivery.Unreachable reason)) -> Error (`Outbox (Undelivered reason))
          | Error (`Message (Push.Message.Too_long length)) -> Error (`Outbox (Undelivered (Printf.sprintf "%d bytes do not fit one message" length))))
        (Lwt.bind (Push.Keys.get t.keys) (function
           | Ok (keys, _) -> Push.Delivery.send keys ~subject:t.subject ~urgency ~ttl:86_400 subscription (Yojson.Safe.to_string payload)
           | Error (`Keys (Push.Keys.Unreadable reason | Unwritable reason)) -> Lwt.return_error (`Delivery (Push.Delivery.Unreachable ("the push key: " ^ reason)))
           | Error (`Keychain error) ->
               Lwt.return_error (`Delivery (Push.Delivery.Unreachable ("the Keychain: " ^ Yojson.Safe.to_string (Integration.Keychain.json_of_error error)))))))
    (List.assoc_opt device t.subscriptions)

let test t ~device =
  deliver t device ~urgency:Push.Delivery.Normal
    (`Assoc [ ("title", `String "TeaIDE"); ("body", `String "Notifications reach this device."); ("tag", `String "teaide-test"); ("target", `Null) ])

let run t =
  let pushed : Protocol.notice_kind list = [ About_question; About_consent; About_diff; About_conflict; About_failure; About_goal_end; About_answer ] in
  let message events (notice : Assist.Notice.t) =
    let json = match Assist.Notice.json events [ notice ] with `List [ json ] -> json | _ -> `Null in
    let at fields =
      List.fold_left (fun json name -> match json with `Assoc pairs -> Option.value ~default:`Null (List.assoc_opt name pairs) | _ -> `Null) json fields
    in
    let text fields = match at fields with `String said -> Some (List.hd (String.split_on_char '\n' said)) | _ -> None in
    let detail =
      match (at [ "detail" ], text [ "detail"; "integration" ], text [ "detail"; "tool" ], text [ "detail"; "tag" ]) with
      | `String said, _, _, _ -> List.hd (String.split_on_char '\n' said)
      | `Assoc _, Some integration, Some tool, _ -> "Allow " ^ integration ^ "." ^ tool ^ "?"
      | `Assoc _, _, _, Some tag -> tag
      | `List files, _, _, _ -> "In " ^ String.concat ", " (List.filter_map (function `String file -> Some file | _ -> None) files)
      | _ -> ""
    in
    let title, urgency =
      match Assist.Notice.kind notice.about with
      | About_question -> ("An agent asks you", Push.Delivery.High)
      | About_consent -> (Option.value ~default:"Your consent is asked" (text [ "said" ]), Push.Delivery.High)
      | About_diff -> ("A diff to review", Push.Delivery.High)
      | About_conflict -> ("A merge conflict", Push.Delivery.High)
      | About_finish -> ("An agent finished", Push.Delivery.Normal)
      | About_failure -> ("An agent failed", Push.Delivery.Normal)
      | About_goal_end -> ("A goal ended", Push.Delivery.Normal)
      | About_answer -> ("Your question is answered", Push.Delivery.Normal)
    in
    let body =
      match (Assist.Notice.kind notice.about, text [ "agent"; "task" ], text [ "goal"; "text" ]) with
      | About_goal_end, _, Some goal -> goal ^ " · " ^ String.map (function '_' -> ' ' | c -> c) detail
      | _, Some task, _ -> detail ^ " · " ^ task
      | _ -> detail
    in
    let clipped = if String.length body > 300 then String.sub body 0 297 ^ "..." else body in
    ( `Assoc
        [
          ("title", `String title);
          ("body", `String clipped);
          ("tag", `String (Printf.sprintf "teaide-%d" notice.seq));
          ("target", at [ "target" ]);
          ("seq", `Int notice.seq);
        ],
      urgency )
  in
  let rec follow seq =
    Lwt.bind (Log.after t.log seq) (fun events ->
        List.iter (fun (event : Protocol.event) -> match event.body with Device_revoked { device; _ } -> drop t device Revoked | _ -> ()) events;
        let all = Log.since t.log 0 in
        let fresh = List.rev (List.filter (fun (notice : Assist.Notice.t) -> notice.seq > seq) (Assist.Notice.feed all)) in
        let sends =
          List.concat_map
            (fun (notice : Assist.Notice.t) ->
              let kind = Assist.Notice.kind notice.about in
              List.filter_map
                (fun (Protocol.Device_id id as device, _) ->
                  match (List.mem kind pushed, Assist.Viewer.wanted (Assist.Viewer.fold ~viewer:("device:" ^ id) all) kind) with
                  | true, Notify_on ->
                      Some
                        (fun () ->
                          let payload, urgency = message all notice in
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
