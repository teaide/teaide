open QCheck2

let folder =
  let made = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "pbt-attachments-%d" (Unix.getpid ())) in
  Filename.concat made "chat"

let kinds = [ ("image/png", "shot.png"); ("image/jpeg", "photo.jpg"); ("audio/webm", "recording.webm"); ("text/plain", "notes.txt"); ("application/pdf", "spec.pdf") ]
let stored = Gen.(string_size ~gen:char (int_range 1 4096))
let upload ~name ~media data : Protocol.chat_upload = { name; media; data }

let () =
  let count = Pbt.count 300 in
  Pbt.run
    [
      Test.make ~name:"attachments: a kept file reads back byte for byte under a name of its digest, once for the same bytes" ~count
        Gen.(pair stored (oneof_list kinds))
        (fun (content, (media, name)) ->
          let data = Base64.encode_string content in
          match
            ( Attachments.kept ~folder (upload ~name ~media data),
              Attachments.kept ~folder (upload ~name ~media:(media ^ "; codecs=x") ("data:" ^ media ^ ";base64," ^ data)) )
          with
          | Ok first, Ok second ->
              first = second && first.name = name && first.media = media
              && Option.fold ~none:false
                   ~some:(fun (found : Attachments.found) -> found.media = media && In_channel.with_open_bin found.path In_channel.input_all = content)
                   (Attachments.found ~folder first.file)
          | _ -> false);
      Test.make ~name:"attachments: a name never reaches out of the folder, is never empty and stays short" ~count
        Gen.(string_size ~gen:(oneof_list [ 'a'; '.'; '/'; '\\'; '\n'; '\000'; ' ' ]) (int_range 0 300))
        (fun name ->
          match Attachments.kept ~folder (upload ~name ~media:"image/png" (Base64.encode_string "x")) with
          | Ok kept ->
              kept.name <> "" && kept.name <> "." && kept.name <> ".." && String.length kept.name <= 120
              && String.for_all (fun c -> c <> '/' && c <> '\\' && Char.code c >= 32) kept.name
          | Error _ -> false);
      Test.make ~name:"attachments: only a name kept gave finds a file" ~count
        Gen.(string_size ~gen:(oneof_list [ 'a'; '0'; '.'; '/'; 'f' ]) (int_range 0 80))
        (fun name ->
          match Attachments.found ~folder name with
          | None -> true
          | Some found ->
              Filename.dirname found.path = folder && String.length (Filename.remove_extension name) = 64 && not (String.contains name '/'));
      Test.make ~name:"attachments: empty, undecodable and unknown files are refused" ~count stored (fun content ->
          let refused = function Error (`Attachment _) -> true | Ok _ -> false in
          refused (Attachments.kept ~folder (upload ~name:"a.png" ~media:"image/png" ""))
          && refused (Attachments.kept ~folder (upload ~name:"a.png" ~media:"image/png" ("%%%" ^ Base64.encode_string content)))
          && refused (Attachments.kept ~folder (upload ~name:"a.exe" ~media:"application/x-msdownload" (Base64.encode_string content))));
    ]
