open QCheck2

(** One step of a generated name glob. *)
type glob = Star | Question | Literal of string

(** One generated pattern segment: [**] or a name glob. *)
type segment = Globstar | Name of glob list

(** A generated pattern: its segments, with or without a leading and a trailing slash. *)
type spec = { lead : [ `Slash | `Bare ]; segments : segment * segment list; trail : [ `Slash | `Bare ] }

(** What a generated path names. *)
type kind = File | Directory

let escaped text =
  String.concat ""
    (List.map
       (function (' ' | '\t' | '#' | '\\' | '*' | '?' | '[' | ']' | '!') as c -> "\\" ^ String.make 1 c | c -> String.make 1 c)
       (List.of_seq (String.to_seq text)))

let rendered spec =
  let first, rest = spec.segments in
  (match spec.lead with `Slash -> "/" | `Bare -> "")
  ^ String.concat "/"
      (List.map
         (function
           | Globstar -> "**"
           | Name globs -> String.concat "" (List.map (function Star -> "*" | Question -> "?" | Literal text -> escaped text) globs))
         (first :: rest))
  ^ match spec.trail with `Slash -> "/" | `Bare -> ""

let spec literal =
  Gen.(
    let glob = oneof_weighted [ (1, pure Star); (1, pure Question); (4, map (fun text -> Literal text) literal) ] in
    let segment = oneof_weighted [ (1, pure Globstar); (5, map (fun globs -> Name globs) (list_size (int_range 1 3) glob)) ] in
    map3
      (fun lead segments trail -> { lead; segments; trail })
      (oneof_list [ `Slash; `Bare ])
      (pair segment (list_size (int_range 0 2) segment))
      (oneof_list [ `Slash; `Bare ]))

let rich = Gen.oneof_list [ "a"; "src"; "docs"; "é"; "中"; "😀"; " "; "\t"; "#"; "!"; "*"; "?"; "["; "]"; "\\"; "-"; "x.ml"; "my file" ]
let plain = Gen.oneof_list [ "a"; "b"; "ab"; "ba"; "aab"; "bb" ]

let owner =
  Gen.oneof_list
    [ "@maya-chen"; "@raj"; "@a_b"; "@X9"; "@acme/docs-team"; "@org/team.x"; "dev@example.com"; "a.b+c@x-y.io"; "мая@почта.рф"; "José@exämple.com" ]

let rules = Gen.(list_size (int_range 0 8) (pair (spec rich) (list_size (int_range 0 3) owner)))
let line (spec, owners) = String.concat " " (rendered spec :: owners)
let text rules = String.concat "" (List.map (fun rule -> line rule ^ "\n") rules)

let seen parsed =
  List.map
    (fun (rule : Codeowners.rule) ->
      (Codeowners.Pattern.to_string rule.pattern, List.map Codeowners.Owner.to_string rule.owners, rule.line))
    (Codeowners.rules parsed)

let expected rules = List.mapi (fun index (spec, owners) -> (rendered spec, owners, index + 1)) rules

let shown found =
  String.concat "; " (List.map (fun (pattern, owners, line) -> Printf.sprintf "%d:%S [%s]" line pattern (String.concat " " owners)) found)

let asked names kind = String.concat "/" names ^ match kind with Directory -> "/" | File -> ""
let path names = Gen.(pair (list_size (int_range 1 4) names) (oneof_list [ File; Directory ]))
let printed (names, kind) = Printf.sprintf "%S" (asked names kind)

let owned rules path =
  Option.map
    (fun (rule : Codeowners.rule) -> (rule.line, List.map Codeowners.Owner.to_string rule.owners))
    (Codeowners.owners (Codeowners.parse rules) path)

