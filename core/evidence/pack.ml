open Jsonkit.Primitives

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

module Wire = struct
  type project = { name : string; folder : string } [@@deriving to_json]
  type generated = { at : string; ts : int } [@@deriving to_json]
  type scope = { period : Derived.Foreign.t option; [@option] [@drop_default] change : string option; [@option] [@drop_default] } [@@deriving to_json]
  type filters = { authors : string; standing : string } [@@deriving to_json]
  type journal = { events : int } [@@deriving to_json]
  type header = { schema : string; project : project; generated : generated; scope : scope; filters : filters; journal : journal } [@@deriving to_json]
  type citation = { seq : int; sha256 : string } [@@deriving to_json]
  type appended = { cites : citation list; chain : string } [@@deriving to_json]
  type summary = { changes : int; independent : int; independent_percent : int; exceptions : Derived.Foreign.t list } [@@deriving to_json]
  type chain = { algorithm : string; head : string } [@@deriving to_json]
  type body = { summary : summary; changes : Derived.Foreign.t list; chain : chain } [@@deriving to_json]
end

module Read = struct
  open Derived.Lenient

  type project = { folder : string option [@option] } [@@deriving of_json]
  type generated = { ts : int option [@option] } [@@deriving of_json]
  type scope = { period : Derived.Foreign.t option; [@option] change : string option [@option] } [@@deriving of_json]
  type filters = { authors : string option; [@option] standing : string option [@option] } [@@deriving of_json]
  type journal = { events : int option [@option] } [@@deriving of_json]
  type chain = { head : string option [@option] } [@@deriving of_json]
  type pack = {
    schema : string option; [@option]
    project : project option; [@option]
    generated : generated option; [@option]
    scope : scope option; [@option]
    filters : filters option; [@option]
    journal : journal option; [@option]
    summary : Derived.Foreign.t option; [@option]
    changes : Derived.Foreign.t list option; [@option]
    chain : chain option; [@option]
  }
  [@@deriving of_json]

  type entry = { change : string option; [@option] cites : Derived.Foreign.t list option [@option] } [@@deriving of_json]
  type citation = { seq : int; sha256 : string } [@@deriving of_json]
end

let header ~folder ~generated ~scope ~filters ~journal =
  let at = Unix.gmtime (float_of_int generated) in
  let at = Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (at.tm_year + 1900) (at.tm_mon + 1) at.tm_mday at.tm_hour at.tm_min at.tm_sec in
  let scope : Wire.scope =
    match scope with
    | Period period -> { period = Some (Derived.Foreign.taken (Period.to_json period)); change = None }
    | Change change -> { period = None; change = Some change }
  in
  (Wire.header_to_json
     {
       schema;
       project = { name = Filename.basename folder; folder };
       generated = { at; ts = generated };
       scope;
       filters = {
         authors = (match filters.authors with Any_author -> "any" | Agents_only -> "agents");
         standing = (match filters.standing with Any_standing -> "any" | Merged_only -> "merged");
       };
       journal = { events = journal };
     }
    :> Yojson.Safe.t)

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
  let cites = List.map (fun (link : Chain.link) -> { Wire.seq = link.seq; sha256 = link.digest }) entry.links in
  Derived.merged ~own:[] (Wire.appended_to_json { cites; chain = entry.chain }) (Record.to_json entry.record)

let summary (summary : summary) : Wire.summary =
  {
    changes = summary.changes;
    independent = summary.independent;
    independent_percent = (match summary.changes with 0 -> 0 | changes -> summary.independent * 100 / changes);
    exceptions = List.map (fun exception_ -> Derived.Foreign.taken (Exception.to_json exception_)) summary.exceptions;
  }

let to_json t =
  let body =
    Wire.body_to_json
      {
        summary = summary t.summary;
        changes = List.map (fun entry -> Derived.Foreign.taken (entry_json entry)) t.entries;
        chain = { algorithm = "sha256"; head = t.head };
      }
  in
  Derived.merged ~own:[] body (header ~folder:t.folder ~generated:t.generated ~scope:t.scope ~filters:t.filters ~journal:t.journal)

