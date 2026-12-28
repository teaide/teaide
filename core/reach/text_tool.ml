type t =
  | Sed [@name "sed"]
  | Awk [@name "awk"]
  | Gawk [@name "gawk"]
  | Mawk [@name "mawk"]
  | Sort [@name "sort"]
  | Uniq [@name "uniq"]
  | Find [@name "find"]
  | Nl [@name "nl"]
  | Tac [@name "tac"]
  | Rev [@name "rev"]
  | Comm [@name "comm"]
  | Paste [@name "paste"]
  | Fold [@name "fold"]
  | Od [@name "od"]
  | Hexdump [@name "hexdump"]
  | Column [@name "column"]
  | Md5 [@name "md5"]
  | Md5sum [@name "md5sum"]
  | Sha256sum [@name "sha256sum"]
  | Readlink [@name "readlink"]
  | Realpath [@name "realpath"]
  | Seq [@name "seq"]
[@@deriving of_json] [@@compact_variants]

(** What a call shows: the text of files, facts about files and folders, or neither. *)
type 'word look = Contents of 'word list | Facts of 'word list | Nothing

(** The one-letter options a tool may be given: those alone, and those that take the text after them. *)
type options = { alone : string; valued : string }

(** A part of [find]'s expression that only chooses or prints. *)
module Choice = struct
  type alone =
    | Empty [@name "-empty"]
    | Print [@name "-print"]
    | Print0 [@name "-print0"]
    | Ls [@name "-ls"]
    | Prune [@name "-prune"]
    | Quit [@name "-quit"]
    | Depth_first [@name "-depth"]
    | One_disk [@name "-xdev"]
    | Not [@name "-not"]
    | Bang [@name "!"]
    | Or [@name "-o"]
    | Or_long [@name "-or"]
    | And [@name "-a"]
    | And_long [@name "-and"]
    | Opening [@name "("]
    | Closing [@name ")"]
  [@@deriving of_json] [@@compact_variants]

  type valued =
    | Name [@name "-name"]
    | Name_any_case [@name "-iname"]
    | Path [@name "-path"]
    | Path_any_case [@name "-ipath"]
    | Regex [@name "-regex"]
    | Regex_any_case [@name "-iregex"]
    | Type [@name "-type"]
    | Most_deep [@name "-maxdepth"]
    | Least_deep [@name "-mindepth"]
    | Newer [@name "-newer"]
    | Days [@name "-mtime"]
    | Minutes [@name "-mmin"]
    | Size [@name "-size"]
    | Permissions [@name "-perm"]
    | Owner [@name "-user"]
  [@@deriving of_json] [@@compact_variants]
end

(** Text of a tool's own language that surely writes nothing and starts nothing. *)
module Script = struct
  let sed =
    let bracket = {|\[\^?(?:\]|\[:[a-z]+:\]|[^\]\\\[\n@]|\\[a-zA-Z".'-])(?:\[:[a-z]+:\]|[^\]\\\[\n@]|\\[a-zA-Z".'-])*\]|} in
    let within mark pattern = String.concat mark (String.split_on_char '@' pattern) in
    let looked mark = within mark ({|(?:[^\\\[\n@]|\\[^\n]||} ^ bracket ^ ")*") in
    let place = "(?:[0-9]+|\\$|/" ^ looked "/" ^ "/I?)" in
    let swapped (mark, plain) = "s" ^ plain ^ looked mark ^ plain ^ within mark {|(?:[^\\\n@]|\\[^\n])*|} ^ plain ^ "[gpIi0-9]*" in
    let step = "(?:" ^ place ^ "(?:, *[+~]?" ^ place ^ ")?)? *!? *(?:[pdq=]|" ^ String.concat "|" (List.map swapped [ ("/", "/"); ("|", "\\|"); ("#", "#"); (",", ","); (":", ":") ]) ^ ")" in
    let step = "(?:" ^ step ^ ")?[ \\t]*" in
    Re.compile (Re.Perl.re ("^[ \\t]*" ^ step ^ "(?:[;\\n][ \\t]*" ^ step ^ ")*$"))

  let awk text =
    let reaches = Re.compile (Re.Perl.re {|system|getline|ENVIRON|SYMTAB|ARG[VC]|@|\\\n|}) in
    let sends = Re.compile (Re.Perl.re ~opts:[ `Dotall ] {|\{.*(?:>|\|\|\||(?:^|[^|])\|(?:[^|]|$))|}) in
    let prints = Re.compile (Re.str "print") in
    match Re.execp reaches text || (Re.execp sends text && Re.execp prints text) with true -> None | false -> Some text
end

(** The values given to options, and the words that are not options; none when an option is not among those known. *)
let parted { alone; valued } words =
  let option = Re.compile (Re.Perl.re ~opts:[ `Dotall ] "^-(.+)$") in
  let rec letters at text rest =
    match at < String.length text with
    | false -> Some (None, rest)
    | true when String.contains alone text.[at] -> letters (at + 1) text rest
    | true when String.contains valued text.[at] -> (
        match (String.length text - at - 1, rest) with
        | 0, (value, _) :: rest -> Some (Some (text.[at], value), rest)
        | 0, [] -> None
        | left, rest -> Some (Some (text.[at], String.sub text (at + 1) left), rest))
    | true -> None
  in
  let rec go values = function
    | [] -> Some (List.rev values, [])
    | ((text, _) :: rest) as words -> (
        match Re.exec_opt option text with
        | Some found -> Option.bind (letters 0 (Re.Group.get found 1) rest) (fun (value, rest) -> go (Option.to_list value @ values) rest)
        | None -> if List.exists (fun (text, _) -> Re.execp option text) words then None else Some (List.rev values, words))
  in
  go [] words

let found words =
  let kept = List.map snd in
  let switch = Re.compile (Re.Perl.re "^-[EHLPsx]+$") and expression = Re.compile (Re.Perl.re "^[-!(]") in
  let _, words = List.partition_map (fun ((text, _) as word) -> if Re.execp switch text then Left () else Right word) words in
  let rec starts taken = function (text, _) as word :: rest when not (Re.execp expression text) -> starts (word :: taken) rest | rest -> (List.rev taken, rest) in
  let places, expression = starts [] words in
  let rec chosen = function
    | [] -> Some (Facts (kept places))
    | (text, _) :: rest when Option.is_some (Derived.Word.read Choice.alone_of_json text) -> chosen rest
    | (text, _) :: _ :: rest when Option.is_some (Derived.Word.read Choice.valued_of_json text) -> chosen rest
    | _ :: _ -> None
  in
  chosen expression

let looks tool words =
  let contents options = Option.map (fun (_, files) -> Contents (List.map snd files)) (parted options words) in
  let facts options = Option.map (fun (_, files) -> Facts (List.map snd files)) (parted options words) in
  match tool with
  | Find -> found words
  | Sed ->
      Option.bind (parted { alone = "nErsu"; valued = "e" } words) (fun (given, rest) ->
          let script, files = match (given, rest) with [], (text, _) :: files -> ([ text ], files) | [], [] -> ([], []) | _ :: _, files -> (List.map snd given, files) in
          match script with [] -> None | _ :: _ -> if Re.execp Script.sed (String.concat "\n" script) then Some (Contents (List.map snd files)) else None)
  | Awk | Gawk | Mawk ->
      Option.bind (parted { alone = ""; valued = "Fv" } words) (fun (_, rest) ->
          match rest with [] -> None | (text, _) :: files -> Option.map (fun _ -> Contents (List.map snd files)) (Script.awk text))
  | Sort -> contents { alone = "bdfghiMnrRsuVcCmz"; valued = "ktS" }
  | Uniq -> Option.bind (parted { alone = "cdui"; valued = "fsw" } words) (function _, ([] | [ _ ]) as given -> Some (Contents (List.map snd (snd given))) | _, _ :: _ :: _ -> None)
  | Nl -> contents { alone = "p"; valued = "bdfhilnsvw" }
  | Tac -> contents { alone = "br"; valued = "s" }
  | Rev -> contents { alone = ""; valued = "" }
  | Comm -> contents { alone = "123i"; valued = "" }
  | Paste -> contents { alone = "s"; valued = "d" }
  | Fold -> contents { alone = "bs"; valued = "w" }
  | Od -> contents { alone = "abcdfiloxsv"; valued = "AjNt" }
  | Hexdump -> contents { alone = "Cbcdovx"; valued = "ens" }
  | Column -> contents { alone = "tx"; valued = "sc" }
  | Md5 -> contents { alone = "qr"; valued = "s" }
  | Md5sum | Sha256sum -> contents { alone = "bt"; valued = "" }
  | Readlink -> facts { alone = "fnem"; valued = "" }
  | Realpath -> facts { alone = "q"; valued = "" }
  | Seq -> Option.map (fun _ -> Nothing) (parted { alone = "w"; valued = "fs" } words)
