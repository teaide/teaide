module Names = Map.Make (String)
module Files = Set.Make (String)

(** What one named layout keeps for the person. *)
type sheet = {
  sizes : int Names.t Names.t;  (** By split, by pane. *)
  shown : Protocol.layout_fold Names.t;  (** By pane or dock. *)
  picks : string Names.t;  (** The item a stack or a rail shows, by its key. *)
  marks : Files.t Names.t;  (** The files marked as viewed, by review. *)
}

(** The documents open in the centre and their groups, the same in every layout. *)
type documents = { groups : Protocol.tab_group list; focused : int }

type t = { sheets : sheet Names.t; documents : documents option }
type error = Malformed of string

let blank = { sizes = Names.empty; shown = Names.empty; picks = Names.empty; marks = Names.empty }
let empty = { sheets = Names.empty; documents = None }

let apply ~layout (change : Protocol.layout_change) t =
  let changed change =
    { t with sheets = Names.update layout (fun sheet -> Some (change (Option.value ~default:blank sheet))) t.sheets }
  in
  match change with
  | Layout_resized { split; sizes } ->
      changed (fun sheet ->
          {
            sheet with
            sizes =
              Names.add split
                (List.fold_left (fun panes (size : Protocol.pane_size) -> Names.add size.pane (max 0 size.size) panes) Names.empty sizes)
                sheet.sizes;
          })
  | Layout_folded { pane; fold } -> changed (fun sheet -> { sheet with shown = Names.add pane fold sheet.shown })
  | Layout_picked { host; item } -> changed (fun sheet -> { sheet with picks = Names.add host item sheet.picks })
  | Layout_marked { review; file; mark } ->
      changed (fun sheet ->
          {
            sheet with
            marks =
              Names.update review
                (fun files ->
                  let files = Option.value ~default:Files.empty files in
                  Some (match mark with File_viewed -> Files.add file files | File_unviewed -> Files.remove file files))
                sheet.marks;
          })
  | Layout_arranged { groups; focused } ->
      let once tabs = List.rev (List.fold_left (fun kept tab -> if List.mem tab kept then kept else tab :: kept) [] tabs) in
      let groups =
        List.filter_map
          (fun (group : Protocol.tab_group) -> match once group.tabs with [] -> None | tabs -> Some { group with tabs })
          groups
      in
      {
        t with
        documents =
          Some
            {
              groups =
                List.map
                  (fun (group : Protocol.tab_group) ->
                    { group with active = (if List.mem group.active group.tabs then group.active else List.hd group.tabs) })
                  groups;
              focused = max 0 (min focused (List.length groups - 1));
            };
      }

let fold ~viewer events =
  List.fold_left
    (fun t (event : Protocol.event) ->
      match event.body with Layout_committed { viewer = who; layout; change } when who = viewer -> apply ~layout change t | _ -> t)
    empty events

