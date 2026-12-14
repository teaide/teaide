type authors = Any_author | Agents_only
type standing = Any_standing | Merged_only
type filters = { authors : authors; standing : standing }
type scope = Period of Period.t | Change of string
type entry = { record : Record.t; links : Chain.link list; chain : string }
type summary = { changes : int; independent : int; exceptions : Exception.t list }

type t = {
  folder : string;
  generated : int;
  scope : scope;
  filters : filters;
  journal : int;
  entries : entry list;
  summary : summary;
  head : string;
}

type failure =
  | Not_a_pack of string
  | Event_changed of { seq : int; change : string }
  | Record_differs of string
  | Record_missing of string
  | Record_extra of string
  | Summary_differs
  | Head_differs

type verified = { changes : int; cited : int; head : string }

let schema = "teaide.evidence/1"

let header ~folder ~generated ~scope ~filters ~journal =
  let at = Unix.gmtime (float_of_int generated) in
  `Assoc
    [
      ("schema", `String schema);
      ("project", `Assoc [ ("name", `String (Filename.basename folder)); ("folder", `String folder) ]);
      ( "generated",
        `Assoc
          [
            ("at", `String (Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min at.tm_sec));
            ("ts", `Int generated);
          ] );
      ("scope", match scope with Period period -> `Assoc [ ("period", Period.to_json period) ] | Change change -> `Assoc [ ("change", `String change) ]);
      ( "filters",
        `Assoc
          [
            ("authors", `String (match filters.authors with Any_author -> "any" | Agents_only -> "agents"));
            ("standing", `String (match filters.standing with Any_standing -> "any" | Merged_only -> "merged"));
          ] );
      ("journal", `Assoc [ ("events", `Int journal) ]);
    ]

let make ~folder ~generated scope filters journal =
  let generated = int_of_float generated and last = Journal.last journal in
  let kept =
    List.filter
      (fun (record : Record.t) ->
        match (filters.authors, record.origin, filters.standing, record.outcome) with
        | Agents_only, (Person_written | Widget_written _), _, _ -> false
        | _, _, Merged_only, (Waiting | Accepted | Returned _) -> false
        | (Any_author | Agents_only), _, (Any_standing | Merged_only), _ -> true)
      (match scope with
      | Period period -> Period.select period Record.time (Record.of_events (Journal.events journal))
      | Change change -> List.filter (fun (record : Record.t) -> String.equal record.change change) (Record.of_events (Journal.events journal)))
  in
  let entries =
    List.map
      (fun (record : Record.t) ->
        let links = List.filter_map (Chain.link journal) record.cites in
        { record; links; chain = Chain.record ~change:record.change links })
      (List.stable_sort (fun (a : Record.t) (b : Record.t) -> Float.compare (Record.time a) (Record.time b)) kept)
  in
  {
    folder;
    generated;
    scope;
    filters;
    journal = last;
    entries;
    summary =
      {
        changes = List.length entries;
        independent = List.length (List.filter (fun entry -> match entry.record.independence with Independent _ -> true | Absent _ -> false) entries);
        exceptions = List.concat_map (fun entry -> Exception.of_record entry.record) entries;
      };
    head =
      Chain.pack ~header:(Yojson.Safe.to_string (header ~folder ~generated ~scope ~filters ~journal:last)) (List.map (fun entry -> entry.chain) entries);
  }

