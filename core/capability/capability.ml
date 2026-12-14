module Origin = struct
  type t = string

  let of_string text =
    let text = String.lowercase_ascii (String.trim text) in
    let rest =
      Option.value ~default:text
        (List.find_map
           (fun scheme -> if String.starts_with ~prefix:scheme text then Some (String.sub text (String.length scheme) (String.length text - String.length scheme)) else None)
           [ "https://"; "http://" ])
    in
    let host = List.hd (String.split_on_char '/' (List.hd (String.split_on_char '?' (List.hd (String.split_on_char '#' rest))))) in
    match (host, String.exists (fun c -> not (match c with 'a' .. 'z' | '0' .. '9' | '.' | '-' | ':' | '[' | ']' -> true | _ -> false)) host) with
    | "", _ | _, true -> None
    | _, false -> Some host

  let to_string t = t
end

type t = Web | Browser of Origin.t

let offered = [ "web"; "browser" ]
let name = function Web -> "web" | Browser _ -> "browser"
let shown = function Web -> "the web" | Browser origin -> "the browser on " ^ origin

let of_protocol : Protocol.turn_capability -> t = function
  | Capability_web -> Web
  | Capability_browser { origin } -> Option.fold ~none:(Browser origin) ~some:(fun origin -> Browser origin) (Origin.of_string origin)

let to_protocol : t -> Protocol.turn_capability = function Web -> Capability_web | Browser origin -> Capability_browser { origin }

module Url = struct
  type t = { text : string; rest : string }

  let of_string text =
    let text = String.trim text in
    List.find_map
      (fun scheme ->
        match String.starts_with ~prefix:scheme (String.lowercase_ascii text) with
        | false -> None
        | true -> (
            let rest = String.sub text (String.length scheme) (String.length text - String.length scheme) in
            let host = List.hd (String.split_on_char '/' (List.hd (String.split_on_char '?' (List.hd (String.split_on_char '#' rest))))) in
            match (host, String.exists (fun c -> c = ' ' || c = '\n' || c = '\t' || c = '\r' || c = '"' || c = '<' || c = '>' || c = '\\') text) with
            | "", _ | _, true -> None
            | _, false -> Some { text; rest }))
      [ "https://"; "http://" ]

  let to_string t = t.text

  let shown t =
    match String.index_opt t.rest '/' with
    | Some at when at = String.length t.rest - 1 -> String.sub t.rest 0 at
    | Some _ | None -> t.rest
end

type tool = Search of string | Fetch of Url.t | Browse of { origin : Origin.t option; tool : string }

type call = Request of { capability : t; why : string } | Use of tool
type error = Not_a_capability_call | Unknown_capability of string | Missing of string | Not_a_url of string

