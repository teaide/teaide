let takes : (string, (int, string) Hashtbl.t) Hashtbl.t = Hashtbl.create 2
let lately : (string, float) Hashtbl.t = Hashtbl.create 2
let most = Clip.Duration.of_pcm (15 * 60 * 32000)
let bytes pieces = Hashtbl.fold (fun _ piece sum -> sum + String.length piece) pieces 0

let heard clip =
  Clip.Duration.of_pcm (Option.fold ~none:0 ~some:bytes (Hashtbl.find_opt takes (Clip.Id.to_string clip)))

let captured log ~session ~config ~take step =
  Option.map
    (fun (id, (widget, state)) ->
      let key = Clip.Id.to_string id and clip = Clip.Id.to_protocol id in
      let refused report = Error (Protocol.Clip_refused { clip; report }) in
      let changed change = ignore (Log.append log ~session (Clip_changed { widget; clip; change })) in
      let ended change =
        Hashtbl.remove takes key;
        Hashtbl.remove lately key;
        changed change;
        Ok ()
      in
      match ((step : Protocol.dictation_step), (state : Recorder.t)) with
      | Take_start, Opening opening when Clip.Id.equal opening id ->
          Hashtbl.replace takes key (Hashtbl.create 64);
          Hashtbl.replace lately key (Unix.gettimeofday ());
          changed Clip_started;
          Ok ()
      | Take_chunk { number; pcm }, Recording recording when Clip.Id.equal recording id -> (
          match (Hashtbl.find_opt takes key, Base64.decode pcm) with
          | None, _ -> refused "This clip's sound was lost; record it again."
          | Some _, Error (`Msg report) -> refused report
          | Some pieces, Ok piece when bytes pieces + String.length piece > 32 * Clip.Duration.milliseconds most -> refused "A clip holds at most 15 minutes."
          | Some pieces, Ok piece ->
              Hashtbl.replace pieces number piece;
              Hashtbl.replace lately key (Unix.gettimeofday ());
              Ok ())
      | Take_finish { chunks }, Recording recording when Clip.Id.equal recording id ->
          let pcm =
            Option.fold ~none:"" ~some:(fun pieces -> String.concat "" (List.filter_map (Hashtbl.find_opt pieces) (List.init (max 0 chunks) Fun.id))) (Hashtbl.find_opt takes key)
          in
          ended
            (match Option.map (fun shelf -> Shelf.saved shelf id ~pcm ~recorded:(Unix.gettimeofday ())) (Shelf.of_widget ~config widget) with
            | Some (Ok saved) -> Clip_saved { milliseconds = Clip.Duration.milliseconds saved.duration }
            | Some (Error (`Shelf report)) -> Clip_failed { report }
            | None -> Clip_failed { report = "This widget has no folder of its own to keep sound in." })
      | Take_cancel, (Asking asked | Opening asked | Recording asked) when Clip.Id.equal asked id ->
          ended (Clip_failed { report = "The microphone stopped before the recording was saved." })
      | (Take_start | Take_chunk _ | Take_finish _ | Take_cancel), (Idle | Asking _ | Opening _ | Recording _ | Stopped _ | Denied _ | Unavailable _) ->
          refused "This clip is not being recorded.")
    (Option.bind (Clip.Id.of_string take) (fun id -> Option.map (fun found -> (id, found)) (Recorder.of_clip id (Log.since log 0))))

let abandoned log ~session widget clip =
  match Hashtbl.find_opt lately (Clip.Id.to_string clip) with
  | Some heard when Unix.gettimeofday () -. heard < 5. -> `Live
  | Some _ | None ->
      Hashtbl.remove takes (Clip.Id.to_string clip);
      Hashtbl.remove lately (Clip.Id.to_string clip);
      ignore
        (Log.append log ~session
           (Clip_changed { widget; clip = Clip.Id.to_protocol clip; change = Clip_failed { report = "The device recording this clip went away before it was saved." } }));
      `Abandoned
