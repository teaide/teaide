type target = File of string | Address of string | Listed of string
type step = Fresh of string * string list | Grown of { from : Installed.t; grown : string * string list } | Narrowed of Installed.t
type t = { package : Package.t; verdict : Verdict.t; source : string; step : step }

type error =
  | Not_listed of string
  | Up_to_date of string
  | Unfetched of string
  | Not_a_package of Package.error
  | Refused of Verdict.mismatch
  | Already of string

let target text =
  let regular = match Unix.stat text with { st_kind = S_REG; _ } -> `Regular | _ -> `Other | exception Unix.Unix_error _ -> `Other in
  match (String.starts_with ~prefix:"https://" text, Filename.check_suffix text ".teaapp", regular) with
  | true, _, _ -> Address text
  | false, true, _ | false, false, `Regular -> File text
  | false, false, `Other -> Listed text

let fetched = function
  | Ok package -> Ok package
  | Error (`Sources error) -> Error (`Proposal (Unfetched (Sources.explained error)))
  | Error (`Package error) -> Error (`Proposal (Not_a_package error))

let judged ~config catalog ~listed ~source step package =
  match Verdict.of_package (Catalog.authors ~config catalog) ~listed package with
  | Mismatch mismatch -> Error (`Proposal (Refused mismatch))
  | (Verified _ | Unknown_author _ | Unsigned) as verdict -> Ok { package; verdict; source; step = step (Package.app package) }

let install ~config catalog target =
  let fresh (app : Apps.App.t) = match Apps.App.lines app.rights with first :: rest -> Fresh (first, rest) | [] -> Fresh ("Nothing", []) in
  let fresh_only = function
    | Ok proposal -> (
        let app = Package.app proposal.package in
        match Installed.find ~config app.name with
        | Some _ -> Error (`Proposal (Already (Apps.App.Name.to_string app.name)))
        | None -> Ok proposal)
    | Error _ as failed -> failed
  in
  Lwt.map fresh_only
    (match target with
    | File path ->
        Lwt.map (fun bytes -> Result.bind (fetched bytes) (judged ~config catalog ~listed:None ~source:("file " ^ path) fresh)) (Lwt.map (fun bytes -> Result.bind bytes Package.of_bytes) (Sources.got path))
    | Address address ->
        Lwt.map (fun bytes -> Result.bind (fetched bytes) (judged ~config catalog ~listed:None ~source:address fresh)) (Lwt.map (fun bytes -> Result.bind bytes Package.of_bytes) (Sources.got address))
    | Listed name -> (
        match Catalog.entry catalog name with
        | None -> Lwt.return_error (`Proposal (Not_listed name))
        | Some (source, entry) ->
            Lwt.map
              (fun package -> Result.bind (fetched package) (judged ~config catalog ~listed:(Some (Index.latest entry).hash) ~source:source.name fresh))
              (Catalog.package source entry)))

let update ~config catalog (installed : Installed.t) =
  let name = Apps.App.Name.to_string installed.app.name in
  let ordered (version : Apps.App.Version.t) = (version.major, version.minor, version.patch) in
  match Catalog.entry catalog (installed.source ^ "/" ^ name) with
  | None -> Lwt.return_error (`Proposal (Up_to_date name))
  | Some (_, entry) when compare (ordered (Index.latest entry).version) (ordered installed.app.version) <= 0 -> Lwt.return_error (`Proposal (Up_to_date name))
  | Some (source, entry) ->
      Lwt.map
        (fun package ->
          Result.bind (fetched package)
            (judged ~config catalog ~listed:(Some (Index.latest entry).hash) ~source:source.name (fun after ->
                 match Growth.between ~before:installed.app ~after with
                 | Kept_or_narrowed -> Narrowed installed
                 | Grown (first, rest) -> Grown { from = installed; grown = (Growth.line first, List.map Growth.line rest) })))
        (Catalog.package source entry)

let card t =
  let app = Package.app t.package in
  let asked step (first, rest) =
    Some
      (Protocol.App_install
         {
           app = Apps.App.Name.to_string app.name;
           title = app.title;
           version = Apps.App.Version.to_string app.version;
           author = app.author;
           seal = Verdict.sealed t.verdict;
           source = t.source;
           step;
           rights = first :: rest;
         })
  in
  match t.step with
  | Fresh (first, rest) -> asked Fresh_install (first, rest)
  | Grown { from; grown } -> asked (Grown_rights { from = Apps.App.Version.to_string from.app.version }) grown
  | Narrowed _ -> None

type answer = Agreed | Not_asked

let carried ~config t answer =
  let app = Package.app t.package in
  let grant =
    match (answer, t.step) with
    | Agreed, (Fresh _ | Grown _) -> Installed.Consented (Apps.App.lines app.rights)
    | _, Narrowed { grant = Consented _; _ } -> Consented (Apps.App.lines app.rights)
    | Not_asked, (Fresh _ | Grown _) | _, Narrowed { grant = Unasked; _ } -> Unasked
  in
  match t.step with
  | Fresh _ -> Result.map (fun installed -> (installed, Installed.installed installed)) (Installed.install ~config t.package t.verdict ~source:t.source grant)
  | Grown { from; grown = first, rest } ->
      Result.map (fun installed -> (installed, Installed.updated ~from installed ~grown:(first :: rest))) (Installed.update ~config from t.package t.verdict ~source:t.source grant)
  | Narrowed from -> Result.map (fun installed -> (installed, Installed.updated ~from installed ~grown:[])) (Installed.update ~config from t.package t.verdict ~source:t.source grant)

let explained = function
  | Not_listed name -> "No store in your settings lists " ^ name ^ "."
  | Up_to_date name -> name ^ " is up to date."
  | Unfetched why -> why
  | Not_a_package error -> Package.explained error
  | Refused mismatch -> "Not installed: " ^ Verdict.said (Mismatch mismatch) ^ "."
  | Already name -> name ^ " is installed already; update it instead."
