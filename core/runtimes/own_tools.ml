open Jsonkit.Primitives
open Derived.Lenient

type ground = Outside | Unsettled

type ask =
  | Command of { line : string; why : string option; ground : ground }
  | Reading of string
  | Writing of string list
  | Reaching of string
  | Page of string
  | Words of string
  | Another of { tool : string; given : string option }

type recent = Recent of Native_session.runtime

let recent (runtime : Native_session.runtime) ~version =
  let oldest = match runtime with Claude_code -> [ 2; 1; 113 ] | Codex -> [ 0; 158; 0 ] in
  let numbers = List.map int_of_string_opt (String.split_on_char '.' version) in
  match List.compare_lengths numbers oldest with
  | 0 when List.compare (Option.compare Int.compare) numbers (List.map Option.some oldest) >= 0 -> Some (Recent runtime)
  | _ -> None

type fit = Fit

let fit installed (Recent runtime) =
  let ran program arguments =
    Lwt.catch
      (fun () ->
        Lwt.map
          (function Unix.WEXITED 0 -> Some Fit | WEXITED _ | WSIGNALED _ | WSTOPPED _ -> None)
          (Lwt_process.exec ~timeout:(Duration.to_seconds (Duration.of_seconds 5.)) ~stdin:`Dev_null ~stdout:`Dev_null ~stderr:`Dev_null (program, Array.of_list (program :: arguments))))
      (function Lwt.Canceled -> Lwt.fail Lwt.Canceled | _ -> Lwt.return_none)
  in
  match (Sys.file_exists "/usr/bin/sandbox-exec", runtime) with
  | true, _ -> Lwt.return_some Fit
  | false, Codex -> ran (Installed.path installed) [ "sandbox"; "--"; "/bin/true" ]
  | false, Claude_code ->
      Option.fold ~none:Lwt.return_none
        ~some:(fun _ -> ran "bwrap" [ "--ro-bind"; "/"; "/"; "--unshare-all"; "/bin/true" ])
        (Installed.of_program "socat")

type reach = Shut | Open of { fit : fit; secret : string list; fixed : string list; asked : ask -> Own_server.answer Lwt.t }

(** Claude Code's own tools a chat has, and the one its sandbox asks for the network by. *)
type tool =
  | Bash [@name "Bash"]
  | Read [@name "Read"]
  | Edit [@name "Edit"]
  | Write [@name "Write"]
  | Notebook_edit [@name "NotebookEdit"]
  | Web_fetch [@name "WebFetch"]
  | Web_search [@name "WebSearch"]
  | Network [@name "SandboxNetworkAccess"]
[@@deriving of_json] [@@compact_variants]

type input = {
  command : string option; [@option]
  description : string option; [@option]
  unfenced : bool option; [@key "dangerouslyDisableSandbox"] [@option]
  file_path : string option; [@option]
  notebook_path : string option; [@option]
  host : string option; [@option]
  url : string option; [@option]
  query : string option; [@option]
}
[@@deriving of_json]

type call = { tool : tool; input : input }

let called name given =
  Option.bind (Derived.Word.read tool_of_json name) (fun tool ->
      Option.map (fun input -> { tool; input }) (Option.bind given (fun given -> Result.to_option (Derived.Foreign.read input_of_json given))))

let of_claude name given =
  match called name given with
  | None -> Some (Another { tool = name; given = Own_server.given { server = ""; tool = name; arguments = given } })
  | Some { tool; input } -> (
      match tool with
      | Bash -> 
          Option.map
            (fun line -> Command { line; why = Derived.Words.spoken input.description; ground = (match input.unfenced with Some true -> Outside | Some false | None -> Unsettled) })
            input.command
      | Read -> Option.map (fun path -> Reading path) input.file_path
      | Edit | Write -> Option.map (fun path -> Writing [ path ]) input.file_path
      | Notebook_edit -> Option.map (fun path -> Writing [ path ]) input.notebook_path
      | Web_fetch -> Option.map (fun url -> Page url) input.url
      | Web_search -> Option.map (fun query -> Words query) input.query
      | Network -> Option.map (fun host -> Reaching host) input.host)

let script line =
  let shell = Re.compile (Re.Perl.re ~opts:[ `Dotall ] "^\\S*/(?:zsh|bash|sh) -l?c (?:'([^']*)'|\"((?:[^\"\\\\]|\\\\.)*)\"|([^\\s'\"]+))$") in
  let unescaped = Re.replace (Re.compile (Re.Perl.re "\\\\([\"\\\\$`])")) ~f:(fun found -> Re.Group.get found 1) in
  Option.value ~default:line
    (Option.bind (Re.exec_opt shell line) (fun found ->
         match (Re.Group.get_opt found 1, Re.Group.get_opt found 2, Re.Group.get_opt found 3) with
         | (Some _ as plain), _, _ | None, None, plain -> plain
         | None, Some quoted, _ -> Some (unescaped quoted)))

let doing ~key ~runtime { tool; input } =
  match tool with
  | Bash -> Option.map (fun line -> Streaming.Event.Running_command { key; line; why = Derived.Words.spoken input.description; runtime }) input.command
  | Web_fetch | Web_search -> Some Searching_web
  | Read | Edit | Write | Notebook_edit | Network -> None

(** What Claude Code tells of a finished call beside the words the model reads. *)

type shown = { lines : int option [@key "numLines"] [@option] } [@@deriving of_json]
type hits = { content : Derived.Foreign.t list option [@option] } [@@deriving of_json]
type detail = { file : shown option; [@option] results : Derived.Foreign.t list option [@option] } [@@deriving of_json]

let ended ~key { tool; input } ~seconds ~said ~detail =
  let detail = Option.bind detail (fun detail -> Result.to_option (Derived.Foreign.read detail_of_json detail)) in
  let told step = List.map (fun step -> Streaming.Event.Own_tool step) (Option.to_list step) in
  match tool with
  | Bash ->
      let failed = Re.exec_opt (Re.compile (Re.Perl.re "^Exit code (\\d+)\\n?")) said in
      let code = Option.bind failed (fun found -> int_of_string_opt (Re.Group.get found 1)) in
      let output = Option.fold ~none:said ~some:(fun found -> let from = Re.Group.stop found 0 in String.sub said from (String.length said - from)) failed in
      told
        (Option.bind input.command (fun line ->
             let why = Derived.Words.spoken input.description in
             match (code, detail) with
             | Some code, _ -> Some (Streaming.Event.Command_ran { key; line; why; code; seconds; output })
             | None, Some _ -> Some (Command_ran { key; line; why; code = 0; seconds; output })
             | None, None -> None))
      @ [ Streaming.Event.Files_touched ]
  | Read ->
      told
        (Option.bind input.file_path (fun path ->
             Option.map (fun (file : shown) -> Streaming.Event.File_read { path; lines = file.lines }) (Option.bind detail (fun detail -> detail.file))))
  | Edit | Write | Notebook_edit -> [ Files_touched ]
  | Web_fetch -> told (Option.bind detail (fun _ -> Option.map (fun url -> Streaming.Event.Page_read { url; output = said }) input.url))
  | Web_search ->
      told
        (Option.bind (Option.bind detail (fun detail -> detail.results)) (fun results ->
             let found result = Option.bind (Result.to_option (Derived.Foreign.read hits_of_json result)) (fun hits -> hits.content) in
             Option.map
               (fun query -> Streaming.Event.Web_searched { query; results = List.length (List.concat (List.filter_map found results)); output = said })
               input.query))
  | Network -> []
