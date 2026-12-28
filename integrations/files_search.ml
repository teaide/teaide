open Jsonkit.Primitives

(** A pattern that is not one, with what Re said of it. *)
type bad_regex = { pattern : string; report : string } [@@deriving to_json]

(** Why a find-in-files query cannot run. *)
type error =
  | Empty_pattern
  | Multiline_pattern
  | Bad_regex of bad_regex
  | Bad_glob of string
  | Selection_ambiguous of string  (** A file of [only] names both [keep] and [skip]. *)

(** Whether a match must stand between non-word characters. *)
type bounds = Anywhere | Whole_word

(** One piece of a replacement: text as written, or a group the match captured. *)
type piece = Text of string | Group of int

(** What a search asks for, before it is read. *)
type asked = {
  pattern : string;
  replacement : string;
  regex : Derived.Flag.t option;
  ignore_case : Derived.Flag.t option;
  whole_word : Derived.Flag.t option;
  include_ : string option;
  exclude : string option;
}

(** A query read once: the compiled pattern, which paths it covers and what it puts instead. *)
type t = {
  pattern : Re.re;
  across : Re.re option;  (** The pattern over a whole text without carriage returns: it finds every line [pattern] finds, and maybe more; [None] when it names a text's own ends. *)
  bounds : bounds;
  covered : Re.re option;
  skipped : Re.re option;
  replacement : piece list;
}

(** One match in a file: its line number from 1, the line without its carriage return, and what matched. *)
type hit = { number : int; line : string; group : Re.Group.t }

(** Which matches of a file a replacement touches, by their index in the file. *)
type selection = Every | Only of int list | Except of int list

(** A file a replacement is limited to: the version it was previewed at, if given, and its matches. *)
type target = { path : string; version : string option; selection : selection }

(** A file a caller limits a replacement to, its matches by index. *)
type only = {
  path : string; [@description "Path from the project root"]
  version : string option; [@option] [@description "The version find_replace gave"]
  keep : Derived.Number.t list option; [@option] [@description "Replace these matches only"]
  skip : Derived.Number.t list option; [@option] [@description "Replace every match but these"]
}
[@@deriving of_json, jsonschema]

(** A match as a client reads it: its place, and the line around it, cut where it is long. *)
type found = { index : int; line : int; column : int; before : string; text : string; after : string } [@@deriving to_json, jsonschema]

(** Where a replacement goes: every file the query covers, or the listed files only. *)
type reach = Everywhere | Listed of target list

let failure (error : error) =
  let code, id, text =
    match error with
    | Empty_pattern -> ("empty_pattern", Tool.Nothing, "The pattern is empty")
    | Multiline_pattern -> ("multiline_pattern", Tool.Nothing, "The pattern must fit on one line")
    | Bad_regex bad -> ("bad_regex", Tool.Described (bad_regex_to_json bad), "Not a regular expression: " ^ bad.pattern)
    | Bad_glob glob -> ("bad_glob", Tool.Named glob, "Not a glob: " ^ glob)
    | Selection_ambiguous path -> ("selection_ambiguous", Tool.Named path, "Give keep or skip for " ^ path ^ ", not both")
  in
  { Tool.code; id; text }

let parse { pattern = written; replacement = given; regex; ignore_case; whole_word; include_; exclude } =
  let globs written =
    let alternatives glob =
      let glob = if String.starts_with ~prefix:"./" glob then String.sub glob 2 (String.length glob - 2) else glob in
      let glob = if String.starts_with ~prefix:"/" glob then String.sub glob 1 (String.length glob - 1) else glob in
      let glob = if String.ends_with ~suffix:"/" glob then String.sub glob 0 (String.length glob - 1) else glob in
      if String.contains glob '/' then [ glob; glob ^ "/**" ] else [ glob; "**/" ^ glob; glob ^ "/**"; "**/" ^ glob ^ "/**" ]
    in
    List.fold_right
      (fun glob rest ->
        Result.bind rest (fun rest ->
            match
              List.map
                (Re.Glob.glob ~anchored:true ~pathname:true ~period:false ~double_asterisk:true ~expand_braces:true)
                (alternatives glob)
            with
            | exception Re.Glob.Parse_error -> Error (`Search (Bad_glob glob))
            | compiled -> Ok (compiled @ rest)))
      (List.filter (fun glob -> glob <> "") (List.map String.trim (String.split_on_char ',' (Option.value ~default:"" written))))
      (Ok [])
    |> Result.map (function [] -> None | some -> Some (Re.compile (Re.alt some)))
  in
  let syntax : [ `Regular | `Literal ] = Derived.Flag.fold ~on:`Regular ~off:`Literal regex in
  let case : [ `Caseless | `Sensitive ] = Derived.Flag.fold ~on:`Caseless ~off:`Sensitive ignore_case in
      let compiled =
        match (written, syntax, case) with
        | "", _, _ -> Error (`Search Empty_pattern)
        | written, _, _ when String.contains written '\n' -> Error (`Search Multiline_pattern)
        | written, `Literal, `Sensitive -> Ok (Re.str written, Some (Re.str written))
        | written, `Literal, `Caseless -> Ok (Re.no_case (Re.str written), Some (Re.no_case (Re.str written)))
        | written, `Regular, case -> (
            let opts = match case with `Caseless -> [ `Caseless ] | `Sensitive -> [] in
            match (Re.Perl.re ~opts written, Re.Perl.re ~opts:(`Multiline :: opts) written) with
            | exception Re.Perl.Parse_error -> Error (`Search (Bad_regex { pattern = written; report = "parse_error" }))
            | exception Re.Perl.Not_supported -> Error (`Search (Bad_regex { pattern = written; report = "not_supported" }))
            | pattern, across ->
                let names_ends = Re.execp (Re.compile (Re.seq [ Re.char '\\'; Re.set "AzZG" ])) written in
                Ok (pattern, if names_ends then None else Some across))
      in
      let replacement =
        match syntax with
        | `Literal -> [ Text given ]
        | `Regular ->
            let length = String.length given in
            let rec read i acc =
              if i >= length then List.rev acc
              else
                match (given.[i], if i + 1 < length then Some given.[i + 1] else None) with
                | '$', Some '$' -> read (i + 2) (Text "$" :: acc)
                | '$', Some '&' -> read (i + 2) (Group 0 :: acc)
                | '$', Some ('0' .. '9' as digit) -> read (i + 2) (Group (Char.code digit - Char.code '0') :: acc)
                | '\\', Some 'n' -> read (i + 2) (Text "\n" :: acc)
                | '\\', Some 't' -> read (i + 2) (Text "\t" :: acc)
                | '\\', Some '\\' -> read (i + 2) (Text "\\" :: acc)
                | c, _ -> read (i + 1) (Text (String.make 1 c) :: acc)
            in
            read 0 []
      in
      Result.bind compiled (fun (pattern, across) ->
          Result.bind (globs include_) (fun covered ->
              Result.map
                (fun skipped ->
                  {
                    pattern = Re.compile pattern;
                    across = Option.map Re.compile across;
                    bounds = Derived.Flag.fold ~on:Whole_word ~off:Anywhere whole_word;
                    covered;
                    skipped;
                    replacement;
                  })
                (globs exclude)))

let scope t paths =
  List.filter
    (fun path ->
      Option.fold ~none:true ~some:(fun covered -> Re.execp covered path) t.covered
      && Option.fold ~none:true ~some:(fun skipped -> not (Re.execp skipped path)) t.skipped)
    paths

let in_line t number line =
  let line = if String.ends_with ~suffix:"\r" line then String.sub line 0 (String.length line - 1) else line in
  let wordy i = i >= 0 && i < String.length line && match line.[i] with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '\128' .. '\255' -> true | _ -> false in
  List.filter_map
    (fun group ->
      let start, stop = Re.Group.offset group 0 in
      match t.bounds with
      | _ when stop = start -> None
      | Whole_word when wordy (start - 1) || wordy stop -> None
      | Anywhere | Whole_word -> Some { number; line; group })
    (Re.all t.pattern line)

let hits t text =
  if (not (String.contains text '\r')) && Option.is_some (Option.bind t.across (fun across -> if Re.execp across text then None else Some ())) then []
  else List.concat (List.mapi (fun index line -> in_line t (index + 1) line) (String.split_on_char '\n' text))

let replaced t hit =
  String.concat ""
    (List.map (function Text text -> text | Group n -> Option.value ~default:"" (Re.Group.get_opt hit.group n)) t.replacement)

let rewritten t selection text =
  let chosen index = match selection with Every -> true | Only kept -> List.mem index kept | Except skipped -> not (List.mem index skipped) in
  let count = ref 0 and index = ref 0 in
  let lines =
    List.mapi
      (fun number line ->
        match in_line t (number + 1) line with
        | [] -> line
        | found ->
            let buffer = Buffer.create (String.length line) in
            let last =
              List.fold_left
                (fun from hit ->
                  let start, stop = Re.Group.offset hit.group 0 in
                  let at = !index in
                  incr index;
                  if chosen at then (
                    incr count;
                    Buffer.add_substring buffer hit.line from (start - from);
                    Buffer.add_string buffer (replaced t hit);
                    stop)
                  else from)
                0 found
            in
            Buffer.add_substring buffer line last (String.length line - last);
            Buffer.contents buffer)
      (String.split_on_char '\n' text)
  in
  (String.concat "\n" lines, !count)

let reach only =
  Option.fold ~none:(Ok Everywhere)
    ~some:(fun (entries : only list) ->
      Result.map
        (fun targets -> Listed targets)
        (List.fold_right
           (fun ({ path; version; keep; skip } : only) rest ->
             Result.bind rest (fun rest ->
                 let numbers = List.map (fun (Derived.Number.Number number) -> number) in
                 match (keep, skip) with
                 | Some _, Some _ -> Error (`Search (Selection_ambiguous path))
                 | Some kept, None -> Ok ({ path; version; selection = Only (numbers kept) } :: rest)
                 | None, Some skipped -> Ok ({ path; version; selection = Except (numbers skipped) } :: rest)
                 | None, None -> Ok ({ path; version; selection = Every } :: rest)))
           entries (Ok [])))
    only

let found index hit =
  let start, stop = Re.Group.offset hit.group 0 in
  let line = hit.line in
  let starts i = i >= String.length line || Char.code line.[i] land 0xC0 <> 0x80 in
  let rec back i = if i <= 0 || starts i then max 0 i else back (i - 1) in
  let rec forth i = if i >= String.length line || starts i then min (String.length line) i else forth (i + 1) in
  let characters from upto =
    let count = ref 0 in
    for i = from to upto - 1 do
      if starts i then incr count
    done;
    !count
  in
  let rec behind i left = if i <= 0 || left = 0 then max 0 i else behind (back (i - 1)) (left - 1) in
  let rec ahead i left = if i >= String.length line || left = 0 then min (String.length line) i else ahead (forth (i + 1)) (left - 1) in
  let first =
    let rec go i = if i < start && (line.[i] = ' ' || line.[i] = '\t') then go (i + 1) else i in
    go 0
  in
  let before =
    let from = behind start 40 in
    if from > first then "…" ^ String.sub line from (start - from) else String.sub line first (start - first)
  in
  let clip from upto most =
    let cut = ahead from most in
    if cut < upto then String.sub line from (cut - from) ^ "…" else String.sub line from (upto - from)
  in
  {
    index;
    line = hit.number;
    column = 1 + characters 0 start;
    before;
    text = clip start stop 200;
    after = clip stop (String.length line) 120;
  }
