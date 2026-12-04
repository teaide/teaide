type t = { program : string; model : string option; fallback : string option; effort : string option }
type prefix = { file : string; text : string }
type run = { argv : string list; environment : string array; prefix : prefix; input : string }

let of_args ~program args =
  let chosen t flag value =
    match (value, flag) with
    | "", _ -> t
    | value, _ when value.[0] = '-' -> t
    | value, "--model" -> { t with model = Some value }
    | value, "--fallback-model" -> { t with fallback = Some value }
    | value, "--effort" -> { t with effort = Some value }
    | _, _ -> t
  in
  let rec kept t = function
    | (("--model" | "--fallback-model" | "--effort") as flag) :: value :: rest when not (String.starts_with ~prefix:"-" value) -> kept (chosen t flag value) rest
    | arg :: rest ->
        kept
          (Option.fold ~none:t ~some:(fun at -> chosen t (String.sub arg 0 at) (String.sub arg (at + 1) (String.length arg - at - 1))) (String.index_opt arg '='))
          rest
    | [] -> t
  in
  kept { program; model = None; fallback = None; effort = None } args

let named t chosen = { t with model = Some chosen }
let model t = t.model
let program t = t.program

let choices t =
  List.concat_map
    (fun (flag, value) -> Option.fold ~none:[] ~some:(fun value -> [ flag; value ]) value)
    [ ("--model", t.model); ("--fallback-model", t.fallback); ("--effort", t.effort) ]

let shown t = (t.program :: "-p" :: choices t)

let transcript history =
  let words (message : Llm.message) =
    String.concat "" (List.map (function Llm.Text text -> text | Image { media; _ } -> "(an image, " ^ media ^ ", not shown here)") message.parts)
  in
  match history with
  | [ ({ Llm.role = User; _ } as message) ] -> words message
  | history ->
      String.concat "\n\n"
        (List.map (fun (message : Llm.message) -> (match message.role with User -> "## The harness\n\n" | Assistant -> "## You\n\n") ^ words message) history
        @ [ "## You" ])

let run t ~folder ~environment ?stable ~system history =
  let text = match Option.value stable ~default:system with "" -> "You answer TeaIDE's harness." | text -> text in
  let prefix = { file = Filename.concat folder (Digest.to_hex (Digest.string text) ^ ".md"); text } in
  let switched = [ "CLAUDE_CODE_DISABLE_CLAUDE_MDS"; "CLAUDE_CODE_DISABLE_AUTO_MEMORY" ] in
  {
    argv =
      (t.program
       :: [
            "-p";
            "--safe-mode";
            "--setting-sources";
            "";
            "--strict-mcp-config";
            "--disable-slash-commands";
            "--tools";
            "";
            "--no-session-persistence";
            "--exclude-dynamic-system-prompt-sections";
          ])
      @ choices t
      @ [ "--system-prompt-file"; prefix.file ]
      @ Streaming.Claude_code.flags;
    environment =
      Array.of_list
        (List.filter (fun binding -> not (List.exists (fun name -> String.starts_with ~prefix:(name ^ "=") binding) switched)) (Array.to_list environment)
        @ List.map (fun name -> name ^ "=1") switched);
    prefix;
    input = String.concat "\n\n" (List.filter (fun part -> part <> "") [ Option.fold ~none:"" ~some:(fun _ -> system) stable; transcript history ]);
  }
