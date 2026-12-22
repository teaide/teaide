open QCheck2

let scratch = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "pbt-clips-%d" (Unix.getpid ()))
let () = try Unix.mkdir scratch 0o700 with Unix.Unix_error (Unix.EEXIST, _, _) -> ()
let session = Protocol.Session_id "s"
let widget = Protocol.Widget_id "VoiceRecorder"
let idchar = Gen.oneof_list (List.init 26 (fun i -> Char.chr (97 + i)) @ [ '0'; '7'; '9'; '-' ])
let id_text = Gen.map (fun rest -> "clip-" ^ rest) Gen.(string_size ~gen:idchar (int_range 1 59))
let id = Gen.map (fun text -> Option.get (Clips.Clip.Id.of_string text)) id_text
let clip = Gen.map3 (fun id count recorded -> Clips.Clip.make ~id ~duration:(Duration.of_ms count) ~recorded:(Instant.of_seconds recorded)) id Gen.(int_range 0 900_000) Gen.(float_range 0. 2e9)

let move ids =
  Gen.(
    oneof_list ids >>= fun id ->
    oneof
      [
        return (Clips.Recorder.Asked id);
        return (Clips.Recorder.Allowed id);
        return (Clips.Recorder.Declined id);
        return (Clips.Recorder.Opened id);
        map (fun count -> Clips.Recorder.Saved (Clips.Clip.make ~id ~duration:(Clips.Clip.of_pcm count) ~recorded:(Instant.of_seconds 0.))) (int_range 0 64000);
        return (Clips.Recorder.Failed { clip = id; report = "no microphone" });
        return (Clips.Recorder.Deleted id);
      ])

let moves = Gen.(list_size (int_range 2 3) id >>= fun ids -> list_size (int_range 0 40) (move ids))

let walked moves =
  List.rev
    (snd
       (List.fold_left
          (fun (state, steps) move -> Result.fold ~ok:(fun next -> (next, (state, move, Some next) :: steps)) ~error:(fun _ -> (state, (state, move, None) :: steps)) (Clips.Recorder.moved state move))
          (Clips.Recorder.idle, []) moves))

let same one other = Clips.Clip.Id.equal one other