let entry_json entry =
  match Record.to_json entry.record with
  | `Assoc fields ->
      `Assoc
        (fields
        @ [
            ("cites", `List (List.map (fun (link : Chain.link) -> `Assoc [ ("seq", `Int link.seq); ("sha256", `String link.digest) ]) entry.links));
            ("chain", `String entry.chain);
          ])
  | other -> other

let summary_json (summary : summary) =
  `Assoc
    [
      ("changes", `Int summary.changes);
      ("independent", `Int summary.independent);
      ("independent_percent", `Int (match summary.changes with 0 -> 0 | changes -> summary.independent * 100 / changes));
      ("exceptions", `List (List.map Exception.to_json summary.exceptions));
    ]

let to_json t =
  match header ~folder:t.folder ~generated:t.generated ~scope:t.scope ~filters:t.filters ~journal:t.journal with
  | `Assoc fields ->
      `Assoc
        (fields
        @ [
            ("summary", summary_json t.summary);
            ("changes", `List (List.map entry_json t.entries));
            ("chain", `Assoc [ ("algorithm", `String "sha256"); ("head", `String t.head) ]);
          ])
  | other -> other

let member name = function `Assoc fields -> Option.value ~default:`Null (List.assoc_opt name fields) | _ -> `Null
let folder json = match member "folder" (member "project" json) with `String folder -> Some folder | _ -> None

let verify json journal =
  let against journal =
    let text name = function `String text -> Ok text | _ -> Error (Not_a_pack ("no " ^ name)) in
    let number name = function `Int number -> Ok number | _ -> Error (Not_a_pack ("no " ^ name)) in
    let ( let* ) = Result.bind in
    let read =
      let* () = match member "schema" json with `String given when String.equal given schema -> Ok () | _ -> Error (Not_a_pack ("the schema is not " ^ schema)) in
      let* folder = text "project folder" (member "folder" (member "project" json)) in
      let* generated = number "generated time" (member "ts" (member "generated" json)) in
      let* last = number "journal length" (member "events" (member "journal" json)) in
      let scoped = member "scope" json in
      let* scope =
        match (Period.of_json (member "period" scoped), member "change" scoped) with
        | Some period, _ -> Ok (Period period)
        | None, `String change -> Ok (Change change)
        | None, _ -> Error (Not_a_pack "no scope")
      in
      let* authors = match member "authors" (member "filters" json) with `String "any" -> Ok Any_author | `String "agents" -> Ok Agents_only | _ -> Error (Not_a_pack "no authors filter") in
      let* standing = match member "standing" (member "filters" json) with `String "any" -> Ok Any_standing | `String "merged" -> Ok Merged_only | _ -> Error (Not_a_pack "no standing filter") in
      let* given = match member "changes" json with `List entries -> Ok entries | _ -> Error (Not_a_pack "no changes") in
      Ok (make ~folder ~generated:(float_of_int generated) scope { authors; standing } (Journal.upto journal last), given)
    in
    match read with
    | Error failure -> Error (`Verify [ failure ])
    | Ok (rebuilt, given) -> (
        let id entry = match member "change" entry with `String change -> change | _ -> "" in
        let same a b = String.equal (Yojson.Safe.to_string a) (Yojson.Safe.to_string b) in
        let fresh = List.map (fun entry -> (entry.record.change, entry_json entry)) rebuilt.entries in
        let entries =
          List.concat_map
            (fun entry ->
              let change = id entry in
              match List.assoc_opt change fresh with
              | None -> [ Record_extra change ]
              | Some built when same built entry -> []
              | Some _ -> (
                  let changed =
                    List.filter_map
                      (fun link ->
                        match (member "seq" link, member "sha256" link) with
                        | `Int seq, `String digest ->
                            Option.fold
                              ~none:(Some (Event_changed { seq; change }))
                              ~some:(fun (found : Chain.link) -> match String.equal found.digest digest with true -> None | false -> Some (Event_changed { seq; change }))
                              (Chain.link journal seq)
                        | _ -> Some (Not_a_pack ("a citation of " ^ change)))
                      (match member "cites" entry with `List links -> links | _ -> [])
                  in
                  match changed with [] -> [ Record_differs change ] | changed -> changed))
            given
        in
        let missing = List.filter_map (fun (change, _) -> match List.exists (fun entry -> String.equal (id entry) change) given with true -> None | false -> Some (Record_missing change)) fresh in
        let summary = match same (summary_json rebuilt.summary) (member "summary" json) with true -> [] | false -> [ Summary_differs ] in
        let head = match member "head" (member "chain" json) with `String head when String.equal head rebuilt.head -> [] | _ -> [ Head_differs ] in
        match entries @ missing @ summary @ head with
        | [] -> Ok { changes = List.length rebuilt.entries; cited = List.fold_left (fun total entry -> total + List.length entry.links) 0 rebuilt.entries; head = rebuilt.head }
        | failures -> Error (`Verify failures))
  in
  Result.fold ~ok:Result.ok
    ~error:(fun failures -> Result.map_error (fun _ -> failures) (against (Journal.before journal)))
    (against journal)

let explained = function
  | Not_a_pack what -> "this is not an evidence pack: " ^ what
  | Event_changed { seq; change } -> Printf.sprintf "journal event %d, cited by %s, is missing or differs from the line the pack hashed" seq change
  | Record_differs change -> "the record of " ^ change ^ " is not what its cited events give"
  | Record_missing change -> "the journal puts " ^ change ^ " in this sample, and the pack leaves it out"
  | Record_extra change -> "the pack holds " ^ change ^ ", which the journal does not put in this sample"
  | Summary_differs -> "the summary does not add up from the records"
  | Head_differs -> "the pack's chain head does not match its records"
