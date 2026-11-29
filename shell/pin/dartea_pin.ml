module Commit = struct
  type t = string

  let of_string text =
    let text = String.lowercase_ascii (String.trim text) in
    match String.length text with
    | length when length >= 7 && length <= 40 && String.for_all (function '0' .. '9' | 'a' .. 'f' -> true | _ -> false) text -> Some text
    | _ -> None

  let to_string commit = commit
end

type t = Commit of Commit.t | Version of string
type checkout = { head : string; changed : string list; newer : string list }

type error =
  | Malformed of string
  | Unset of t
  | Missing of { pin : t; path : string }
  | Untracked of { pinned : Commit.t; path : string }
  | Elsewhere of { pinned : Commit.t; path : string; head : string }
  | Uncommitted of { pinned : Commit.t; path : string; files : string list }
  | Stale of { pinned : Commit.t; path : string; files : string list }
  | Other_version of { pinned : string; path : string; found : string }

let to_string = function Commit commit -> "commit " ^ commit | Version version -> "version " ^ version

module Verified = struct
  type t = { path : string; pinned : string }

  let path verified = verified.path
  let stamp verified ~digest = String.concat "\n" [ "path " ^ verified.path; verified.pinned; "digest " ^ digest; "" ]
end

let of_string text =
  let directives =
    List.filter
      (fun line -> line <> "" && not (String.starts_with ~prefix:"#" line))
      (List.map String.trim (String.split_on_char '\n' text))
  in
  let parsed line =
    match String.index_opt line ' ' with
    | None -> None
    | Some space -> (
        let value = String.trim (String.sub line (space + 1) (String.length line - space - 1)) in
        match String.sub line 0 space with
        | "commit" -> Option.map (fun commit -> Commit commit) (Commit.of_string value)
        | "version" when value <> "" && not (String.contains value ' ') -> Some (Version value)
        | _ -> None)
  in
  match directives with
  | [ line ] -> Option.to_result ~none:(`Pin (Malformed text)) (parsed line)
  | [] | _ :: _ :: _ -> Error (`Pin (Malformed text))

let compiler pin = function
  | None | Some "" -> Error (`Pin (Unset pin))
  | Some path when Filename.is_relative path -> Error (`Pin (Missing { pin; path }))
  | Some path -> Ok path

let checked_out pinned ~path = function
  | None -> Error (`Pin (Untracked { pinned; path }))
  | Some { head; _ } when not (String.starts_with ~prefix:pinned (String.lowercase_ascii (String.trim head))) ->
      Error (`Pin (Elsewhere { pinned; path; head = String.trim head }))
  | Some { changed = _ :: _ as files; _ } -> Error (`Pin (Uncommitted { pinned; path; files }))
  | Some { newer = _ :: _ as files; _ } -> Error (`Pin (Stale { pinned; path; files }))
  | Some { changed = []; newer = []; _ } -> Ok { Verified.path; pinned = to_string (Commit pinned) }

let reported pinned ~path found =
  match String.trim found with
  | version when version = pinned -> Ok { Verified.path; pinned = to_string (Version pinned) }
  | version -> Error (`Pin (Other_version { pinned; path; found = version }))

let message error =
  let wanted = function Commit commit -> "the Dartea built from commit " ^ commit | Version version -> "Dartea " ^ version in
  let build commit =
    Printf.sprintf "Build it: (cd <your dartea checkout> && git checkout %s && dune build bin/main.exe), then export DARTEA=<your dartea checkout>/_build/default/bin/main.exe." commit
  in
  let listed files = String.concat ", " (List.filteri (fun at _ -> at < 5) files) ^ if List.length files > 5 then ", …" else "" in
  let see = " See docs/dev.md, \"The pinned Dartea\"." in
  match error with
  | Malformed text -> Printf.sprintf "shell/dartea.pin must hold one line, \"commit <hash>\" or \"version <version>\"; it holds:\n%s%s" text see
  | Unset pin ->
      Printf.sprintf "DARTEA is not set. The shell is compiled with %s (shell/dartea.pin), and nothing else.%s%s" (wanted pin)
        (match pin with Commit commit -> " " ^ build commit | Version _ -> " Install it and export DARTEA=<its path>.")
        see
  | Missing { pin; path } -> Printf.sprintf "DARTEA=%s is not the absolute path of an executable file; it must name %s.%s" path (wanted pin) see
  | Untracked { pinned; path } ->
      Printf.sprintf "DARTEA=%s is not built inside a git checkout, so nothing says it is commit %s (shell/dartea.pin). %s%s" path pinned (build pinned) see
  | Elsewhere { pinned; path; head } ->
      Printf.sprintf "DARTEA=%s is built from a checkout at commit %s, and shell/dartea.pin pins %s. %s%s" path head pinned (build pinned) see
  | Uncommitted { pinned; path; files } ->
      Printf.sprintf "DARTEA=%s is built from a checkout of %s with changes nobody committed (%s): commit or drop them, and pin the new commit if the shell needs it.%s" path
        pinned (listed files) see
  | Stale { pinned; path; files } ->
      Printf.sprintf "DARTEA=%s is older than its sources at commit %s (%s are newer): run dune build bin/main.exe in that checkout.%s" path pinned (listed files) see
  | Other_version { pinned; path; found } ->
      Printf.sprintf "DARTEA=%s reports version %S, and shell/dartea.pin pins %s.%s" path found pinned see