let () =
  let count = Pbt.count 300 in
  Pbt.run
    [
      Test.make ~name:"clips: an id of clip- and lowercase letters, digits and hyphens reads back as it was" ~count id_text (fun text ->
          Option.map Clips.Clip.Id.to_string (Clips.Clip.Id.of_string text) = Some text
          && Option.map Clips.Clip.Id.to_string (Clips.Clip.Id.of_protocol (Protocol.Clip_id text)) = Some text);
      Test.make ~name:"clips: a bare clip-, one over 64, a dictation's UUID or one with any other character is no id" ~count
        Gen.(pair id_text (oneof_list [ "A"; "_"; "/"; "."; " "; "é"; "\000" ]))
        (fun (text, bad) ->
          Clips.Clip.Id.of_string "clip-" = None
          && Clips.Clip.Id.of_string ("clip-" ^ String.make 60 'a') = None
          && Clips.Clip.Id.of_string "3f2a9c1e-7b4d-4e8a-9c2f-1a2b3c4d5e6f" = None
          && Clips.Clip.Id.of_string (text ^ bad) = None
          && Clips.Clip.Id.of_string (bad ^ text) = None);
      Test.make ~name:"clips: a fresh id is an id and differs from the last" ~count:(Pbt.count 50) Gen.unit (fun () ->
          let one = Clips.Clip.Id.fresh () and other = Clips.Clip.Id.fresh () in
          Clips.Clip.Id.of_string (Clips.Clip.Id.to_string one) <> None && not (same one other));
      Test.make ~name:"clips: a duration is never negative" ~count Gen.(int_range (-100000) 100000) (fun count ->
          Duration.to_ms (Duration.of_ms count) = max 0 count && Duration.to_ms (Clips.Clip.of_pcm count) >= 0);
      Test.make ~name:"clips: what a widget reads of its recorder and clips survives JSON" ~count
        Gen.(pair clip (int_range 0 6))
        (fun (clip, pick) ->
          let held = Clips.Wire.of_clip widget clip in
          let recorder =
            List.nth [ Clips.Wire.Idle; Asking; Recording { milliseconds = held.milliseconds }; Stopped held; Denied; Unavailable { report = "no \"mic\"" }; Idle ] pick
          in
          Derived.parsed Clips.Wire.clip_of_json (Yojson.Basic.to_string (Clips.Wire.clip_to_json held)) = Ok held
          && Derived.parsed Clips.Wire.recorder_of_json (Yojson.Basic.to_string (Clips.Wire.recorder_to_json recorder)) = Ok recorder);
      Test.make ~name:"clips: the recorder takes no move that does not fit, and each it takes goes where it should" ~count moves (fun moves ->
          List.for_all
            (fun ((before : Clips.Recorder.t), (move : Clips.Recorder.move), (after : Clips.Recorder.t option)) ->
              match (move, before, after) with
              | Declined id, Asking asked, Some (Denied denied) -> same asked id && same denied id
              | Allowed id, Asking asked, Some (Opening opening) -> same asked id && same opening id
              | Opened id, Opening opening, Some (Recording recording) -> same opening id && same recording id
              | Saved clip, Recording recording, Some (Stopped saved) -> same recording clip.id && saved = clip
              | Asked id, (Idle | Opening _ | Stopped _ | Denied _ | Unavailable _), Some (Asking asked) -> same asked id
              | Failed { clip; _ }, (Asking at | Opening at | Recording at), Some (Unavailable failed) -> same at clip && same failed.clip clip
              | Deleted id, Stopped saved, Some Idle -> same saved.id id
              | Deleted id, Stopped saved, Some next -> (not (same saved.id id)) && next = before
              | Deleted _, (Idle | Asking _ | Opening _ | Recording _ | Denied _ | Unavailable _), Some next -> next = before
              | (Asked _ | Allowed _ | Declined _ | Opened _ | Saved _ | Failed _), _, Some _ -> false
              | Deleted _, _, None -> false
              | (Asked _ | Allowed _ | Declined _ | Opened _ | Saved _ | Failed _), _, None -> true)
            (walked moves));
      Test.make ~name:"clips: a denied clip is never captured or saved until it is asked again" ~count moves (fun moves ->
          let rec after_deny denied = function
            | [] -> true
            | (_, Clips.Recorder.Asked _, Some _) :: rest -> after_deny None rest
            | (_, move, Some next) :: rest -> (
                match (denied, move, next) with
                | Some _, (Clips.Recorder.Opened _ | Saved _), _ -> false
                | _, Declined id, Clips.Recorder.Denied _ -> after_deny (Some id) rest
                | _ -> after_deny denied rest)
            | (_, _, None) :: rest -> after_deny denied rest
          in
          after_deny None (walked moves));
      Test.make ~name:"clips: a captured clip is saved on the widget's shelf and plays only at its signed address" ~count:(Pbt.count 30)
        Gen.(triple id (list_size (int_range 1 5) (string_size ~gen:char (int_range 0 400))) (oneof_list [ `Allowed; `Denied ]))
        (fun (id, pieces, answer) ->
          let dir = Filename.concat scratch (Clips.Clip.Id.to_string (Clips.Clip.Id.fresh ())) in
          Unix.mkdir dir 0o700;
          let log = Result.get_ok (Log.open_ ~dir) in
          let clip = Clips.Clip.Id.to_protocol id in
          let config = Filename.concat dir "config" in
          let captured step = Option.value ~default:(Error (Protocol.Owner_only)) (Clips.Takes.captured log ~session ~config ~take:(Clips.Clip.Id.to_string id) step) in
          let refused = function Error (Protocol.Clip_refused _) -> true | Ok () | Error _ -> false in
          ignore
            (Log.append log ~session
               (Consent_asked { consent = Consent_id "c"; asker = For_widget widget; call = Microphone_call { clip }; steered = None; reach = None; said = None; control = None; binds = None; question = None }));
          let early = refused (captured Take_start) in
          ignore (Log.append log ~session (Consent_answered { consent = Consent_id "c"; grant = (match answer with `Allowed -> Once | `Denied -> Deny); by = None }));
          early
          && Clips.Takes.captured log ~session ~config ~take:"3f2a9c1e-7b4d-4e8a-9c2f-1a2b3c4d5e6f" Take_start = None
          &&
          match answer with
          | `Denied -> refused (captured Take_start) && refused (captured (Take_chunk { number = 0; pcm = "" })) && Clips.Shelf.listed (Option.get (Clips.Shelf.of_widget ~config widget)) = []
          | `Allowed -> (
              captured Take_start = Ok ()
              && List.for_all (fun ok -> ok) (List.mapi (fun number piece -> captured (Take_chunk { number; pcm = Base64.encode_string piece }) = Ok ()) pieces)
              && captured (Take_finish { chunks = List.length pieces }) = Ok ()
              && refused (captured (Take_chunk { number = 0; pcm = "" }))
              &&
              let address = Clips.Shelf.address widget id in
              let path, key = match String.split_on_char '?' address with [ path; query ] -> ("/" ^ path, String.sub query 4 (String.length query - 4)) | _ -> ("", "") in
              let pcm = String.concat "" pieces in
              match (Clips.Shelf.served ~config ~path ~key, Clips.Shelf.served ~config ~path ~key:(String.make 64 '0')) with
              | Ok played, Error `Forbidden ->
                  String.length played = 44 + String.length pcm
                  && String.sub played 44 (String.length pcm) = pcm
                  && List.map (fun (kept : Clips.Clip.t) -> Clips.Clip.Id.to_string kept.id) (Clips.Shelf.listed (Option.get (Clips.Shelf.of_widget ~config widget))) = [ Clips.Clip.Id.to_string id ]
                  && Clips.Shelf.removed (Option.get (Clips.Shelf.of_widget ~config widget)) id = Ok ()
                  && Clips.Shelf.served ~config ~path ~key = Error `Missing
              | _ -> false));
      Test.make
        ~name:"remote: a URL opens only at its signed address, for its own widget, and only when its host was granted; a guest's veil leaves the address whole"
        ~count
        Gen.(triple (oneof_list [ "http"; "https" ]) (oneof_list [ "127.0.0.1:8080"; "example.com"; "media.example.com" ]) (string_size ~gen:(char_range '!' '~') (int_range 0 60)))
        (fun (scheme, authority, rest) ->
          let url = scheme ^ "://" ^ authority ^ "/" ^ rest in
          let changed address ~widget ~signature =
            Scanf.sscanf address "media/%[^/]/%[^/]/%s%!" (fun named signed encoded -> String.concat "/" [ ""; "media"; widget named; signature signed; encoded ])
          in
          match Clips.Remote.granted ~hosts:[ "127.0.0.1"; "example.com"; "media.example.com" ] url with
          | Error _ -> true
          | Ok remote ->
              let address = Clips.Remote.address widget remote in
              let other = Clips.Remote.address (Protocol.Widget_id "Other") remote in
              Result.map Clips.Remote.url (Clips.Remote.opened ~path:("/" ^ address)) = Ok url
              && Result.map Clips.Remote.url (Clips.Remote.opened ~path:("/" ^ other)) = Ok url
              && Clips.Remote.opened ~path:(changed address ~widget:(fun _ -> "Other") ~signature:Fun.id) = Error `Forbidden
              && Clips.Remote.opened ~path:(changed address ~widget:Fun.id ~signature:(fun _ -> String.make 64 '0')) = Error `Forbidden
              && Result.is_error (Clips.Remote.granted ~hosts:[] url)
              && String.equal (Chat.Redaction.hidden [] address) address);
      Test.make ~name:"remote: a URL with a space or a line break in it is refused" ~count:(Pbt.count 50)
        Gen.(oneof_list [ " "; "\n"; "\r"; "\t"; "\000" ])
        (fun bad -> Result.is_error (Clips.Remote.granted ~hosts:[ "example.com" ] ("https://example.com/a" ^ bad ^ "b")));
      Test.make ~name:"clips: a recording no device feeds any more ends as failed, and a fed one stays until it is cancelled" ~count:(Pbt.count 20)
        ~print:Print.(pair Clips.Clip.Id.to_string Clips.Clip.Id.to_string)
        Gen.(pair id id) (fun (fed, lost) ->
          let dir = Filename.concat scratch (Clips.Clip.Id.to_string (Clips.Clip.Id.fresh ())) in
          Unix.mkdir dir 0o700;
          let log = Result.get_ok (Log.open_ ~dir) in
          let config = Filename.concat dir "config" in
          let allowed id consent =
            ignore
              (Log.append log ~session
                 (Consent_asked { consent; asker = For_widget widget; call = Microphone_call { clip = Clips.Clip.Id.to_protocol id }; steered = None; reach = None; said = None; control = None; binds = None; question = None }));
            ignore (Log.append log ~session (Consent_answered { consent; grant = Once; by = None }))
          in
          allowed lost (Consent_id "lost");
          ignore (Log.append log ~session (Clip_changed { widget; clip = Clips.Clip.Id.to_protocol lost; change = Clip_started }));
          let lost_ended = Clips.Takes.abandoned log ~session widget lost = `Abandoned in
          let after_lost = Clips.Recorder.of_log widget (Log.since log 0) in
          allowed fed (Consent_id "fed");
          let captured step = Clips.Takes.captured log ~session ~config ~take:(Clips.Clip.Id.to_string fed) step in
          let started = captured Take_start = Some (Ok ()) in
          let fed_after = Clips.Takes.abandoned log ~session widget fed in
          let cancelled = captured Take_cancel = Some (Ok ()) in
          lost_ended
          && (match after_lost with Unavailable { clip; _ } -> same clip lost | _ -> false)
          && started
          && fed_after = `Live
          && cancelled);
    ]
