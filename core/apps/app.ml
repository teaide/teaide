module Name = struct
  type t = string

  let of_string text =
    let words = String.split_on_char '-' text in
    let lettered word = word <> "" && String.for_all (function 'a' .. 'z' | '0' .. '9' -> true | _ -> false) word in
    match (String.length text <= 40, words) with
    | true, first :: _ when List.for_all lettered words && (match first.[0] with 'a' .. 'z' -> true | _ -> false) -> Some text
    | _ -> None

  let to_string name = name
  let module_name name = String.concat "" (List.map String.capitalize_ascii (String.split_on_char '-' name))
end

module Version = struct
  type t = { major : int; minor : int; patch : int }

  let make ~major ~minor ~patch = if major >= 0 && minor >= 0 && patch >= 0 then Some { major; minor; patch } else None

  let of_string text =
    let number part = if part <> "" && String.for_all (function '0' .. '9' -> true | _ -> false) part then int_of_string_opt part else None in
    match List.map number (String.split_on_char '.' text) with
    | [ Some major; Some minor; Some patch ] -> make ~major ~minor ~patch
    | _ -> None

  let to_string { major; minor; patch } = Printf.sprintf "%d.%d.%d" major minor patch
end

module Kind = struct
  type t =
    | View [@name "view"]
    | Canvas [@name "canvas"]
    | Server [@name "server"]
    | Filesystem [@name "filesystem"]
    | Agent [@name "agent"]
    | Layer [@name "layer"]
    | Game [@name "game"]
  [@@deriving json, jsonschema] [@@compact_variants]

  let all = [ View; Canvas; Server; Filesystem; Agent; Layer; Game ]
  let to_string kind = Jsonkit.Primitives.string_of_json (to_json kind)
  let of_string text = List.find_opt (fun kind -> to_string kind = text) all
end

module Scheme_name = struct
  type t = string

  let of_string text =
    match String.length text with
    | 0 -> None
    | length when length <= 40 && (match text.[0] with 'a' .. 'z' -> true | _ -> false) && String.for_all (function 'a' .. 'z' | '0' .. '9' -> true | _ -> false) text -> Some text
    | _ -> None

  let to_string name = name
end

type error =
  | Not_json of string
  | Missing of string
  | Unknown of string
  | Misshaped of { field : string; expected : string }
  | Repeated of { field : string; value : string }

let misshaped field expected = Error (`App (Misshaped { field; expected }))

let once field show items =
  let rec go seen = function
    | [] -> Ok ()
    | item :: _ when List.mem item seen -> Error (`App (Repeated { field; value = show item }))
    | item :: rest -> go (item :: seen) rest
  in
  go [] items

let host_name host = host <> "" && String.for_all (function 'a' .. 'z' | '0' .. '9' | '.' | '-' | ':' | '*' -> true | _ -> false) host

