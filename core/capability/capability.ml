type t = Web

let catalogue = [ Web ]
let name = function Web -> "web"
let of_protocol : Protocol.turn_capability -> t = function Capability_web -> Web
let to_protocol : t -> Protocol.turn_capability = function Web -> Capability_web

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

type tool = Search of string | Fetch of Url.t

let needs = function Search _ | Fetch _ -> Web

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
          Result.bind
            (Option.to_result ~none:(Unknown_capability named)
               (List.find_opt (fun capability -> name capability = String.lowercase_ascii named) catalogue))
            (fun capability -> Result.map (fun why -> Request { capability; why }) (text "why")))
  | "web", "search" -> Result.map (fun query -> Use (Search query)) (text "query")
  | "web", "fetch" ->
      Result.bind (text "url") (fun url -> Option.to_result ~none:(Not_a_url url) (Option.map (fun url -> Use (Fetch url)) (Url.of_string url)))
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

type refusal = Not_requested of t | Put_off of t
type allowed = Allowed of tool
type asking = Granted_already | Refused_already | Ask

let requested standing capability =
  match (List.mem capability standing.remembered, List.assoc_opt capability standing.answers) with
  | true, _ | false, Some (Once | Always_here) -> Granted_already
  | false, Some Refused -> Refused_already
  | false, None -> Ask

let reach standing tool =
  let capability = needs tool in
  match requested standing capability with
  | Granted_already -> Ok (Allowed tool)
  | Refused_already -> Error (Put_off capability)
  | Ask -> Error (Not_requested capability)

let allowed (Allowed tool) = tool

let explained = function
  | Not_requested Web ->
      "this turn cannot reach the web yet: call Capabilities.request { capability = \"web\", why = <what you want to look up> } and the \
       person will answer; once they allow it, Web.search and Web.fetch work in this same turn"
  | Put_off Web -> "the person did not allow the web now: answer from what you already know, and say plainly that you did not check the web"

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
                      (function `String named -> List.find_opt (fun capability -> name capability = named) catalogue | _ -> None)
                      named )
            | _ -> None
            | exception Type_error _ -> None)
          (match member "places" json with `List entries -> entries | _ -> [] | exception Type_error _ -> [])

  let read ~place = Option.value ~default:[] (List.assoc_opt place (all ()))

  let keep ~place capability =
    let path = file () in
    let places = List.remove_assoc place (all ()) @ [ (place, List.sort_uniq compare (capability :: read ~place)) ] in
    let json =
      `Assoc
        [
          ( "places",
            `List
              (List.map
                 (fun (place, kept) ->
                   `Assoc [ ("place", `String place); ("capabilities", `List (List.map (fun capability -> `String (name capability)) kept)) ])
                 places) );
        ]
    in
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
end
