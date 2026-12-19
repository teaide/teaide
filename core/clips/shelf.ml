type t = { storage : Store.Storage.t; quota : Store.Storage.Quota.t }

let of_widget ~config (Protocol.Widget_id name) =
  let named =
    String.concat ""
      (List.mapi
         (fun index char ->
           match char with
           | 'A' .. 'Z' when index > 0 -> "-" ^ String.make 1 (Char.lowercase_ascii char)
           | 'A' .. 'Z' -> String.make 1 (Char.lowercase_ascii char)
           | other -> String.make 1 other)
         (List.of_seq (String.to_seq name)))
  in
  Option.map
    (fun app -> { storage = Store.Storage.of_app ~config app; quota = Store.Storage.Quota.of_settings ~config app })
    (Apps.App.Name.of_string named)

let place clip = Store.Storage.Path.of_string ("recordings/" ^ Clip.Id.to_string clip ^ ".wav")

let explained = function `Storage problem -> `Shelf (Store.Storage.explained problem)

let saved shelf clip ~pcm ~recorded =
  Option.fold ~none:(Error (`Shelf "not a clip's place"))
    ~some:(fun path ->
      Result.map_error explained
        (Result.map
           (fun () -> Clip.make ~id:clip ~duration:(Clip.of_pcm (String.length pcm)) ~recorded)
           (Store.Storage.written shelf.storage shelf.quota path (Dictation.wav pcm))))
    (place clip)

let removed shelf clip =
  Option.fold ~none:(Error (`Shelf "not a clip's place")) ~some:(fun path -> Result.map_error explained (Store.Storage.removed shelf.storage path)) (place clip)

let listed shelf =
  let folder = Filename.concat (Store.Storage.folder shelf.storage) "recordings" in
  match Sys.readdir folder with
  | exception Sys_error _ -> []
  | names ->
      List.sort
        (fun (one : Clip.t) (other : Clip.t) -> Instant.compare other.recorded one.recorded)
        (List.filter_map
           (fun name ->
             Option.bind (Option.bind (Filename.chop_suffix_opt ~suffix:".wav" name) Clip.Id.of_string) (fun id ->
                 match Unix.lstat (Filename.concat folder name) with
                 | { st_kind = S_REG; st_size; st_mtime; _ } -> Some (Clip.make ~id ~duration:(Clip.of_pcm (st_size - 44)) ~recorded:(Instant.of_seconds st_mtime))
                 | _ | (exception Unix.Unix_error _) -> None))
           (Array.to_list names))

let signed =
  let secret =
    lazy
      (match In_channel.with_open_bin "/dev/urandom" (fun channel -> really_input_string channel 32) with
      | key -> key
      | exception (Sys_error _ | End_of_file) ->
          let state = Random.State.make_self_init () in
          String.init 32 (fun _ -> Char.chr (Random.State.int state 256)))
  in
  fun (Protocol.Widget_id widget) clip -> Digestif.SHA256.(to_hex (hmac_string ~key:(Lazy.force secret) (widget ^ "/" ^ Clip.Id.to_string clip)))

let served_folder = "clips"

let address (Protocol.Widget_id name as widget) clip = Printf.sprintf "%s/%s/%s.wav?key=%s" served_folder name (Clip.Id.to_string clip) (signed widget clip)

let served ~config ~path ~key =
  match String.split_on_char '/' path with
  | [ _; folder; widget; file ] when String.equal folder served_folder -> (
      match Option.bind (Filename.chop_suffix_opt ~suffix:".wav" file) Clip.Id.of_string with
      | Some clip when Eqaf.equal key (signed (Protocol.Widget_id widget) clip) ->
          Option.fold ~none:(Error `Missing)
            ~some:(fun shelf ->
              Option.fold ~none:(Error `Missing)
                ~some:(fun path ->
                  match Store.Storage.located shelf.storage path with
                  | Ok located -> (
                      match In_channel.with_open_bin located In_channel.input_all with bytes -> Ok bytes | exception Sys_error _ -> Error `Missing)
                  | Error _ -> Error `Missing)
                (place clip))
            (of_widget ~config (Protocol.Widget_id widget))
      | Some _ | None -> Error `Forbidden)
  | _ -> Error `Forbidden