let project_folder (pack : Read.pack) = Option.bind pack.project (fun project -> project.folder)

let folder json = Option.bind (Result.to_option (Derived.read Read.pack_of_json json)) project_folder

let verify json journal =
  let against journal =
    let ( let* ) = Result.bind in
    let required name = Option.to_result ~none:(Not_a_pack ("no " ^ name)) in
    let read =
      let* pack = Result.map_error (fun _ -> Not_a_pack ("the schema is not " ^ schema)) (Derived.read Read.pack_of_json json) in
      let* () = match pack.schema with Some given when String.equal given schema -> Ok () | _ -> Error (Not_a_pack ("the schema is not " ^ schema)) in
      let* folder = required "project folder" (project_folder pack) in
      let* generated = required "generated time" (Option.bind pack.generated (fun generated -> generated.ts)) in
      let* last = required "journal length" (Option.bind pack.journal (fun journal -> journal.events)) in
      let* scope =
        required "scope"
          (Option.bind pack.scope (fun scope ->
               match Option.bind scope.period (fun json -> Period.of_json (Derived.Foreign.given json)) with
               | Some period -> Some (Period period)
               | None -> Option.map (fun change -> Change change) scope.change))
      in
      let* authors =
        required "authors filter"
          (Option.bind pack.filters (fun filters -> match filters.authors with Some "any" -> Some Any_author | Some "agents" -> Some Agents_only | _ -> None))
      in
      let* standing =
        required "standing filter"
          (Option.bind pack.filters (fun filters -> match filters.standing with Some "any" -> Some Any_standing | Some "merged" -> Some Merged_only | _ -> None))
      in
      let* given = required "changes" pack.changes in
      Ok (make ~folder ~generated:(float_of_int generated) scope { authors; standing } (Journal.upto journal last), given, pack)
    in
    match read with
    | Error failure -> Error (`Verify [ failure ])
    | Ok (rebuilt, given, pack) -> (
        let described =
          List.map
            (fun entry ->
              let metadata = Result.to_option (Derived.Foreign.read Read.entry_of_json entry) in
              let change = Option.value ~default:"" (Option.bind metadata (fun entry -> entry.change)) in
              (change, Option.value ~default:[] (Option.bind metadata (fun entry -> entry.cites)), Derived.Foreign.given entry))
            given
        in
        let same a b = String.equal (Yojson.Safe.to_string a) (Yojson.Safe.to_string b) in
        let fresh = List.map (fun entry -> (entry.record.change, entry_json entry)) rebuilt.entries in
        let entries =
          List.concat_map
            (fun (change, citations, entry) ->
              match List.assoc_opt change fresh with
              | None -> [ Record_extra change ]
              | Some built when same built entry -> []
              | Some _ -> (
                  let changed =
                    List.filter_map
                      (fun link ->
                        match Derived.Foreign.read Read.citation_of_json link with
                        | Ok { seq; sha256 } ->
                            Option.fold
                              ~none:(Some (Event_changed { seq; change }))
                              ~some:(fun (found : Chain.link) -> match String.equal found.digest sha256 with true -> None | false -> Some (Event_changed { seq; change }))
                              (Chain.link journal seq)
                        | Error _ -> Some (Not_a_pack ("a citation of " ^ change)))
                      citations
                  in
                  match changed with [] -> [ Record_differs change ] | changed -> changed))
            described
        in
        let missing =
          List.filter_map
            (fun (change, _) ->
              if List.exists (fun (id, _, _) -> String.equal id change) described then None else Some (Record_missing change))
            fresh
        in
        let summary =
          let expected = (Wire.summary_to_json (summary rebuilt.summary) :> Yojson.Safe.t) in
          match pack.summary with Some given when same expected (Derived.Foreign.given given) -> [] | _ -> [ Summary_differs ]
        in
        let head = match Option.bind pack.chain (fun chain -> chain.head) with Some head when String.equal head rebuilt.head -> [] | _ -> [ Head_differs ] in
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