let read ~integration ~tool arguments =
  let text key =
    match Yojson.Safe.Util.member key arguments with
    | `String value when String.trim value <> "" -> Ok (String.trim value)
    | _ -> Error (Missing key)
    | exception Yojson.Safe.Util.Type_error _ -> Error (Missing key)
  in
  match (integration, tool) with
  | "capabilities", "request" ->
      Result.bind (text "capability") (fun named ->
          Result.bind (text "why") (fun why ->
              match String.lowercase_ascii named with
              | "web" -> Ok (Request { capability = Web; why })
              | "browser" ->
                  let origin =
                    List.find_map Origin.of_string
                      (Result.fold ~ok:(fun origin -> [ origin ]) ~error:(fun _ -> []) (text "origin")
                      @ List.filter (fun word -> String.contains word ':' || String.contains word '.') (String.split_on_char ' ' why))
                  in
                  Option.to_result ~none:(Missing "origin") (Option.map (fun origin -> Request { capability = Browser origin; why }) origin)
              | _ -> Error (Unknown_capability named)))
  | "web", "search" -> Result.map (fun query -> Use (Search query)) (text "query")
  | "web", "fetch" ->
      Result.bind (text "url") (fun url -> Option.to_result ~none:(Not_a_url url) (Option.map (fun url -> Use (Fetch url)) (Url.of_string url)))
  | "browser", "open" ->
      Result.bind (text "url") (fun url ->
          Option.to_result ~none:(Not_a_url url) (Option.map (fun origin -> Use (Browse { origin = Some origin; tool })) (Origin.of_string url)))
  | "browser", ("read" | "click" | "type" | "screenshot" | "console" | "network") -> Ok (Use (Browse { origin = None; tool }))
  | _ -> Error Not_a_capability_call

type reply = Once | Always_here | Refused

let reply_of_protocol : Protocol.capability_reply -> reply = function
  | Capability_once -> Once
  | Capability_always -> Always_here
  | Capability_not_now -> Refused

let reply_to_protocol : reply -> Protocol.capability_reply = function
  | Once -> Capability_once
  | Always_here -> Capability_always
  | Refused -> Capability_not_now

type standing = { remembered : t list; answers : (t * reply) list }

let standing ~remembered = { remembered; answers = [] }
let answered standing capability reply = { standing with answers = (capability, reply) :: List.remove_assoc capability standing.answers }

type refusal = Not_requested of t | Put_off of t | Not_any_page
type allowed = Allowed of tool
type asking = Granted_already | Refused_already | Ask

let requested standing capability =
  match (List.mem capability standing.remembered, List.assoc_opt capability standing.answers) with
  | true, _ | false, Some (Once | Always_here) -> Granted_already
  | false, Some Refused -> Refused_already
  | false, None -> Ask

let reach standing tool =
  let needed capability =
    match requested standing capability with
    | Granted_already -> Ok (Allowed tool)
    | Refused_already -> Error (Put_off capability)
    | Ask -> Error (Not_requested capability)
  in
  match tool with
  | Search _ | Fetch _ -> needed Web
  | Browse { origin = Some origin; _ } -> needed (Browser origin)
  | Browse { origin = None; _ } ->
      Option.fold ~none:(Error (Not_any_page)) ~some:(fun _ -> Ok (Allowed tool))
        (List.find_opt
           (function Browser _, (Once | Always_here) -> true | Browser _, Refused | Web, _ -> false)
           (List.map (fun capability -> (capability, Once)) standing.remembered @ standing.answers))

let allowed (Allowed tool) = tool

let explained = function
  | Not_requested Web ->
      "this turn cannot reach the web yet: call Capabilities.request { capability = \"web\", why = <what you want to look up> } and the \
       person will answer; once they allow it, Web.search and Web.fetch work in this same turn"
  | Put_off Web -> "the person did not allow the web now: answer from what you already know, and say plainly that you did not check the web"
  | Not_requested (Browser origin) ->
      "this turn cannot use the browser on " ^ origin ^ " yet: call Capabilities.request { capability = \"browser\", why = \"" ^ origin
      ^ "\" } and the person will answer; once they allow it, BrowserTools.open and the other browser tools work in this same turn"
  | Put_off (Browser origin) -> "the person did not allow the browser on " ^ origin ^ " now: answer without it, and say plainly that you did not look"
  | Not_any_page ->
      "this turn has no page to act on: call Capabilities.request { capability = \"browser\", why = <the page's origin, such as \"127.0.0.1:3000\"> }, then BrowserTools.open { url = ... }"

module Remembered = struct
  type error = Unwritable of { path : string; report : string }

  let file () = Filename.concat (Trust.config ()) "capabilities.json"

  let all () =
    let open Yojson.Safe.Util in
    match Yojson.Safe.from_file (file ()) with
    | exception (Sys_error _ | Yojson.Json_error _) -> []
    | json ->
        List.filter_map
          (fun entry ->
            match (member "place" entry, member "capabilities" entry) with
            | `String place, `List named ->
                Some
                  ( place,
                    List.filter_map
                      (function
                        | `String "web" -> Some Web
                        | `String named when String.starts_with ~prefix:"browser:" named ->
                            Option.map (fun origin -> Browser origin) (Origin.of_string (String.sub named 8 (String.length named - 8)))
                        | _ -> None)
                      named )
            | _ -> None
            | exception Type_error _ -> None)
          (match member "places" json with `List entries -> entries | _ -> [] | exception Type_error _ -> [])

  let read ~place = Option.value ~default:[] (List.assoc_opt place (all ()))

  let written path json =
    let temporary = Printf.sprintf "%s.%d.tmp" path (Unix.getpid ()) in
    let rec made dir =
      match Unix.mkdir dir 0o700 with
      | () | (exception Unix.Unix_error (Unix.EEXIST, _, _)) -> ()
      | exception Unix.Unix_error (Unix.ENOENT, _, _) ->
          made (Filename.dirname dir);
          made dir
    in
    try
      made (Filename.dirname path);
      let descriptor = Unix.openfile temporary [ O_WRONLY; O_CREAT; O_TRUNC; O_CLOEXEC ] 0o600 in
      let channel = Unix.out_channel_of_descr descriptor in
      Fun.protect ~finally:(fun () -> close_out channel) (fun () -> output_string channel (Yojson.Safe.pretty_to_string json ^ "\n"));
      Unix.rename temporary path;
      Ok ()
    with Sys_error report | Unix.Unix_error (_, _, report) ->
      (try Sys.remove temporary with Sys_error _ -> ());
      Error (`Capability (Unwritable { path; report }))

  let keep ~place capability =
    let places = List.remove_assoc place (all ()) @ [ (place, List.sort_uniq compare (capability :: read ~place)) ] in
    written (file ())
      (`Assoc
        [
          ( "places",
            `List
              (List.map
                 (fun (place, kept) ->
                   `Assoc [ ("place", `String place); ("capabilities", `List (List.map (function Web -> `String "web" | Browser origin -> `String ("browser:" ^ origin)) kept)) ])
                 places) );
        ])