let json t =
  let names encode map = `Assoc (List.map (fun (key, value) -> (key, encode value)) (Names.bindings map)) in
  `Assoc
    [
      ( "layouts",
        names
          (fun sheet ->
            `Assoc
              [
                ("sizes", names (names (fun size -> `Int size)) sheet.sizes);
                ("shown", names (function Protocol.Pane_open -> `String "open" | Pane_shut -> `String "shut") sheet.shown);
                ("picks", names (fun item -> `String item) sheet.picks);
                ("marks", names (fun files -> `List (List.map (fun file -> `String file) (Files.elements files))) sheet.marks);
              ])
          t.sheets );
      ( "documents",
        Option.fold ~none:`Null
          ~some:(fun documents ->
            `Assoc
              [ ("groups", `List (List.map Protocol.tab_group_to_json documents.groups)); ("focused", `Int documents.focused) ])
          t.documents );
    ]

let of_json json =
  let malformed what = Error (`Arrangement (Malformed what)) in
  let names what read = function
    | `Assoc members ->
        List.fold_left
          (fun found (key, value) -> Result.bind found (fun map -> Result.map (fun value -> Names.add key value map) (read value)))
          (Ok Names.empty) members
    | _ -> malformed what
  in
  let text what = function `String value -> Ok value | _ -> malformed what in
  let sheet = function
    | `Assoc members ->
        let member key = Option.value ~default:(`Assoc []) (List.assoc_opt key members) in
        Result.bind (names "sizes" (names "a split" (function `Int size when size >= 0 -> Ok size | _ -> malformed "a size")) (member "sizes"))
          (fun sizes ->
            Result.bind
              (names "shown"
                 (function `String "open" -> Ok Protocol.Pane_open | `String "shut" -> Ok Protocol.Pane_shut | _ -> malformed "a fold")
                 (member "shown"))
              (fun shown ->
                Result.bind (names "picks" (text "a pick") (member "picks")) (fun picks ->
                    Result.map
                      (fun marks -> { sizes; shown; picks; marks })
                      (names "marks"
                         (function
                           | `List files ->
                               List.fold_left
                                 (fun found file -> Result.bind found (fun set -> Result.map (fun file -> Files.add file set) (text "a file" file)))
                                 (Ok Files.empty) files
                           | _ -> malformed "marks")
                         (member "marks")))))
    | _ -> malformed "a layout"
  in
  match json with
  | `Assoc members ->
      Result.bind (names "layouts" sheet (Option.value ~default:(`Assoc []) (List.assoc_opt "layouts" members))) (fun sheets ->
          match List.assoc_opt "documents" members with
          | None | Some `Null -> Ok { sheets; documents = None }
          | Some (`Assoc fields) -> (
              match (List.assoc_opt "groups" fields, List.assoc_opt "focused" fields) with
              | Some (`List groups), Some (`Int focused) ->
                  Result.map
                    (fun groups -> { sheets; documents = Some { groups; focused } })
                    (List.fold_right
                       (fun group rest ->
                         Result.bind rest (fun rest ->
                             match Protocol.tab_group_of_json group with
                             | Ok group -> Ok (group :: rest)
                             | Error (`Protocol _) -> malformed "a group"))
                       groups (Ok []))
              | _ -> malformed "documents")
          | Some _ -> malformed "documents")
  | _ -> malformed "an arrangement"

let equal one other =
  Names.equal
    (fun a b ->
      Names.equal (Names.equal Int.equal) a.sizes b.sizes
      && Names.equal ( = ) a.shown b.shown
      && Names.equal String.equal a.picks b.picks
      && Names.equal Files.equal a.marks b.marks)
    one.sheets other.sheets
  && Option.equal (fun a b -> a.groups = b.groups && a.focused = b.focused) one.documents other.documents

let host log ~session hub =
  let text key arguments = Yojson.Safe.Util.(to_string_option (member key arguments)) in
  let failed code fields = `Assoc (("code", `String code) :: fields) in
  let needed key arguments found =
    Option.fold ~none:(Lwt.return_error (failed "missing_argument" [ ("argument", `String key) ])) ~some:found (text key arguments)
  in
  let viewer = "The viewer's id, which the shell keeps per browser." in
  let tool name about access properties required serve : Integration.Hub.served =
    {
      tool =
        {
          name;
          about;
          access;
          schema =
            `Assoc
              [
                ("type", `String "object");
                ( "properties",
                  `Assoc (List.map (fun (key, (kind, about)) -> (key, `Assoc [ ("type", `String kind); ("description", `String about) ])) properties)
                );
                ("required", `List (List.map (fun key -> `String key) required));
              ];
        };
      serve;
    }
  in
  Integration.Hub.host hub ~name:"layout" ~title:"Layout" ~category:"TeaIDE"
    ~changed:(fun () -> Lwt.map ignore (Log.after log (Log.last log)))
    [
      tool "arrangement" "One viewer's arrangement of the workspace: sizes, shown docks and panes, picked views, open documents, files marked viewed."
        Integration.Client.Reads
        [ ("viewer", ("string", viewer)) ]
        [ "viewer" ]
        (fun arguments -> needed "viewer" arguments (fun viewer -> Lwt.return_ok (json (fold ~viewer (Log.since log 0)))));
      tool "commit" "Records one finished change to a viewer's arrangement of a named layout, as the shell commits it after a gesture."
        Integration.Client.Changes
        [
          ("viewer", ("string", viewer));
          ("layout", ("string", "The named layout the change belongs to; documents belong to every layout."));
          ("change", ("object", "resized {split, sizes: [{pane, size}]}, folded {pane, fold: open|shut}, picked {host, item}, arranged {groups: [{tabs, active}], focused} or marked {review, file, mark: viewed|unviewed}, each with its tag."));
        ]
        [ "viewer"; "layout"; "change" ]
        (fun arguments ->
          needed "viewer" arguments (fun viewer ->
              needed "layout" arguments (fun layout ->
                  match Protocol.layout_change_of_json (Yojson.Safe.Util.member "change" arguments) with
                  | Error (`Protocol _) -> Lwt.return_error (failed "malformed_change" [ ("change", Yojson.Safe.Util.member "change" arguments) ])
                  | Ok change ->
                      ignore (Log.append log ~session (Layout_committed { viewer; layout; change }));
                      Lwt.return_ok (`Assoc [ ("viewer", `String viewer); ("layout", `String layout) ]))));
    ]