let shaped field known of_json json =
  let named key = match field with "" -> key | field -> field ^ "." ^ key in
  let not_object () = misshaped (match field with "" -> "app.json" | field -> field) "an object" in
  Result.fold
    ~error:(fun _ -> not_object ())
    ~ok:(fun (Derived.Keyed.Keyed members) ->
      Result.bind (once field Fun.id (List.map fst members)) (fun () ->
          Option.fold
            ~none:(Result.fold ~ok:Result.ok ~error:(fun _ -> not_object ()) (Derived.Foreign.read of_json json))
            ~some:(fun (key, _) -> Error (`App (Unknown (named key))))
            (List.find_opt (fun (key, _) -> not (List.mem key known)) members)))
    (Derived.Foreign.read (Derived.Keyed.of_json Derived.Foreign.of_json) json)

let text_of value = Result.to_option (Derived.Foreign.read Jsonkit.Primitives.string_of_json value)
let items_of value = Result.to_option (Derived.Foreign.read (Jsonkit.Primitives.list_of_json Derived.Foreign.of_json) value)

(** An app.json as it is written: each section's keys, their values read where they are checked. *)
module Wire = struct
  open Jsonkit.Primitives

  let option_of_json value_of_json json = Some (value_of_json json)

  type top = {
    name : Derived.Foreign.t option; [@option] [@drop_default]
    title : Derived.Foreign.t option; [@option] [@drop_default]
    version : Derived.Foreign.t option; [@option] [@drop_default]
    author : Derived.Foreign.t option; [@option] [@drop_default]
    kinds : Derived.Foreign.t option; [@option] [@drop_default]
    scheme : Derived.Foreign.t option; [@option] [@drop_default]
    rights : Derived.Foreign.t option; [@option] [@drop_default]
    server : Derived.Foreign.t option; [@option] [@drop_default]
    chat : Derived.Foreign.t option; [@option] [@drop_default]
    bar : Derived.Foreign.t option; [@option] [@drop_default]
    entries : Derived.Foreign.t option; [@option] [@drop_default]
  }
  [@@deriving of_json]

  type rights = {
    modules : Derived.Foreign.t option; [@option] [@drop_default]
    calls : Derived.Foreign.t option; [@option] [@drop_default]
    files : Derived.Foreign.t option; [@option] [@drop_default]
    commands : Derived.Foreign.t option; [@option] [@drop_default]
    network : Derived.Foreign.t option; [@option] [@drop_default]
    people : Derived.Foreign.t option; [@option] [@drop_default]
    devices : Derived.Foreign.t option; [@option] [@drop_default]
    account : Derived.Foreign.t option; [@option] [@drop_default]
  }
  [@@deriving of_json]

  type hosts = { hosts : Derived.Foreign.t option [@option] [@drop_default] } [@@deriving of_json] [@@disallow_extra_fields]

  type chat = {
    opens : Derived.Foreign.t option; [@option] [@drop_default]
    previews : Derived.Foreign.t option; [@option] [@drop_default]
    listens : Derived.Foreign.t option; [@option] [@drop_default]
    reads : Derived.Foreign.t option; [@option] [@drop_default]
    appears : Derived.Foreign.t option; [@option] [@drop_default]
    acts : Derived.Foreign.t option; [@option] [@drop_default]
  }
  [@@deriving of_json]

  type opener = { subject : Derived.Foreign.t option; [@option] [@drop_default] as_ : Derived.Foreign.t option [@key "as"] [@option] [@drop_default] }
  [@@deriving of_json]

  type preview = {
    subject : Derived.Foreign.t option; [@option] [@drop_default]
    match_ : Derived.Foreign.t option; [@key "match"] [@option] [@drop_default]
    height : Derived.Foreign.t option; [@option] [@drop_default]
  }
  [@@deriving of_json]

  type seconds = { seconds : int } [@@deriving json] [@@disallow_extra_fields]

  (** A chat appearance that covers the screen, for so many seconds. *)
  type cover = { cover : seconds } [@@deriving json] [@@disallow_extra_fields]

  type bar = { knows : Derived.Foreign.t option; [@option] [@drop_default] shows : Derived.Foreign.t option [@option] [@drop_default] } [@@deriving of_json]

  type server = {
    name : Derived.Foreign.t option; [@option] [@drop_default]
    npm : Derived.Foreign.t option; [@option] [@drop_default]
    pypi : Derived.Foreign.t option; [@option] [@drop_default]
    version : Derived.Foreign.t option; [@option] [@drop_default]
    args : Derived.Foreign.t option; [@option] [@drop_default]
    secrets : Derived.Foreign.t option; [@option] [@drop_default]
    uses : Derived.Foreign.t option; [@option] [@drop_default]
    network : Derived.Foreign.t option; [@option] [@drop_default]
    browser : Derived.Foreign.t option; [@option] [@drop_default]
    files : Derived.Foreign.t option; [@option] [@drop_default]
    url : Derived.Foreign.t option; [@option] [@drop_default]
    sign_in : Derived.Foreign.t option; [@option] [@drop_default]
  }
  [@@deriving of_json]

  (** A remote server's sign-in by a token the person gives, named by its variable. *)
  type token = { token : Derived.Foreign.t option [@option] [@drop_default] } [@@deriving of_json] [@@disallow_extra_fields]

  type token_written = { token : string } [@@deriving to_json]

  (** A host list as a section writes it. *)
  type listed = { hosts : string list } [@@deriving to_json]

  type opened = { subject : string; as_ : string option [@key "as"] [@option] [@drop_default] } [@@deriving to_json]
  type previewed = { subject : string; match_ : string option; [@key "match"] [@option] [@drop_default] height : int } [@@deriving to_json]

  type chat_written = {
    opens : opened list option; [@option] [@drop_default]
    previews : previewed list option; [@option] [@drop_default]
    listens : string list option; [@option] [@drop_default]
    reads : string option; [@option] [@drop_default]
    appears : Derived.Foreign.t list option; [@option] [@drop_default]
    acts : string list option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type bar_written = { knows : string list option; [@option] [@drop_default] shows : string } [@@deriving to_json]

  type server_written = {
    name : string;
    npm : string option; [@option] [@drop_default]
    pypi : string option; [@option] [@drop_default]
    version : string;
    args : string list option; [@option] [@drop_default]
    secrets : string list option; [@option] [@drop_default]
    uses : string list option; [@option] [@drop_default]
    network : Derived.Foreign.t;
    browser : string;
    files : string;
  }
  [@@deriving to_json]

  type remote_written = { name : string; url : string; sign_in : Derived.Foreign.t } [@@deriving to_json]

  type rights_written = {
    modules : string Derived.Keyed.t;
    calls : string list;
    files : string;
    commands : string;
    network : Derived.Foreign.t;
    people : string option; [@option] [@drop_default]
    devices : string option; [@option] [@drop_default]
    account : string option; [@option] [@drop_default]
  }
  [@@deriving to_json]

  type written = {
    name : string;
    title : string;
    version : string;
    author : string;
    kinds : string list;
    scheme : string option; [@option] [@drop_default]
    rights : rights_written;
    server : Derived.Foreign.t option; [@option] [@drop_default]
    chat : Derived.Foreign.t option; [@option] [@drop_default]
    bar : Derived.Foreign.t option; [@option] [@drop_default]
    entries : string list;
  }
  [@@deriving to_json]
end

module Chat = struct
  type opener = { subject : Protocol.subject_kind; view : string option }
  type preview = { subject : Protocol.subject_kind; matching : string option; height : Chat_api.Height.t }
  type listening = Deaf | Listening of { events : Chat_api.Activity.listen * Chat_api.Activity.listen list; reading : Chat_api.Activity.reading }
  type act = Say | Rule_changes
  type t = { opens : opener list; previews : preview list; listening : listening; appears : Chat_api.Appearance.place list; acts : act list }

  let none = { opens = []; previews = []; listening = Deaf; appears = []; acts = [] }
  let act_to_string = function Say -> "chat.say" | Rule_changes -> "changes.rule"

  let make ~opens ~previews ~listening ~appears ~acts =
    let open Result.Syntax in
    let word text = text <> "" && String.length text <= 40 && String.for_all (function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false) text in
    let line text = String.trim text <> "" && String.length text <= 200 && not (String.contains text '\n') in
    let* () = once "chat.opens" Chat_api.Subject.kind_to_string (List.map (fun (opener : opener) -> opener.subject) opens) in
    let* () =
      once "chat.previews" Fun.id
        (List.map (fun (preview : preview) -> Chat_api.Subject.kind_to_string preview.subject ^ Option.fold ~none:"" ~some:(fun pattern -> " " ^ pattern) preview.matching) previews)
    in
    let* () =
      Option.fold ~none:(Ok ()) ~some:(fun _ -> misshaped "chat.opens.as" "a short lowercase word such as diff")
        (List.find_opt (fun (opener : opener) -> Option.fold ~none:false ~some:(fun view -> not (word view)) opener.view) opens)
    in
    let* () =
      Option.fold ~none:(Ok ()) ~some:(fun _ -> misshaped "chat.previews.match" "one line, such as figma.com/file/*")
        (List.find_opt (fun (preview : preview) -> Option.fold ~none:false ~some:(fun pattern -> not (line pattern)) preview.matching) previews)
    in
    let* () =
      match listening with
      | Deaf -> Ok ()
      | Listening { events = first, rest; _ } -> once "chat.listens" Chat_api.Activity.listen_to_string (first :: rest)
    in
    let* () =
      once "chat.appears"
        (fun (place : Chat_api.Appearance.place) -> match place with Inline -> "inline" | Banner -> "banner" | Cover _ -> "cover")
        appears
    in
    let* () = once "chat.acts" act_to_string acts in
    Ok { opens; previews; listening; appears; acts }

  let to_json t =
    let some = function [] -> None | items -> Some items in
    (Wire.chat_written_to_json
       {
         opens = some (List.map (fun (opener : opener) : Wire.opened -> { subject = Chat_api.Subject.kind_to_string opener.subject; as_ = opener.view }) t.opens);
         previews =
           some
             (List.map
                (fun (preview : preview) : Wire.previewed ->
                  { subject = Chat_api.Subject.kind_to_string preview.subject; match_ = preview.matching; height = Chat_api.Height.to_int preview.height })
                t.previews);
         listens = (match t.listening with Deaf -> None | Listening { events = first, rest; _ } -> Some (List.map Chat_api.Activity.listen_to_string (first :: rest)));
         reads = (match t.listening with Listening { reading = Words; _ } -> Some "words" | Listening { reading = Blind; _ } | Deaf -> None);
         appears =
           some
             (List.map
                (fun (place : Chat_api.Appearance.place) ->
                  Derived.Foreign.Foreign
                    (match place with
                    | Inline -> Jsonkit.Primitives.string_to_json "inline"
                    | Banner -> Jsonkit.Primitives.string_to_json "banner"
                    | Cover seconds -> Wire.cover_to_json { cover = { seconds = Chat_api.Seconds.to_int seconds } }))
                t.appears);
         acts = some (List.map act_to_string t.acts);
       }
      :> Yojson.Safe.t)

  let of_json json =
    let open Result.Syntax in
    let each field expected parsed = function
      | None -> Ok []
      | Some value ->
          Option.fold ~none:(misshaped field ("a list of " ^ expected))
            ~some:(fun items -> List.fold_right (fun item kept -> Result.bind kept (fun kept -> Result.map (fun item -> item :: kept) (parsed item))) items (Ok []))
            (items_of value)
    in
    let subject field = function
      | Some value ->
          Option.fold ~none:(misshaped field "a subject such as file.changed")
            ~some:(fun text ->
              Option.fold ~none:(misshaped field (String.concat ", " (List.map Chat_api.Subject.kind_to_string Chat_api.Subject.kinds))) ~some:Result.ok
                (Chat_api.Subject.kind_of_string text))
            (text_of value)
      | None -> Error (`App (Missing field))
    in
    let optional field = Option.fold ~none:(Ok None) ~some:(fun value -> Option.fold ~none:(misshaped field "text") ~some:(fun text -> Ok (Some text)) (text_of value)) in
    let* (top : Wire.chat) = shaped "chat" [ "opens"; "previews"; "listens"; "reads"; "appears"; "acts" ] Wire.chat_of_json json in
    let* opens =
      each "chat.opens" "{ \"subject\": ..., \"as\": ... }"
        (fun item ->
          let* (opener : Wire.opener) = shaped "chat.opens" [ "subject"; "as" ] Wire.opener_of_json item in
          let* subject = subject "chat.opens.subject" opener.subject in
          let* view = optional "chat.opens.as" opener.as_ in
          Ok { subject; view })
        top.opens
    in
    let* previews =
      each "chat.previews" "{ \"subject\": ..., \"match\": ..., \"height\": ... }"
        (fun item ->
          let* (preview : Wire.preview) = shaped "chat.previews" [ "subject"; "match"; "height" ] Wire.preview_of_json item in
          let* subject = subject "chat.previews.subject" preview.subject in
          let* matching = optional "chat.previews.match" preview.match_ in
          let* height =
            Option.fold ~none:(Error (`App (Missing "chat.previews.height")))
              ~some:(fun height ->
                Option.fold ~none:(misshaped "chat.previews.height" "1 to 240 pixels") ~some:Result.ok
                  (Option.bind (Result.to_option (Derived.Foreign.read Jsonkit.Primitives.int_of_json height)) Chat_api.Height.of_int))
              preview.height
          in
          Ok { subject; matching; height })
        top.previews
    in
    let heard = "chat.active, turn.started or turn.finished" in
    let* listens =
      each "chat.listens" heard
        (fun item -> Option.fold ~none:(misshaped "chat.listens" heard) ~some:Result.ok (Option.bind (text_of item) Chat_api.Activity.listen_of_string))
        top.listens
    in
    let* listening =
      match (listens, Option.map (fun reads -> (reads, text_of reads)) top.reads) with
      | [], None -> Ok Deaf
      | [], Some _ -> misshaped "chat.reads" "left out: a widget reads the words only of the chats it listens to (chat.listens)"
      | first :: rest, (None | Some (_, Some "none")) -> Ok (Listening { events = (first, rest); reading = Blind })
      | first :: rest, Some (_, Some "words") -> Ok (Listening { events = (first, rest); reading = Words })
      | _ :: _, Some _ -> misshaped "chat.reads" "none or words"
    in
    let placed = "inline, banner or { \"cover\": { \"seconds\": 1 to 60 } }" in
    let* appears =
      each "chat.appears" placed
        (fun item ->
          match (text_of item, Derived.Foreign.read Wire.cover_of_json item, Derived.Foreign.read (Derived.Keyed.of_json (Derived.Keyed.of_json Derived.Foreign.of_json)) item) with
          | Some "inline", _, _ -> Ok Chat_api.Appearance.Inline
          | Some "banner", _, _ -> Ok Chat_api.Appearance.Banner
          | _, Ok { cover = { seconds } }, Ok (Keyed [ (_, Keyed [ _ ]) ]) ->
              Option.fold ~none:(misshaped "chat.appears.cover.seconds" "1 to 60 seconds") ~some:(fun seconds -> Ok (Chat_api.Appearance.Cover seconds)) (Chat_api.Seconds.of_int seconds)
          | _ -> misshaped "chat.appears" placed)
        top.appears
    in
    let* acts =
      each "chat.acts" "chat.say or changes.rule"
        (fun item -> match text_of item with Some "chat.say" -> Ok Say | Some "changes.rule" -> Ok Rule_changes | _ -> misshaped "chat.acts" "chat.say or changes.rule")
        top.acts
    in
    make ~opens ~previews ~listening ~appears ~acts

  let lines t =
    let subjects (kind : Protocol.subject_kind) =
      match kind with
      | Subject_file_changed -> "changed files"
      | Subject_file_read -> "files the agents read"
      | Subject_changes -> "a chat's changes"
      | Subject_link -> "links"
      | Subject_command_ran -> "commands the agents ran"
    in
    List.map (fun (opener : opener) -> "Open " ^ subjects opener.subject ^ " from a chat when you pick it") t.opens
    @ List.map (fun (preview : preview) -> "Preview " ^ subjects preview.subject ^ " in a chat's thread") t.previews
    @ (match t.listening with
      | Deaf -> []
      | Listening { reading = Blind; _ } -> [ "Know when I'm in a chat and for how long — not what I or the agents write" ]
      | Listening { reading = Words; _ } -> [ "Know when I'm in a chat and for how long"; "Read what I and the agents write in my chats" ])
    @ List.map
        (fun (place : Chat_api.Appearance.place) ->
          match place with
          | Inline -> "Appear in my chats as a card"
          | Banner -> "Appear in my chats as a banner over the composer"
          | Cover seconds -> Printf.sprintf "Cover the screen for up to %d seconds — always with Skip; the agents keep working" (Chat_api.Seconds.to_int seconds))
        t.appears
    @ List.map (function Say -> "Say in the chat it opened from" | Rule_changes -> "Accept or discard the changed files it opened") t.acts
end

module Bar = struct
  let to_json (t : Chat_api.Bar.t) =
    match t with
    | No_bar -> `Null
    | Bar { time; reach } ->
        (Wire.bar_written_to_json
           {
             knows = (match time with No_time -> None | Active_time -> Some [ "time.active" ]);
             shows = (match reach with In_bar_only -> "bar" | Above_apps -> "above");
           }
          :> Yojson.Safe.t)

  let of_json json : (Chat_api.Bar.t, _) result =
    let open Result.Syntax in
    let* (bar : Wire.bar) = shaped "bar" [ "knows"; "shows" ] Wire.bar_of_json json in
    let* time =
      match Option.map (fun knows -> Option.map (List.map text_of) (items_of knows)) bar.knows with
      | None | Some (Some []) -> Ok Chat_api.Bar.No_time
      | Some (Some [ Some "time.active" ]) -> Ok Chat_api.Bar.Active_time
      | Some _ -> misshaped "bar.knows" "[ \"time.active\" ], or left out"
    in
    let* reach =
      match Option.map text_of bar.shows with
      | Some (Some "bar") -> Ok Chat_api.Bar.In_bar_only
      | Some (Some "above") -> Ok Chat_api.Bar.Above_apps
      | Some _ -> misshaped "bar.shows" "bar or above"
      | None -> Error (`App (Missing "bar.shows"))
    in
    Ok (Chat_api.Bar.Bar { time; reach })

  let lines (t : Chat_api.Bar.t) =
    match t with
    | No_bar -> []
    | Bar { time; reach } ->
        (match time with No_time -> [] | Active_time -> [ "Know how long I'm in TeaIDE — not which app I'm in, nor what I or the agents write" ])
        @ [
            (match reach with
            | In_bar_only -> "Sit in the app bar"
            | Above_apps -> "Show above any app — a card in the open chat, a banner over the rest; until then only its place in the bar");
          ]
end

module Server = struct
  type registry = Npm | Pypi
  type reach = Nowhere | Anywhere | Only of string * string list
  type browser = No_browser | Headless_browser
  type files = No_server_files | Own_data

  type local = {
    registry : registry;
    package : string;
    version : Version.t;
    args : string list;
    secrets : string list;
    uses : string list;
    network : reach;
    browser : browser;
    files : files;
  }

  type sign_in = Oauth | Token of string | Anonymous
  type remote = { url : string; host : string; sign_in : sign_in }
  type program = Local of local | Remote of remote
  type t = { name : Name.t; program : program }

  let registry_name = function Npm -> "npm" | Pypi -> "pypi"

  let of_json json =
    let open Result.Syntax in
    let* (server : Wire.server) =
      shaped "server" [ "name"; "npm"; "pypi"; "version"; "args"; "secrets"; "uses"; "network"; "browser"; "files"; "url"; "sign_in" ] Wire.server_of_json json
    in
    let text field expected parsed = function
      | Some value -> Option.fold ~none:(misshaped field expected) ~some:Result.ok (Option.bind (text_of value) parsed)
      | None -> Error (`App (Missing field))
    in
    let listed field expected parsed =
      Option.fold ~none:(Ok [])
        ~some:(fun given ->
          Option.fold ~none:(misshaped field expected)
            ~some:(fun items ->
              List.fold_right
                (fun item kept ->
                  Result.bind kept (fun kept ->
                      Option.fold ~none:(misshaped field expected) ~some:(fun item -> Ok (item :: kept)) (Option.bind (text_of item) parsed)))
                items (Ok []))
            (items_of given))
    in
    let variable text =
      match (String.length text, String.length text <= 64) with
      | 0, _ | _, false -> None
      | _, true -> (
          match (text.[0], String.for_all (function 'A' .. 'Z' | '0' .. '9' | '_' -> true | _ -> false) text) with
          | 'A' .. 'Z', true -> Some text
          | _ -> None)
    in
    let* name = text "server.name" "lowercase words joined by hyphens, such as playwright" Name.of_string server.name in
    match server.url with
    | Some url -> (
        let addressed text =
          Option.bind
            (match String.starts_with ~prefix:"https://" text with true -> Some (String.sub text 8 (String.length text - 8)) | false -> None)
            (fun rest ->
              let host = List.hd (String.split_on_char '/' (List.hd (String.split_on_char '?' rest))) in
              match
                ( String.length text <= 2000,
                  host_name host && not (String.contains host '*'),
                  String.exists (function '#' | '@' | ' ' | '\000' | '\n' | '\r' | '\t' -> true | _ -> false) text )
              with
              | true, true, false -> Some (text, host)
              | _ -> None)
        in
        match List.filter_map Fun.id [ server.npm; server.pypi; server.version; server.args; server.secrets; server.uses; server.network; server.browser; server.files ] with
        | _ :: _ -> misshaped "server" "a remote server with only name, url and sign_in, or a package with no url"
        | [] ->
            let* url, host = text "server.url" "an https address such as https://mcp.linear.app/mcp" addressed (Some url) in
            let* sign_in =
              match Option.map (fun given -> (text_of given, Derived.Foreign.read Wire.token_of_json given)) server.sign_in with
              | None -> Error (`App (Missing "server.sign_in"))
              | Some (Some "oauth", _) -> Ok Oauth
              | Some (Some "none", _) -> Ok Anonymous
              | Some (None, Ok { token = Some token }) ->
                  text "server.sign_in.token" "a variable such as GITHUB_PERSONAL_ACCESS_TOKEN" (fun text -> Option.map (fun variable -> Token variable) (variable text)) (Some token)
              | Some _ -> misshaped "server.sign_in" "oauth, none, or {\"token\": \"VARIABLE\"}"
            in
            Ok { name; program = Remote { url; host; sign_in } })
    | None ->
        let packaged registry text =
          let scoped, bare =
            match (String.starts_with ~prefix:"@" text, String.index_opt text '/') with
            | true, Some slash -> (Some (String.sub text 1 (slash - 1)), String.sub text (slash + 1) (String.length text - slash - 1))
            | true, None | false, _ -> (None, text)
          in
          let word allowed part = part <> "" && (match part.[0] with 'a' .. 'z' | '0' .. '9' -> true | _ -> false) && String.for_all allowed part in
          let npm = function 'a' .. 'z' | '0' .. '9' | '-' | '.' | '_' -> true | _ -> false in
          let pypi = function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '.' | '_' -> true | _ -> false in
          match (registry, scoped, String.length text <= 214) with
          | Npm, Some scope, true when word npm scope && word npm bare -> Some (Npm, text)
          | Npm, None, true when word npm bare -> Some (Npm, text)
          | Pypi, None, true when word pypi (String.lowercase_ascii bare) -> Some (Pypi, text)
          | (Npm | Pypi), _, _ -> None
        in
        let* registry, package =
          match (server.npm, server.pypi, server.sign_in) with
          | _, _, Some _ -> misshaped "server.sign_in" "only on a remote server, one with a url"
          | Some npm, None, None -> text "server.npm" "an npm package such as @playwright/mcp" (packaged Npm) (Some npm)
          | None, Some pypi, None -> text "server.pypi" "a PyPI package such as mcp-server-time" (packaged Pypi) (Some pypi)
          | Some _, Some _, None -> misshaped "server" "one package: npm or pypi, not both"
          | None, None, None -> Error (`App (Missing "server.npm"))
        in
        let* version = text "server.version" "the exact version it runs, major.minor.patch, such as 0.0.86" Version.of_string server.version in
        let* args = listed "server.args" "a list of arguments" (fun arg -> match arg <> "" && not (String.contains arg '\000') with true -> Some arg | false -> None) server.args in
        let* secrets = listed "server.secrets" "a list of variables such as NETLIFY_PERSONAL_ACCESS_TOKEN" variable server.secrets in
        let* () = once "server.secrets" Fun.id secrets in
        let* uses =
          listed "server.uses" "a list of your own folders such as ~/.aws"
            (fun path ->
              match (String.starts_with ~prefix:"~/" path, String.split_on_char '/' (String.sub path 2 (max 0 (String.length path - 2)))) with
              | true, (_ :: _ as parts)
                when List.for_all (fun part -> part <> "" && part <> "." && part <> ".." && not (String.exists (function '\\' | '\000' | '\n' | '~' -> true | _ -> false) part)) parts ->
                  Some path
              | _ -> None)
            server.uses
        in
        let* () = once "server.uses" Fun.id uses in
        let* network =
          match Option.map (fun network -> (text_of network, Derived.Foreign.read Wire.hosts_of_json network)) server.network with
          | None | Some (Some "none", _) -> Ok Nowhere
          | Some (Some "any", _) -> Ok Anywhere
          | Some (None, Ok { hosts = Some hosts }) -> (
              match Option.map (List.map text_of) (items_of hosts) with
              | Some (_ :: _ as given) -> (
                  let hosts = List.filter_map (function Some host when host_name host -> Some host | _ -> None) given in
                  match (List.compare_lengths hosts given, hosts) with
                  | 0, first :: rest -> Result.map (fun () -> Only (first, rest)) (once "server.network.hosts" Fun.id (first :: rest))
                  | _ -> misshaped "server.network.hosts" "host names such as context7.com")
              | Some [] | None -> misshaped "server.network" "none, any, or {\"hosts\": [...]}")
          | Some _ -> misshaped "server.network" "none, any, or {\"hosts\": [...]}"
        in
        let* browser =
          match Option.map text_of server.browser with
          | None | Some (Some "none") -> Ok No_browser
          | Some (Some "headless") -> Ok Headless_browser
          | Some _ -> misshaped "server.browser" "none or headless"
        in
        let* files =
          match Option.map text_of server.files with
          | None | Some (Some "none") -> Ok No_server_files
          | Some (Some "data") -> Ok Own_data
          | Some _ -> misshaped "server.files" "none or data"
        in
        Ok { name; program = Local { registry; package; version; args; secrets; uses; network; browser; files } }

  let to_json t =
    ((match t.program with
     | Local local ->
        Wire.server_written_to_json
           {
             name = Name.to_string t.name;
             npm = (match local.registry with Npm -> Some local.package | Pypi -> None);
             pypi = (match local.registry with Pypi -> Some local.package | Npm -> None);
             version = Version.to_string local.version;
             args = (match local.args with [] -> None | args -> Some args);
             secrets = (match local.secrets with [] -> None | secrets -> Some secrets);
             uses = (match local.uses with [] -> None | uses -> Some uses);
             network =
               Foreign
                 (match local.network with
                 | Nowhere -> Jsonkit.Primitives.string_to_json "none"
                 | Anywhere -> Jsonkit.Primitives.string_to_json "any"
                 | Only (first, rest) -> Wire.listed_to_json { hosts = first :: rest });
             browser = (match local.browser with No_browser -> "none" | Headless_browser -> "headless");
             files = (match local.files with No_server_files -> "none" | Own_data -> "data");
           }
     | Remote remote ->
        Wire.remote_written_to_json
           {
             name = Name.to_string t.name;
             url = remote.url;
             sign_in =
               Foreign
                 (match remote.sign_in with
                 | Oauth -> Jsonkit.Primitives.string_to_json "oauth"
                 | Anonymous -> Jsonkit.Primitives.string_to_json "none"
                 | Token variable -> Wire.token_written_to_json { token = variable });
           })
      :> Yojson.Safe.t)
end

type network = No_network | Hosts of string * string list
type files = No_files | Files of Handler.Ceiling.access
type commands = No_commands [@name "none"] | Commands [@name "run"] [@@deriving json] [@@compact_variants]
type people = No_people [@name "none"] | See_people [@name "see"] | Invite_people [@name "invite"] [@@deriving json] [@@compact_variants]

type devices = No_devices [@name "none"] | See_devices [@name "see"] | Pair_devices [@name "pair"] | Reach_devices [@name "reach"]
[@@deriving json] [@@compact_variants]

type account = No_account [@name "none"] | See_account [@name "see"] | Sign_in_account [@name "sign-in"] [@@deriving json] [@@compact_variants]

type rights = {
  modules : (string * Handler.Ceiling.access) list;
  calls : string list;
  files : files;
  commands : commands;
  network : network;
  people : people;
  devices : devices;
  account : account;
}

type t = {
  name : Name.t;
  title : string;
  version : Version.t;
  author : string;
  kinds : Kind.t * Kind.t list;
  scheme : Scheme_name.t option;
  rights : rights;
  server : Server.t option;
  chat : Chat.t;
  bar : Chat_api.Bar.t;
  entries : string * string list;
}

let rights ~modules ~calls ~files ~commands ~network ~people ~devices ~account =
  let open Result.Syntax in
  let named text =
    let part index word =
      word <> ""
      && (match (index, word.[0]) with 0, 'a' .. 'z' -> true | 0, _ -> false | _, ('a' .. 'z' | 'A' .. 'Z') -> true | _, _ -> false)
      && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' -> true | _ -> false) word
    in
    List.for_all Fun.id (List.mapi part (String.split_on_char '.' text))
  in
  let called text =
    match String.index_opt text '.' with
    | Some dot ->
        named (String.sub text 0 dot)
        && dot + 1 < String.length text
        && String.for_all (function ' ' | '\t' | '\n' | '\r' | '"' -> false | _ -> true) text
    | None -> false
  in
  let* () = once "rights.modules" Fun.id (List.map fst modules) in
  let* () = once "rights.calls" Fun.id calls in
  let* () =
    Option.fold ~none:(Ok ()) ~some:(fun _ -> misshaped "rights.modules" "a module name such as jira or api.Github")
      (List.find_opt (fun (name, _) -> not (named name)) modules)
  in
  let* () =
    Option.fold ~none:(Ok ()) ~some:(fun _ -> misshaped "rights.calls" "a call's full name such as teaide.open_file")
      (List.find_opt (fun call -> not (called call)) calls)
  in
  let sections = [ "people"; "phone"; "cloud" ] in
  let* () =
    Option.fold ~none:(Ok ())
      ~some:(fun (name, _) -> misshaped ("rights.modules." ^ name) "left out: people, devices and the account have their own sections, rights.people, rights.devices and rights.account")
      (List.find_opt (fun (name, _) -> List.mem (List.hd (String.split_on_char '.' name)) sections) modules)
  in
  let* () =
    Option.fold ~none:(Ok ())
      ~some:(fun call -> misshaped ("rights.calls." ^ call) "left out: people, devices and the account have their own sections, rights.people, rights.devices and rights.account")
      (List.find_opt (fun call -> List.mem (List.hd (String.split_on_char '.' call)) sections) calls)
  in
  let* () =
    match network with
    | No_network -> Ok ()
    | Hosts (first, rest) ->
        let* () = once "rights.network.hosts" Fun.id (first :: rest) in
        Option.fold ~none:(Ok ()) ~some:(fun _ -> misshaped "rights.network.hosts" "host names such as api.example.com")
          (List.find_opt
             (fun host -> not (host_name host))
             (first :: rest))
  in
  Ok { modules = List.sort compare modules; calls = List.sort compare calls; files; commands; network; people; devices; account }

let make ~name ~title ~version ~author ~kinds ~scheme ~rights ~server ~chat ~bar ~entries =
  let open Result.Syntax in
  let* () =
    match (List.find_map (function Kind.Server | Filesystem as kind -> Some kind | View | Canvas | Agent | Layer | Game -> None) (fst kinds :: snd kinds), scheme) with
    | Some _, Some _ | None, None -> Ok ()
    | Some _, None -> Error (`App (Missing "scheme"))
    | None, Some _ -> misshaped "scheme" "left out: only a server or a filesystem answers a scheme"
  in
  let line text = String.trim text <> "" && not (String.contains text '\n') in
  let* () = if line title then Ok () else misshaped "title" "one line of text" in
  let* () = if line author then Ok () else misshaped "author" "one line of text" in
  let* () = once "kinds" Kind.to_string (fst kinds :: snd kinds) in
  let* () = once "entries" Fun.id (fst entries :: snd entries) in
  let* () =
    if
      List.for_all
        (fun entry ->
          entry <> ""
          && (match entry.[0] with 'A' .. 'Z' -> true | _ -> false)
          && String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> true | _ -> false) entry)
        (fst entries :: snd entries)
    then Ok ()
    else misshaped "entries" "module names such as StarField"
  in
  Ok { name; title; version; author; kinds; scheme; rights; server; chat; bar; entries }

let to_json t =
  let access_to_string : Handler.Ceiling.access -> string = function Reads -> "reads" | Acts -> "acts" in
  (Wire.written_to_json
     {
       name = Name.to_string t.name;
       title = t.title;
       version = Version.to_string t.version;
       author = t.author;
       kinds = List.map Kind.to_string (fst t.kinds :: snd t.kinds);
       scheme = Option.map Scheme_name.to_string t.scheme;
       rights =
         {
           modules = Keyed (List.map (fun (name, access) -> (name, access_to_string access)) t.rights.modules);
           calls = t.rights.calls;
           files = (match t.rights.files with No_files -> "none" | Files access -> access_to_string access);
           commands = Derived.Word.said commands_to_json t.rights.commands;
           network =
             Foreign
               (match t.rights.network with
               | No_network -> Jsonkit.Primitives.string_to_json "none"
               | Hosts (first, rest) -> Wire.listed_to_json { hosts = first :: rest });
           people = (match t.rights.people with No_people -> None | (See_people | Invite_people) as people -> Some (Derived.Word.said people_to_json people));
           devices =
             (match t.rights.devices with
             | No_devices -> None
             | (See_devices | Pair_devices | Reach_devices) as devices -> Some (Derived.Word.said devices_to_json devices));
           account = (match t.rights.account with No_account -> None | (See_account | Sign_in_account) as account -> Some (Derived.Word.said account_to_json account));
         };
       server = Option.map (fun server -> Derived.Foreign.taken (Server.to_json server)) t.server;
       chat = (match t.chat = Chat.none with true -> None | false -> Some (Derived.Foreign.taken (Chat.to_json t.chat)));
       bar = (match t.bar with No_bar -> None | Bar _ -> Some (Derived.Foreign.taken (Bar.to_json t.bar)));
       entries = fst t.entries :: snd t.entries;
     }
    :> Yojson.Safe.t)

let of_json json =
  let open Result.Syntax in
  let text field expected parsed value = Option.fold ~none:(misshaped field expected) ~some:Result.ok (Option.bind (text_of value) parsed) in
  let texts field expected parsed value =
    Option.fold ~none:(misshaped field ("a list of " ^ expected))
      ~some:(fun items -> List.fold_right (fun item kept -> Result.bind kept (fun kept -> Result.map (fun item -> item :: kept) (text field expected parsed item))) items (Ok []))
      (items_of value)
  in
  let some_of field = function [] -> misshaped field "at least one" | first :: rest -> Ok (first, rest) in
  let access field = text field "reads or acts" (function "reads" -> Some Handler.Ceiling.Reads | "acts" -> Some Acts | _ -> None) in
  let* (top : Wire.top) =
    shaped "" [ "name"; "title"; "version"; "author"; "kinds"; "scheme"; "rights"; "server"; "chat"; "bar"; "entries" ] Wire.top_of_json (Derived.Foreign.taken json)
  in
  let required field = Option.to_result ~none:(`App (Missing field)) in
  let* name = Result.bind (required "name" top.name) (text "name" "lowercase words joined by hyphens, such as star-field" Name.of_string) in
  let* title = Result.bind (required "title" top.title) (text "title" "text" Option.some) in
  let* version = Result.bind (required "version" top.version) (text "version" "major.minor.patch, such as 0.1.0" Version.of_string) in
  let* author = Result.bind (required "author" top.author) (text "author" "text" Option.some) in
  let* kinds =
    Result.bind (required "kinds" top.kinds) (fun kinds ->
        Result.bind (texts "kinds" (String.concat ", " (List.map Kind.to_string Kind.all)) Kind.of_string kinds) (some_of "kinds"))
  in
  let* scheme =
    Option.fold ~none:(Ok None)
      ~some:(fun scheme -> Result.map Option.some (text "scheme" "lowercase letters and digits starting with a letter, such as recipes" Scheme_name.of_string scheme))
      top.scheme
  in
  let* entries = Result.bind (required "entries" top.entries) (fun entries -> Result.bind (texts "entries" "module names" Option.some entries) (some_of "entries")) in
  let* (given : Wire.rights) =
    Option.fold
      ~none:(Ok ({ modules = None; calls = None; files = None; commands = None; network = None; people = None; devices = None; account = None } : Wire.rights))
      ~some:(shaped "rights" [ "modules"; "calls"; "files"; "commands"; "network"; "people"; "devices"; "account" ] Wire.rights_of_json)
      top.rights
  in
  let* modules =
    Option.fold ~none:(Ok [])
      ~some:(fun modules ->
        Result.fold
          ~error:(fun _ -> misshaped "rights.modules" "an object of module names to reads or acts")
          ~ok:(fun (Derived.Keyed.Keyed members) ->
            Result.bind (once "rights.modules" Fun.id (List.map fst members)) (fun () ->
                List.fold_right
                  (fun (name, value) kept -> Result.bind kept (fun kept -> Result.map (fun access -> (name, access) :: kept) (access ("rights.modules." ^ name) value)))
                  members (Ok [])))
          (Derived.Foreign.read (Derived.Keyed.of_json Derived.Foreign.of_json) modules))
      given.modules
  in
  let* calls = Option.fold ~none:(Ok []) ~some:(texts "rights.calls" "call names" Option.some) given.calls in
  let* files =
    Option.fold ~none:(Ok No_files)
      ~some:(text "rights.files" "none, reads or acts" (function "none" -> Some No_files | "reads" -> Some (Files Reads) | "acts" -> Some (Files Acts) | _ -> None))
      given.files
  in
  let* commands =
    Option.fold ~none:(Ok No_commands) ~some:(text "rights.commands" "none or run" (Derived.Word.read commands_of_json)) given.commands
  in
  let* network =
    match Option.map (fun network -> (network, text_of network, Derived.Foreign.read (Derived.Keyed.of_json Derived.Foreign.of_json) network)) given.network with
    | None | Some (_, Some "none", _) -> Ok No_network
    | Some (network, None, Ok _) ->
        let* (hosts : Wire.hosts) = shaped "rights.network" [ "hosts" ] Wire.hosts_of_json network in
        Result.bind
          (Option.fold ~none:(Error (`App (Missing "rights.network.hosts"))) ~some:(texts "rights.network.hosts" "host names" Option.some) hosts.hosts)
          (fun hosts -> Result.map (fun (first, rest) -> Hosts (first, rest)) (some_of "rights.network.hosts" hosts))
    | Some _ -> misshaped "rights.network" "none, or {\"hosts\": [...]}"
  in
  let* people =
    Option.fold ~none:(Ok No_people)
      ~some:(text "rights.people" "none, see or invite" (Derived.Word.read people_of_json))
      given.people
  in
  let* devices =
    Option.fold ~none:(Ok No_devices)
      ~some:(text "rights.devices" "none, see, pair or reach" (Derived.Word.read devices_of_json))
      given.devices
  in
  let* account =
    Option.fold ~none:(Ok No_account)
      ~some:(text "rights.account" "none, see or sign-in" (Derived.Word.read account_of_json))
      given.account
  in
  let* rights = rights ~modules ~calls ~files ~commands ~network ~people ~devices ~account in
  let* server = Option.fold ~none:(Ok None) ~some:(fun server -> Result.map Option.some (Server.of_json server)) top.server in
  let* chat = Option.fold ~none:(Ok Chat.none) ~some:Chat.of_json top.chat in
  let* bar = Option.fold ~none:(Ok Chat_api.Bar.No_bar) ~some:Bar.of_json top.bar in
  make ~name ~title ~version ~author ~kinds ~scheme ~rights ~server ~chat ~bar ~entries

let parse text = match Yojson.Safe.from_string text with json -> of_json json | exception Yojson.Json_error report -> Error (`App (Not_json report))
let print t = Yojson.Safe.pretty_to_string (to_json t) ^ "\n"

let sectioned people devices account =
  List.map
    (fun call -> Handler.Ceiling.Call call)
    ((match people with
     | No_people -> []
     | See_people -> [ "listen.people.here"; "listen.people.agents"; "listen.people.project" ]
     | Invite_people -> [ "listen.people.here"; "listen.people.agents"; "listen.people.project"; "listen.people.invites"; "listen.people.secrets"; "people.invite"; "people.revoke" ])
    @ (match devices with
      | No_devices -> []
      | See_devices -> [ "listen.phone.paired"; "listen.phone.reach" ]
      | Pair_devices -> [ "listen.phone.paired"; "listen.phone.reach"; "listen.phone.asked"; "phone.pair"; "phone.revoke"; "phone.decline"; "phone.test" ]
      | Reach_devices -> [ "listen.phone.paired"; "listen.phone.reach"; "listen.phone.asked"; "phone.pair"; "phone.revoke"; "phone.decline"; "phone.test"; "phone.wifi" ])
    @ match account with
      | No_account -> []
      | See_account -> [ "listen.cloud.account"; "listen.cloud.devices"; "listen.cloud.waiting"; "listen.cloud.owner"; "listen.cloud.company" ]
      | Sign_in_account -> [ "listen.cloud.account"; "listen.cloud.devices"; "listen.cloud.waiting"; "listen.cloud.owner"; "listen.cloud.company"; "cloud.sign_in"; "cloud.sign_in_stop"; "cloud.sign_in_reopen"; "cloud.sign_out"; "cloud.revoke"; "cloud.company" ])

let grants rights =
  sectioned rights.people rights.devices rights.account
  @ List.map (fun (name, access) -> Handler.Ceiling.Module { name; access }) rights.modules
  @ List.map (fun call -> Handler.Ceiling.Call call) rights.calls
  @ (match rights.files with No_files -> [] | Files access -> [ Handler.Ceiling.Files access ])
  @ (match rights.commands with No_commands -> [] | Commands -> [ Handler.Ceiling.Commands ])
  @ match rights.network with No_network -> [] | Hosts (first, rest) -> [ Handler.Ceiling.Hosts (first :: rest) ]

type right = Requested of { line : string; row : Protocol.app_access_row } | Excluded of { label : string; line : string option }

type described_module = Audio [@name "audio"] [@@deriving to_json] [@@compact_variants]

let described t =
  let served = Option.map (fun (server : Server.t) -> Name.to_string server.name) t.server in
  let plain line = Requested { line; row = { label = None; detail = line } } in
  let row ~label ~detail line = Requested { line; row = { label = Some label; detail } } in
  let excluded label line = Excluded { label; line = (match (t.chat = Chat.none, t.bar) with true, No_bar -> Some line | _ -> None) } in
  let extra =
    (match t.rights.people with
    | No_people -> []
    | See_people -> [ "See who is here in this project and where they are" ]
    | Invite_people ->
        [ "See who is here in this project and where they are"; "Make and revoke invite links to this project as you, never with a role above yours" ])
  @ (match t.rights.devices with
    | No_devices -> []
    | See_devices -> [ "See the phones and tablets paired with this computer" ]
    | Pair_devices -> [ "See the phones and tablets paired with this computer"; "Pair a phone or tablet with this computer and unpair one, when you are its owner" ]
    | Reach_devices ->
        [
          "See the phones and tablets paired with this computer";
          "Pair a phone or tablet with this computer and unpair one, when you are its owner";
          "Let phones on this Wi-Fi reach this computer and stop them, when you are its owner";
        ])
  @ (match t.rights.account with
    | No_account -> []
    | See_account -> [ "See the TeaIDE account this computer is signed in to, and its devices" ]
    | Sign_in_account ->
        [
          "See the TeaIDE account this computer is signed in to, and its devices";
          "Sign this computer in to your TeaIDE account and out of it, and remove one of its devices, when you are its owner";
        ])
  @ Option.fold ~none:[]
      ~some:(fun (server : Server.t) ->
        let asked variable = "Asks you once for " ^ variable ^ ", kept in the app's own folder on this machine and given only to its server" in
        (match server.program with
        | Local local ->
            [
              "Runs " ^ local.package ^ " " ^ Version.to_string local.version ^ " from " ^ Server.registry_name local.registry
              ^ " on this machine, as you: TeaIDE does not sandbox it yet";
              (match local.network with
              | Nowhere -> "Its server's network: none"
              | Anywhere -> "Its server's network: any site"
              | Only (first, rest) -> "Its server's network: " ^ String.concat ", " (first :: rest));
            ]
            @ List.map asked local.secrets
            @ List.map (fun path -> "Its server uses your own sign-in on this machine: " ^ path) local.uses
            @ (match local.browser with No_browser -> [] | Headless_browser -> [ "Its server drives a headless browser with a fresh profile" ])
            @ (match local.files with No_server_files -> [] | Own_data -> [ "Its server keeps files in the app's own data folder" ])
        | Remote remote ->
            ("Connects to " ^ remote.url ^ ", a server its vendor runs, as you")
            ::
            (match remote.sign_in with
            | Oauth -> [ "You sign in to " ^ remote.host ^ " in your browser; its tokens stay in the app's own folder on this machine" ]
            | Token variable -> [ asked variable ]
            | Anonymous -> []))
        @ [ "Agents may call its " ^ Name.to_string server.name ^ " tools too; their changes still ask you" ])
      t.server
  @ Bar.lines t.bar @ Chat.lines t.chat
  in
  List.map
    (fun (name, access) ->
      match (name, (access : Handler.Ceiling.access)) with
      | "listen", _ -> plain "Follow feeds (listen)"
      | _ when Some name = served -> plain ("Use " ^ name ^ ", the server it brings: what you do in the app runs it without asking again")
      | _, Reads -> plain ("Read through " ^ name)
      | _, Acts ->
          let line = "Read and change through " ^ name ^ " (each change still asks you)" in
          if String.equal name (Derived.Word.said described_module_to_json Audio) then row ~label:"Microphone" ~detail:"Asks before recording" line
          else plain line)
    t.rights.modules
  @ List.map (fun call -> plain ("Call " ^ call)) t.rights.calls
  @ [
      (match t.rights.files with
      | No_files -> excluded "project files" "Project files: none"
      | Files Reads -> row ~label:"Project files" ~detail:"Read" "Project files: read"
      | Files Acts -> row ~label:"Project files" ~detail:"Read and write" "Project files: read and write");
      (match t.rights.commands with
      | No_commands -> excluded "commands" "Commands: none"
      | Commands -> row ~label:"Commands" ~detail:"Run project commands" "Commands: run them");
      (match t.rights.network with
      | No_network -> excluded "network" "Network: none"
      | Hosts (first, rest) ->
          let hosts = String.concat ", " (first :: rest) in
          row ~label:"Network" ~detail:hosts ("Network: " ^ hosts));
    ]
  @ List.map plain extra

let lines t =
  let rights = described t in
  match List.filter_map (function Requested { line; _ } -> Some line | Excluded _ -> None) rights with
  | [] -> List.filter_map (function Excluded { line; _ } -> line | Requested _ -> None) rights
  | asked -> asked

let access t =
  let rows, excluded = List.partition_map (function Requested { row; _ } -> Either.Left row | Excluded { label; _ } -> Right label) (described t) in
  { Protocol.rows; excluded }

let explained = function
  | Not_json report -> "app.json is not JSON: " ^ report
  | Missing field -> "app.json has no " ^ field ^ "."
  | Unknown field -> "app.json has a field it does not know: " ^ field ^ "."
  | Misshaped { field; expected } -> "app.json's " ^ field ^ " should be " ^ expected ^ "."
  | Repeated { field; value } -> "app.json's " ^ field ^ " names " ^ value ^ " twice."
