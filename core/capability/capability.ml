module Origin = struct
  type t = string

  (** The schemes of an address that open a file of this computer. *)
  type scheme = File [@name "file"] [@@deriving of_json] [@@compact_variants]

  let file text =
    let uri = Uri.of_string (String.trim text) in
    Option.map (fun File -> Uri.pct_decode (Uri.path uri)) (Option.bind (Uri.scheme uri) (Derived.Word.read scheme_of_json))

  let of_string text =
    let served () =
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
    in
    Option.fold ~none:(served ()) ~some:Option.some (file text)

  let to_string t = t
end

type t = Web | Browser of Origin.t | Projects of string | Server of { server : string; tool : string } | Github

let shown = function Web -> "the web" | Browser origin -> "the browser on " ^ origin | Projects folder -> "projects under " ^ folder | Server { server; tool } -> tool ^ " of the MCP server " ^ server | Github -> "reading GitHub"

let to_protocol : t -> Protocol.turn_capability = function
  | Web -> Capability_web | Browser origin -> Capability_browser { origin } | Projects folder -> Capability_projects { folder } | Server { server; tool } -> Capability_server { server; tool }
  | Github -> Capability_github { use = Github_reads }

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
type error = Not_a_capability_call | Malformed of string | No_origin | Not_a_url of string

module Arguments = struct
  open Jsonkit.Primitives

  type offer = Web [@name "web"] | Browser [@name "browser"] [@@deriving json, jsonschema] [@@compact_variants]

  type request = {
    capability : offer; [@description "The capability: web or browser."]
    why : Derived.Words.t;
        [@description
          "For web, what you want to look up, as the search words, in the person's language; the person reads it in \"search the web for …\". \
           For browser, the page's origin, such as 127.0.0.1:3000."]
  }
  [@@deriving json, jsonschema]

  type search = { query : Derived.Words.t [@description "What to search for, in the words a search engine wants."] } [@@deriving json, jsonschema]
  type page = { url : Derived.Words.t [@description "The page's address."] } [@@deriving json, jsonschema]
  type place = { origin : string option [@option] } [@@deriving of_json]

  let request = { Derived.schema = request_jsonschema; of_json = request_of_json }
  let search = { Derived.schema = search_jsonschema; of_json = search_of_json }
  let page = { Derived.schema = page_jsonschema; of_json = page_of_json }
end

let read ~integration ~tool arguments =
  let given kind found = Result.bind (Result.map_error (fun (`Arguments why) -> Malformed why) (Derived.given kind arguments)) found in
  match (integration, tool) with
  | "capabilities", "request" ->
      given Arguments.request (fun { capability; why } ->
          let why = Derived.Words.said why in
          match capability with
          | Web -> Ok (Request { capability = Web; why })
          | Browser ->
              let named = Result.fold ~ok:(fun ({ origin } : Arguments.place) -> Option.to_list origin) ~error:(fun (`Derived _) -> []) (Derived.read Arguments.place_of_json arguments) in
              Option.to_result ~none:No_origin
                (Option.map
                   (fun origin -> Request { capability = Browser origin; why })
                   (List.find_map Origin.of_string
                      (named @ List.filter (fun word -> String.contains word ':' || String.contains word '.') (String.split_on_char ' ' why)))))
  | "web", "search" -> given Arguments.search (fun { query } -> Ok (Use (Search (Derived.Words.said query))))
  | "web", "fetch" ->
      given Arguments.page (fun { url } ->
          let url = Derived.Words.said url in
          Option.to_result ~none:(Not_a_url url) (Option.map (fun url -> Use (Fetch url)) (Url.of_string url)))
  | "browser", "open" ->
      given Arguments.page (fun { url } ->
          let url = Derived.Words.said url in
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
           (function Browser _, (Once | Always_here) -> true | Browser _, Refused | (Web | Projects _ | Server _ | Github), _ -> false)
           (List.map (fun capability -> (capability, Once)) standing.remembered @ standing.answers))

let allowed (Allowed tool) = tool

let explained = function
  | Not_requested Web ->
      "this turn cannot reach the web yet: call Capabilities.request with the capability web and why = <what you want to look up>, and the \
       person will answer; once they allow it, Web.search and Web.fetch work in this same turn"
  | Put_off Web -> "the person did not allow the web now: answer from what you already know, and say plainly that you did not check the web"
  | Not_requested (Browser origin) ->
      "this turn cannot use the browser on " ^ origin ^ " yet: call Capabilities.request with the capability browser and why = \"" ^ origin
      ^ "\", and the person will answer; once they allow it, BrowserTools.open and the other browser tools work in this same turn"
  | Put_off (Browser origin) -> "the person did not allow the browser on " ^ origin ^ " now: answer without it, and say plainly that you did not look"
  | Not_requested (Projects folder) -> "TeaIDE needs permission to find projects under " ^ folder
  | Put_off (Projects folder) -> "the person did not allow project search under " ^ folder
  | Not_requested (Server _ as tool) -> "the person is asked before " ^ shown tool ^ " runs"
  | Put_off (Server _ as tool) -> "the person did not allow " ^ shown tool ^ " now"
  | Not_requested Github -> "the person is asked before a command reads GitHub as them"
  | Put_off Github -> "the person did not allow reading GitHub now"
  | Not_any_page ->
      "this turn has no page to act on: call Capabilities.request with the capability browser and why = <the page's origin, such as \"127.0.0.1:3000\">, then BrowserTools.open { url = ... }"