let () =
  let count = Pbt.count 300 in
  Pbt.run
    [
      Test.make ~name:"parse reads back generated rules: patterns, owners and lines, with no problems" ~count ~print:text rules (fun rules ->
          let parsed = Codeowners.parse (text rules) in
          (seen parsed = expected rules && Codeowners.problems parsed = [])
          || Test.fail_reportf "read %s with %d problems" (shown (seen parsed)) (List.length (Codeowners.problems parsed)));
      Test.make ~name:"to_string is canonical: parse (to_string t) has the same rules and prints the same text" ~count ~print:text rules
        (fun rules ->
          let once = Codeowners.to_string (Codeowners.parse (text rules)) in
          let again = Codeowners.parse once in
          (seen again = expected rules && Codeowners.to_string again = once) || Test.fail_reportf "printed %S, then %S" once (Codeowners.to_string again));
      Test.make ~name:"CRLF line endings and a BOM change no rule" ~count ~print:text rules (fun rules ->
          let crlf = "\xEF\xBB\xBF" ^ String.concat "\r\n" (String.split_on_char '\n' (text rules)) in
          seen (Codeowners.parse crlf) = expected rules || Test.fail_reportf "read %s" (shown (seen (Codeowners.parse crlf))));
      (let noise = Gen.oneof_list [ ""; "   "; "\t"; "# owners"; "  # indented"; "#"; "# @x *.ml"; "\t#tab"; "#!src [a]"; "# é 中 😀" ] in
       let trailing = Gen.oneof_list [ ""; " # trailing"; "\t#x"; "   # é 中"; " #"; " # @y" ] in
       let file = Gen.(pair (list_size (int_range 0 6) (pair (list_size (int_range 0 3) noise) (pair (pair (spec rich) (list_size (int_range 0 3) owner)) trailing))) (list_size (int_range 0 3) noise)) in
       let composed (entries, tail) =
         let lines, wanted =
           List.fold_left
             (fun (lines, wanted) (before, (rule, comment)) ->
               let lines = List.rev_append before lines in
               ((line rule ^ comment) :: lines, (rendered (fst rule), snd rule, List.length lines + 1) :: wanted))
             ([], []) entries
         in
         (String.concat "\n" (List.rev_append lines tail), List.rev wanted)
       in
       Test.make ~name:"comments and blank lines change no rule, only shift its line" ~count ~print:(fun file -> fst (composed file)) file (fun file ->
           let written, wanted = composed file in
           let parsed = Codeowners.parse written in
           (seen parsed = wanted && Codeowners.problems parsed = []) || Test.fail_reportf "read %s" (shown (seen parsed))));
      (let bad = Gen.(pair (oneof_list [ `Negation; `Range ]) (pair (spec rich) (list_size (int_range 0 2) owner))) in
       let file = Gen.(list_size (int_range 0 8) (oneof [ map (fun rule -> `Good rule) (pair (spec rich) (list_size (int_range 0 3) owner)); map (fun bad -> `Bad bad) bad ])) in
       let written = function
         | `Good rule -> line rule
         | `Bad (`Negation, (spec, owners)) -> "!" ^ line (spec, owners)
         | `Bad (`Range, (spec, owners)) -> line ({ spec with trail = `Bare }, []) ^ "/x[a-z]" ^ String.concat "" (List.map (fun owner -> " " ^ owner) owners)
       in
       Test.make ~name:"negations and character ranges are problems at their lines, never rules" ~count
         ~print:(fun file -> String.concat "\n" (List.map written file))
         file
         (fun file ->
           let parsed = Codeowners.parse (String.concat "\n" (List.map written file)) in
           let numbered = List.mapi (fun index entry -> (index + 1, entry)) file in
           let rules = List.filter_map (function number, `Good (spec, owners) -> Some (rendered spec, owners, number) | _, `Bad _ -> None) numbered in
           let problems =
             List.filter_map
               (function
                 | number, (`Bad (`Negation, _) as entry) -> Some (number, written entry, Codeowners.Negation)
                 | number, (`Bad (`Range, _) as entry) -> Some (number, written entry, Codeowners.Range)
                 | _, `Good _ -> None)
               numbered
           in
           (seen parsed = rules
           && List.map (fun (problem : Codeowners.problem) -> (problem.line, problem.text, problem.why)) (Codeowners.problems parsed) = problems)
           || Test.fail_reportf "read %s and %d problems" (shown (seen parsed)) (List.length (Codeowners.problems parsed))));
      (let bad_owner = Gen.oneof_list [ "@"; "@a/b/c"; "owner"; "a@b"; "@мая"; "@x@y"; "@/team"; "@org/"; "a@.com"; "a@b..c"; "<a@b.c>" ] in
       let file = Gen.(list_size (int_range 1 6) (pair (pair (spec rich) (list_size (int_range 0 2) owner)) (option bad_owner))) in
       let written ((spec, owners), wrong) = line (spec, owners @ Option.to_list wrong) in
       Test.make ~name:"a malformed owner makes its line a problem, never a rule" ~count
         ~print:(fun file -> String.concat "\n" (List.map written file))
         file
         (fun file ->
           let parsed = Codeowners.parse (String.concat "\n" (List.map written file)) in
           let numbered = List.mapi (fun index entry -> (index + 1, entry)) file in
           let rules = List.filter_map (fun (number, ((spec, owners), wrong)) -> Option.fold ~none:(Some (rendered spec, owners, number)) ~some:(fun _ -> None) wrong) numbered in
           let problems =
             List.filter_map
               (fun (number, entry) -> Option.map (fun wrong -> (number, written entry, Codeowners.Bad_owner (Codeowners.Owner.Malformed wrong))) (snd entry))
               numbered
           in
           (seen parsed = rules
           && List.map (fun (problem : Codeowners.problem) -> (problem.line, problem.text, problem.why)) (Codeowners.problems parsed) = problems)
           || Test.fail_reportf "read %s and %d problems" (shown (seen parsed)) (List.length (Codeowners.problems parsed))));
      (let chunks =
         Gen.(
           map (String.concat "")
             (list_size (int_range 0 30)
                (oneof
                   [
                     Pbt.utf8;
                     oneof_list [ "\\"; "#"; " # "; "!"; "["; "]"; "@"; "@a/b"; "a@b.c"; "*"; "**"; "?"; "/"; " "; "\t"; "\r\n"; "\n"; "\xEF\xBB\xBF"; "\\ "; "\\#" ];
                     string_size (int_range 0 6);
                   ])))
       in
       Test.make ~name:"parse never raises, and its canonical text is a fixed point, on any input" ~count:(count * 3) ~print:(Printf.sprintf "%S")
         Gen.(oneof [ chunks; string ])
         (fun input ->
           match Codeowners.to_string (Codeowners.parse input) with
           | exception error -> Test.fail_reportf "raised %s" (Printexc.to_string error)
           | once -> Codeowners.to_string (Codeowners.parse once) = once || Test.fail_reportf "printed %S" once));
      Test.make ~name:"owners never raises for any file and any path" ~count:(count * 3)
        ~print:Print.(pair (Printf.sprintf "%S") (Printf.sprintf "%S"))
        Gen.(pair (oneof [ map text rules; Pbt.utf8; string ]) (oneof [ Pbt.utf8; string; map (fun (names, kind) -> asked names kind) (path rich) ]))
        (fun (file, path) ->
          match Codeowners.owners (Codeowners.parse file) path with
          | exception error -> Test.fail_reportf "raised %s" (Printexc.to_string error)
          | Some _ | None -> true);
      Test.make ~name:"the last matching rule wins: an appended rule naming the path owns it" ~count
        ~print:Print.(pair text printed)
        Gen.(pair rules (path rich))
        (fun (rules, (names, kind)) ->
          let file = text rules ^ "/" ^ String.concat "/" (List.map escaped names) ^ " @last\n" in
          owned file (asked names kind) = Some (List.length rules + 1, [ "@last" ]) || Test.fail_reportf "owned by %s" file);
      Test.make ~name:"order matters: whichever of a catch-all and an exact rule comes last owns the path" ~count ~print:printed (path rich)
        (fun (names, kind) ->
          let exact = "/" ^ String.concat "/" (List.map escaped names) ^ " @exact\n" in
          owned (exact ^ "* @everyone\n") (asked names kind) = Some (2, [ "@everyone" ])
          && owned ("* @everyone\n" ^ exact) (asked names kind) = Some (2, [ "@exact" ]));
      (let oracle spec (names, kind) =
         let normal = function Name [ Star; Star ] -> Globstar | segment -> segment in
         let first, rest = spec.segments in
         let segments = List.map normal (first :: rest) in
         let anchor = match (spec.lead, segments) with `Slash, _ | `Bare, _ :: _ :: _ -> `Anchored | `Bare, _ -> `Floating in
         let steps = (match anchor with `Anchored -> [] | `Floating -> [ Globstar ]) @ segments in
         let other = Re.compl [ Re.char '/' ] in
         let name = Re.rep1 other in
         let glob = function Star -> Re.rep other | Question -> other | Literal text -> Re.str text in
         let rec built = function
           | [] -> []
           | [ Globstar ] -> [ name; Re.rep (Re.seq [ Re.char '/'; name ]) ]
           | [ Name globs ] -> List.map glob globs
           | Globstar :: rest -> Re.rep (Re.seq [ name; Re.char '/' ]) :: built rest
           | Name globs :: rest -> List.map glob globs @ (Re.char '/' :: built rest)
         in
         let whole = Re.compile (Re.whole_string (Re.seq (built steps))) in
         let below = match List.rev segments with Name [ Star ] :: _ -> `Children_only | _ -> `Subtree in
         let fits entry = spec.trail = `Bare || entry = Directory in
         let size = List.length names in
         List.exists
           (fun taken ->
             Re.execp whole (String.concat "/" (List.filteri (fun index _ -> index < taken) names))
             &&
             match (taken = size, below) with
             | true, _ -> fits kind
             | false, `Subtree -> fits Directory
             | false, `Children_only -> false)
           (List.init size (fun index -> index + 1))
       in
       Test.make ~name:"glob matching agrees with a regular-expression oracle" ~count:(count * 5)
        ~print:Print.(pair rendered printed)
        Gen.(pair (spec plain) (path plain))
        (fun (spec, path) ->
          let found = Option.is_some (owned (rendered spec ^ " @o\n") (asked (fst path) (snd path))) in
          found = oracle spec path || Test.fail_reportf "matched: %b, oracle: %b" found (oracle spec path)));
      Test.make ~name:"a directory pattern owns everything below it, and the directory itself only as a directory" ~count
        ~print:Print.(triple (list Fun.id) (list Fun.id) (list Fun.id))
        Gen.(triple (list_size (int_range 0 2) (oneof_list [ "p"; "q" ])) (list_size (int_range 1 3) plain) (list_size (int_range 1 3) plain))
        (fun (prefix, named, rest) ->
          let anchored = "/" ^ String.concat "/" named ^ "/ @dir\n" in
          let last = List.nth named (List.length named - 1) in
          let floating = last ^ "/ @dir\n" in
          let below = prefix @ [ last ] in
          Option.is_some (owned anchored (asked (named @ rest) File))
          && Option.is_some (owned anchored (asked named Directory))
          && Option.is_none (owned anchored (asked named File))
          && Option.is_some (owned floating (asked (below @ rest) File))
          && Option.is_some (owned floating (asked below Directory))
          && Option.is_none (owned floating (asked below File)));
      Test.make ~name:"* stays within one directory, ** crosses any number" ~count ~print:Print.(triple Fun.id Fun.id (list Fun.id))
        Gen.(triple plain plain (list_size (int_range 0 3) plain))
        (fun (top, middle, deeper) ->
          let leaf = asked ((top :: middle :: deeper) @ [ "zz" ]) File in
          Option.is_some (owned ("/" ^ top ^ "/* @o\n") (asked [ top; middle ] File))
          && Option.is_none (owned ("/" ^ top ^ "/* @o\n") leaf)
          && Option.is_some (owned ("/" ^ top ^ "/** @o\n") leaf)
          && Option.is_some (owned "/**/zz @o\n" leaf)
          && Option.is_some (owned ("/" ^ top ^ "/**/zz @o\n") leaf)
          && Option.is_none (owned "/*/zz @o\n" leaf));
      Test.make ~name:"the root directory is owned only by patterns that match every path" ~count
        ~print:Print.(pair Fun.id Fun.id)
        Gen.(pair (oneof_list [ "*"; "**"; "/**"; "**/*"; "**/**" ]) (oneof_list [ "docs/"; "/*"; "*.md"; "/a"; "*/"; "a/**"; "**/a" ]))
        (fun (everything, narrower) ->
          List.for_all
            (fun root -> owned (everything ^ " @all\n") root = Some (1, [ "@all" ]) && owned (narrower ^ " @some\n") root = None)
            [ ""; "/"; "./" ]);
    ]
