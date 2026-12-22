open Lwt.Syntax

module Name = struct
  type t = Name of string [@@unboxed]

  let parsed text =
    match List.of_seq (String.to_seq text) with
    | 'A' .. 'Z' :: rest when List.length rest < 64 && List.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) rest ->
        Some (Name text)
    | _ -> None

  let widget (Name name) = Protocol.Widget_id name
  let to_string (Name name) = name

  let derived ask ~taken =
    let fillers =
      [
        "a"; "an"; "the"; "make"; "build"; "create"; "write"; "widget"; "widgets"; "that"; "which"; "with"; "for"; "of"; "to"; "on"; "in"; "me";
        "please"; "new"; "another"; "i"; "want"; "need"; "can"; "you"; "could"; "it"; "and"; "is"; "are"; "from"; "by";
        "сделай"; "сделайте"; "сделать"; "создай"; "создать"; "напиши"; "виджет"; "виджета"; "виджетом"; "который"; "которая"; "которое";
        "которые"; "которых"; "с"; "со"; "в"; "на"; "для"; "и"; "от"; "мне"; "пожалуйста"; "новый"; "ещё"; "еще"; "чтобы"; "можно";
        "можешь"; "хочу"; "нужен"; "по"; "к"; "из"; "это";
      ]
    in
    let latin =
      [
        ("а", "a"); ("б", "b"); ("в", "v"); ("г", "g"); ("д", "d"); ("е", "e"); ("ё", "e"); ("ж", "zh"); ("з", "z"); ("и", "i"); ("й", "y");
        ("к", "k"); ("л", "l"); ("м", "m"); ("н", "n"); ("о", "o"); ("п", "p"); ("р", "r"); ("с", "s"); ("т", "t"); ("у", "u"); ("ф", "f");
        ("х", "kh"); ("ц", "ts"); ("ч", "ch"); ("ш", "sh"); ("щ", "shch"); ("ъ", ""); ("ы", "y"); ("ь", ""); ("э", "e"); ("ю", "yu"); ("я", "ya");
      ]
    in
    let spelt word =
      let buffer = Buffer.create (String.length word) in
      let rec walk at =
        match at < String.length word with
        | false -> Buffer.contents buffer
        | true -> (
            let decoded = String.get_utf_8_uchar word at in
            let length = Uchar.utf_decode_length decoded in
            let piece = String.sub word at length in
            match List.assoc_opt piece latin with
            | Some spelt ->
                Buffer.add_string buffer spelt;
                walk (at + length)
            | None when length = 1 && ((piece.[0] >= 'a' && piece.[0] <= 'z') || (piece.[0] >= '0' && piece.[0] <= '9')) ->
                Buffer.add_string buffer piece;
                walk (at + length)
            | None -> walk (at + length))
      in
      walk 0
    in
    let chosen =
      List.filteri (fun index _ -> index < 3)
        (List.filter_map
           (fun word -> match List.mem word fillers with true -> None | false -> ( match spelt word with "" -> None | spelt -> Some spelt))
           (Self.Names.words ask))
    in
    let stem =
      match String.concat "" (List.map String.capitalize_ascii chosen) with
      | "" -> "Widget"
      | joined when joined.[0] >= '0' && joined.[0] <= '9' -> "Widget" ^ joined
      | joined -> joined
    in
    let stem = match String.length stem > 40 with true -> String.sub stem 0 40 | false -> stem in
    let rec free number =
      let candidate = match number with 1 -> stem | number -> stem ^ string_of_int number in
      match List.mem (Name candidate) taken with true -> free (number + 1) | false -> Name candidate
    in
    free 1
end

let display_title source =
  Option.bind (Self.Names.doc_of_source source) (fun doc ->
      let prefix = "Display title:" in
      match String.starts_with ~prefix doc with
      | false -> None
      | true ->
          let title = String.trim (String.sub doc (String.length prefix) (String.length doc - String.length prefix)) in
          (match title with "" -> None | title -> Some title))

let worded name =
  let words = Buffer.create (String.length name + 4) in
  String.iteri
    (fun at letter ->
      let lower = Char.lowercase_ascii letter in
      if at > 0 && lower <> letter then Buffer.add_string words (" " ^ String.make 1 lower) else Buffer.add_char words letter)
    name;
  Buffer.contents words

let title ~name source = Option.value ~default:(worded name) (display_title source)

type t = { project : string; folder : Servers.Root.t }

let personal ~config ~project = { project; folder = Servers.Root.placed ~project (Filename.concat config "widgets") }
let shared ~project = { project; folder = Inside [ ".teaide"; "workspace"; "widgets" ] }
let granted layer = Result.map_error (fun (`Root report) -> `Layer report) (Servers.Root.granted ~project:layer.project layer.folder)
let file layer name = Filename.concat (Servers.Root.directory ~project:layer.project layer.folder) (Name.to_string name ^ ".elm")

let held layer =
  match Sys.readdir (Servers.Root.directory ~project:layer.project layer.folder) with
  | exception Sys_error _ -> []
  | names ->
      List.filter_map
        (fun file_name ->
          Option.bind (Filename.chop_suffix_opt ~suffix:".elm" file_name) (fun base ->
              Option.bind (Name.parsed base) (fun name ->
                  match In_channel.with_open_bin (file layer name) In_channel.input_all with
                  | text -> Some (name, text)
                  | exception Sys_error _ -> None)))
        (List.sort String.compare (Array.to_list names))

let reached layer name =
  Result.bind (granted layer) (fun (os, folder) ->
      Result.map
        (fun path -> (Os.workspace os, path))
        (Result.map_error
           (fun (`Tools _) -> `Layer ("not a widget file: " ^ Name.to_string name))
           (Tools.Path.of_rooted ((folder :> string) ^ "/" ^ Name.to_string name ^ ".elm"))))

let failed (`Tools (Tools.Not_found report | Denied report | Conflict report | Unavailable report)) = `Layer report

let written layer name source =
  Result.fold ~error:Lwt.return_error
    ~ok:(fun (workspace, path) -> Lwt.map (Result.map_error failed) (Tools.write workspace path source))
    (reached layer name)

let restored layer name earlier =
  Result.fold ~error:Lwt.return_error
    ~ok:(fun (workspace, path) ->
      let* now = Tools.read workspace path in
      match (now, earlier) with
      | Error (`Tools (Tools.Not_found _)), None -> Lwt.return_ok ()
      | Error (`Tools (Tools.Not_found _)), Some source -> Lwt.map (Result.map_error failed) (Tools.write workspace path source)
      | Error problem, _ -> Lwt.return_error (failed problem)
      | Ok now, after -> Lwt.map (Result.map_error failed) (Tools.commit workspace [ { Tools.path; before = Some now; after } ]))
    (reached layer name)

let changed layer name ~before ~after =
  Result.fold ~error:Lwt.return_error
    ~ok:(fun (workspace, path) ->
      Lwt.map (Result.map_error failed) (Tools.commit workspace [ { Tools.path; before; after } ]))
    (reached layer name)