module Remembered = struct
  type error = Unwritable of { path : string; report : string }

  let file () = Filename.concat (Trust.config ()) "capabilities.json"

  module Wire = struct
    open Jsonkit.Primitives
    open Derived.Lenient

    (** A capability kept by its name alone. *)
    type named = Web [@name "web"] | Github [@name "github"] [@@deriving json] [@@compact_variants]

    type tool = { server : string; tool : string } [@@deriving json]
    type place = { place : string option; [@option] capabilities : string list option; [@option] servers : tool list option [@option] [@drop_default] } [@@deriving json]
    type t = { places : place list option [@option] } [@@deriving json]
  end

  let all () =
    match Yojson.Safe.from_file (file ()) with
    | exception (Sys_error _ | Yojson.Json_error _) -> []
    | json -> (
        match Derived.read Wire.of_json json with
        | Ok { places = Some entries } ->
            List.filter_map
              (fun (entry : Wire.place) ->
                match (entry.place, entry.capabilities) with
                | Some place, Some named ->
                    Some
                      ( place,
                        List.filter_map
                          (fun name ->
                            match (Derived.Word.read Wire.named_of_json name, String.starts_with ~prefix:"browser:" name) with
                            | Some Web, _ -> Some Web
                            | Some Github, _ -> Some Github
                            | None, true -> Option.map (fun origin -> Browser origin) (Origin.of_string (String.sub name 8 (String.length name - 8)))
                            | None, false -> None)
                          named
                        @ List.map (fun ({ server; tool } : Wire.tool) -> Server { server; tool }) (Option.value ~default:[] entry.servers) )
                | _ -> None)
              entries
        | Ok _ | Error _ -> [])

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
      Fun.protect ~finally:(fun () -> close_out channel) (fun () -> output_string channel (Yojson.Basic.pretty_to_string json ^ "\n"));
      Unix.rename temporary path;
      Ok ()
    with Sys_error report | Unix.Unix_error (_, _, report) ->
      (try Sys.remove temporary with Sys_error _ -> ());
      Error (`Capability (Unwritable { path; report }))

  let keep ~place capability =
    let places = List.remove_assoc place (all ()) @ [ (place, List.sort_uniq compare (capability :: read ~place)) ] in
    let stored =
      List.map
        (fun (place, kept) : Wire.place ->
          {
            place = Some place;
            capabilities = Some (List.filter_map (function Web -> Some (Derived.Word.said Wire.named_to_json Web) | Github -> Some (Derived.Word.said Wire.named_to_json Github) | Browser origin -> Some ("browser:" ^ origin) | Projects _ | Server _ -> None) kept);
            servers =
              (match List.filter_map (function Server { server; tool } -> Some ({ server; tool } : Wire.tool) | Web | Browser _ | Projects _ | Github -> None) kept with
              | [] -> None
              | _ :: _ as tools -> Some tools);
          })
        places
    in
    written (file ()) (Wire.to_json { places = Some stored })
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

  module Wire = struct
    open Jsonkit.Primitives
    open Derived.Lenient

    type place = { place : string option; [@option] hosts : string list option [@option] } [@@deriving json]
    type t = { places : place list option [@option] } [@@deriving json]
  end

  let all () =
    match Yojson.Safe.from_file (file ()) with
    | exception (Sys_error _ | Yojson.Json_error _) -> []
    | json -> (
        match Derived.read Wire.of_json json with
        | Ok { places = Some entries } ->
            List.filter_map
              (fun (entry : Wire.place) ->
                match (entry.place, entry.hosts) with
                | Some place, Some hosts -> Some (place, List.filter_map Host.of_string hosts)
                | _ -> None)
              entries
        | Ok _ | Error _ -> [])

  let remembered ~place = Option.value ~default:[] (List.assoc_opt place (all ()))

  let remember ~place hosts =
    let places =
      List.map
        (fun (place, hosts) : Wire.place -> { place = Some place; hosts = Some hosts })
        (List.remove_assoc place (all ()) @ [ (place, allowing (hosts @ remembered ~place)) ])
    in
    Remembered.written (file ()) (Wire.to_json { places = Some places })
end