end

module Network = struct
  module Host = struct
    type t = string

    let of_string text =
      let trimmed = String.lowercase_ascii (String.trim text) in
      let host = match String.ends_with ~suffix:"." trimmed with true -> String.sub trimmed 0 (String.length trimmed - 1) | false -> trimmed in
      match
        ( String.exists (fun c -> not (match c with 'a' .. 'z' | '0' .. '9' | '.' | '-' -> true | _ -> false)) host,
          List.exists (( = ) "") (String.split_on_char '.' host) )
      with
      | true, _ | _, true -> None
      | false, false -> Some host

    let to_string t = t
  end

  type t = Host.t list

  let unreachable = "teaide.invalid"
  let allowing hosts = List.sort_uniq String.compare hosts
  let net t = unreachable :: t

  let blocked t output =
    let opening = "teagent: blocked connections to " and closing = ", which the profile's net does not list" in
    let named =
      List.concat_map
        (fun line ->
          let line = String.trim line in
          match String.starts_with ~prefix:opening line && String.ends_with ~suffix:closing line with
          | false -> []
          | true ->
              List.filter_map
                (fun target -> Option.bind (String.rindex_opt target ':') (fun at -> Host.of_string (String.sub target 0 at)))
                (String.split_on_char ','
                   (String.sub line (String.length opening) (String.length line - String.length opening - String.length closing))))
        (String.split_on_char '\n' output)
    in
    List.fold_left
      (fun kept host -> match List.mem host kept || List.mem host t || host = unreachable with true -> kept | false -> kept @ [ host ])
      [] named

  let file () = Filename.concat (Trust.config ()) "network.json"

  let all () =
    let open Yojson.Safe.Util in
    match Yojson.Safe.from_file (file ()) with
    | exception (Sys_error _ | Yojson.Json_error _) -> []
    | json ->
        List.filter_map
          (fun entry ->
            match (member "place" entry, member "hosts" entry) with
            | `String place, `List hosts -> Some (place, List.filter_map (function `String host -> Host.of_string host | _ -> None) hosts)
            | _ -> None
            | exception Type_error _ -> None)
          (match member "places" json with `List entries -> entries | _ -> [] | exception Type_error _ -> [])

  let remembered ~place = Option.value ~default:[] (List.assoc_opt place (all ()))

  let remember ~place hosts =
    Remembered.written (file ())
      (`Assoc
        [
          ( "places",
            `List
              (List.map
                 (fun (place, kept) -> `Assoc [ ("place", `String place); ("hosts", `List (List.map (fun host -> `String host) kept)) ])
                 (List.remove_assoc place (all ()) @ [ (place, allowing (hosts @ remembered ~place)) ])) );
        ])
end
