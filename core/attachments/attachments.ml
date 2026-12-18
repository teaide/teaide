type kind = Image | Text | Pin | Item | Sound | Document

type error =
  | Unsupported of string
  | Undecodable
  | Empty
  | Too_large of int
  | Unwritable of { path : string; report : string }
  | Missing of string

type found = { media : string; kind : kind; path : string }

let item_media = "application/vnd.teaide.item+json"

let known =
  [
    ("image/png", ("png", Image));
    ("image/jpeg", ("jpg", Image));
    ("image/gif", ("gif", Image));
    ("image/webp", ("webp", Image));
    ("text/plain", ("txt", Text));
    ("text/markdown", ("md", Text));
    ("text/csv", ("csv", Text));
    ("application/json", ("json", Text));
    ("application/vnd.teaide.pin+json", ("pin", Pin));
    (item_media, ("item", Item));
    ("audio/webm", ("webm", Sound));
    ("audio/ogg", ("ogg", Sound));
    ("audio/mp4", ("m4a", Sound));
    ("audio/mpeg", ("mp3", Sound));
    ("audio/wav", ("wav", Sound));
    ("application/pdf", ("pdf", Document));
  ]

let most = 20 * 1024 * 1024
let folder ~project = List.fold_left Filename.concat (Chat.Home.resolve project) [ ".teaide"; "chat"; "attachments" ]

let stored ~folder ~file bytes =
  let path = Filename.concat folder file in
  let rec made dir =
    match Unix.mkdir dir 0o700 with
    | () | (exception Unix.Unix_error (Unix.EEXIST, _, _)) -> ()
    | exception Unix.Unix_error (Unix.ENOENT, _, _) ->
        made (Filename.dirname dir);
        made dir
  in
  match Sys.file_exists path with
  | true -> Ok ()
  | false -> (
      let partial = Printf.sprintf "%s.%d.part" path (Unix.getpid ()) in
      try
        made folder;
        Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_trunc; Open_binary ] 0o600 partial (fun channel -> Out_channel.output_string channel bytes);
        Sys.rename partial path;
        Ok ()
      with Sys_error report | Unix.Unix_error (_, _, report) ->
        (try Sys.remove partial with Sys_error _ -> ());
        Error (`Attachment (Unwritable { path; report })))

let kept ~folder (upload : Protocol.chat_upload) =
  let ( let* ) = Result.bind in
  let refuse error = Error (`Attachment error) in
  let name =
    let plain = String.map (fun c -> if Char.code c < 32 || c = '/' || c = '\\' then ' ' else c) upload.name in
    match String.trim plain with "" | "." | ".." -> "attachment" | named when String.length named > 120 -> String.sub named 0 120 | named -> named
  in
  let media =
    let given = String.lowercase_ascii (String.trim (List.hd (String.split_on_char ';' upload.media))) in
    let extension = String.lowercase_ascii (Filename.extension name) in
    match (List.assoc_opt given known, String.starts_with ~prefix:"text/" given, extension) with
    | Some _, _, _ -> given
    | None, true, _ | None, false, (".txt" | ".log" | ".sql" | ".ml" | ".mli" | ".py" | ".js" | ".ts" | ".sh" | ".toml" | ".yaml" | ".yml") -> "text/plain"
    | None, false, _ -> Option.value ~default:given (List.find_map (fun (media, (ext, _)) -> if "." ^ ext = extension then Some media else None) known)
  in
  let* extension = Option.fold ~none:(refuse (Unsupported media)) ~some:(fun (ext, _) -> Ok ext) (List.assoc_opt media known) in
  let data =
    match (String.starts_with ~prefix:"data:" upload.data, String.index_opt upload.data ',') with
    | true, Some comma -> String.sub upload.data (comma + 1) (String.length upload.data - comma - 1)
    | true, None | false, _ -> upload.data
  in
  let* bytes = Result.map_error (fun (`Msg _) -> `Attachment Undecodable) (Base64.decode data) in
  let* () = match String.length bytes with 0 -> refuse Empty | size when size > most -> refuse (Too_large size) | _ -> Ok () in
  let file = Digestif.SHA256.(to_hex (digest_string bytes)) ^ "." ^ extension in
  let item = match List.assoc_opt media known with Some (_, Item) -> Result.to_option (Derived.parsed Protocol.waiting_item_of_json bytes) | Some _ | None -> None in
  Result.map (fun () -> { Protocol.file; name; media; item }) (stored ~folder ~file bytes)

let found ~folder file =
  match String.split_on_char '.' file with
  | [ digest; extension ] when String.length digest = 64 && String.for_all (function '0' .. '9' | 'a' .. 'f' -> true | _ -> false) digest ->
      Option.bind
        (List.find_map (fun (media, (ext, kind)) -> if ext = extension then Some (media, kind) else None) known)
        (fun (media, kind) ->
          let path = Filename.concat folder file in
          if Sys.file_exists path then Some { media; kind; path } else None)
  | _ -> None

let carried ~from ~into (attachment : Protocol.chat_attachment) =
  match found ~folder:from attachment.file with
  | None -> Error (`Attachment (Missing attachment.name))
  | Some kept -> (
      match In_channel.with_open_bin kept.path In_channel.input_all with
      | bytes -> stored ~folder:into ~file:attachment.file bytes
      | exception Sys_error report -> Error (`Attachment (Unwritable { path = kept.path; report })))

let explained = function
  | Unsupported "" -> "TeaIDE cannot tell what kind of file this is."
  | Unsupported media -> "TeaIDE does not keep files of type " ^ media ^ "."
  | Undecodable -> "The file did not arrive whole."
  | Empty -> "The file is empty."
  | Too_large size -> Printf.sprintf "The file has %d MB; TeaIDE keeps files up to %d MB." (size / 1_048_576) (most / 1_048_576)
  | Unwritable { path; report } -> "TeaIDE could not keep the file in " ^ path ^ ": " ^ report
  | Missing name -> "TeaIDE no longer has " ^ name ^ "."

module Wire = struct
  open Jsonkit.Primitives
  open Derived.Lenient

  type pin = { by : string option; [@option] element : string option; [@option] page : string option [@option] } [@@deriving of_json]
end

let item ~name text =
  match Derived.parsed Protocol.waiting_item_of_json text with
  | Ok (item : Protocol.waiting_item) ->
      String.concat "\n"
        ([ ""; ""; Printf.sprintf "The person attached what was waiting for them (%s), from their own %s:" name item.scope; item.title ]
        @ List.filter (fun line -> line <> "") [ item.meta; item.link ]
        @ match item.detail with [] -> [] | lines -> "" :: lines)
  | Error _ -> Printf.sprintf "\n\nThe person attached %s:\n%s" name text

let told ~name text =
  match Derived.parsed Wire.pin_of_json text with
  | Ok { by; element; page } ->
      Printf.sprintf "\n\n%s pinned %s on the page%s (%s):\n%s"
        (Option.value ~default:"The person" by)
        (Option.value ~default:"an element" element)
        (Option.fold ~none:"" ~some:(fun page -> " " ^ page) page)
        name text
  | Error _ -> Printf.sprintf "\n\nThe person attached %s:\n%s" name text
