type t =
  | Workspace of { place : Protocol.workspace_place; surface : Protocol.workspace_surface }
  | Project
  | Unclear

(** How a word of the goal must match a hint: start with it, be it (alone or with a plural s), be exactly it, or be
    near it: start with its first four letters, or be one edit from it (two when the word has more than six letters), a
    transposition counting as one. *)
type fit = Prefix | Whole | Exact | Near

type hints = Stock | Planner_only | Widened of { workspace : string list; project : string list }

let hints_of_json json =
  let words key =
    Option.map
      (List.filter_map (fun word -> Option.bind (Yojson.Safe.Util.to_string_option word) (fun word -> match String.trim word with "" -> None | word -> Some (String.lowercase_ascii word))))
      (Yojson.Safe.Util.to_option Yojson.Safe.Util.to_list (Yojson.Safe.Util.member key json))
  in
  match json with
  | `String "stock" -> Some Stock
  | `String "planner_only" -> Some Planner_only
  | `Assoc _ -> Some (Widened { workspace = Option.value ~default:[] (words "workspace"); project = Option.value ~default:[] (words "project") })
  | _ -> None

let json_of_hints = function
  | Stock -> `String "stock"
  | Planner_only -> `String "planner_only"
  | Widened { workspace; project } ->
      `Assoc [ ("workspace", `List (List.map (fun word -> `String word) workspace)); ("project", `List (List.map (fun word -> `String word) project)) ]

let hinted hints text =
  let routed ~workspace_words ~project_words =
    let lowered =
      let buffer = Buffer.create (String.length text) in
      let n = String.length text in
      let rec walk i =
        match (i < n, i + 1 < n) with
        | false, _ -> ()
        | true, true when text.[i] = '\xD0' ->
            let next = Char.code text.[i + 1] in
            (match next with
            | _ when next >= 0x90 && next <= 0x9F -> Buffer.add_string buffer (Printf.sprintf "\xD0%c" (Char.chr (next + 0x20)))
            | _ when next >= 0xA0 && next <= 0xAF -> Buffer.add_string buffer (Printf.sprintf "\xD1%c" (Char.chr (next - 0x20)))
            | 0x81 -> Buffer.add_string buffer "\xD1\x91"
            | _ -> Buffer.add_string buffer (String.sub text i 2));
            walk (i + 2)
        | true, _ ->
            Buffer.add_char buffer (Char.lowercase_ascii text.[i]);
            walk (i + 1)
      in
      walk 0;
      Buffer.contents buffer
    in
    let words =
      List.filter
        (fun word -> word <> "")
        (String.split_on_char ' '
           (String.map
              (function
                | ',' | ';' | ':' | '!' | '?' | '"' | '\'' | '(' | ')' | '[' | ']' | '{' | '}' | '\n' | '\t' | '`' -> ' '
                | c -> c)
              lowered))
    in
    let words = List.map (fun word -> if String.ends_with ~suffix:"." word then String.sub word 0 (String.length word - 1) else word) words in
    let letters word =
      let rec go at found =
        if at >= String.length word then Array.of_list (List.rev found)
        else
          let decoded = String.get_utf_8_uchar word at in
          go (at + Uchar.utf_decode_length decoded) (Uchar.utf_decode_uchar decoded :: found)
      in
      go 0 []
    in
    let near hint word =
      let a = letters hint and b = letters word in
      let n = Array.length a and m = Array.length b in
      let distance = Array.make_matrix (n + 1) (m + 1) 0 in
      for i = 0 to n do distance.(i).(0) <- i done;
      for j = 0 to m do distance.(0).(j) <- j done;
      for i = 1 to n do
        for j = 1 to m do
          let cost = if Uchar.equal a.(i - 1) b.(j - 1) then 0 else 1 in
          let best = min (min (distance.(i - 1).(j) + 1) (distance.(i).(j - 1) + 1)) (distance.(i - 1).(j - 1) + cost) in
          distance.(i).(j) <-
            (match i > 1 && j > 1 && Uchar.equal a.(i - 1) b.(j - 2) && Uchar.equal a.(i - 2) b.(j - 1) with
            | true -> min best (distance.(i - 2).(j - 2) + 1)
            | false -> best)
        done
      done;
      let stem = Array.sub a 0 (min 4 n) in
      (m >= Array.length stem && Array.for_all2 Uchar.equal stem (Array.sub b 0 (Array.length stem)))
      || (m >= 4 && distance.(n).(m) <= if m > 6 then 2 else 1)
    in
    let fits word (hint, fit) =
      match fit with
      | Prefix -> String.starts_with ~prefix:hint word
      | Whole -> word = hint || word = hint ^ "s"
      | Exact -> word = hint
      | Near -> near hint word
    in
    let named ?(among = words) hints =
      let spaced = " " ^ String.concat " " among ^ " " in
      List.find_map
        (fun (hint, fit) ->
          match String.contains hint ' ' with
          | true ->
              let piece = " " ^ hint in
              let n = String.length piece in
              let rec at i = i + n <= String.length spaced && (String.sub spaced i n = piece || at (i + 1)) in
              Option.map (fun () -> hint) (if at 0 then Some () else None)
          | false -> List.find_opt (fun word -> fits word (hint, fit)) among)
        hints
    in
    let pathlike =
      List.find_opt
        (fun word ->
          (String.contains word '/' && String.length word > 2)
          || List.exists
               (fun suffix -> String.ends_with ~suffix word && String.length word > String.length suffix)
               [ ".ml"; ".mli"; ".ts"; ".tsx"; ".js"; ".py"; ".go"; ".rs"; ".md"; ".json"; ".elm"; ".sql"; ".opam" ])
        words
    in
    let surfaces = [ ("widget", Near); ("виджет", Near); ("panel", Prefix); ("панел", Prefix); ("tile", Whole); ("плитк", Prefix) ] @ List.map (fun word -> (word, Prefix)) workspace_words
    and verbs =
      [
        ("make", Prefix); ("create", Prefix); ("build", Prefix); ("write", Prefix); ("generate", Prefix); ("сделай", Prefix); ("создай", Prefix);
        ("напиши", Prefix); ("нарисуй", Prefix); ("сгенерируй", Prefix);
      ]
    in
    let widget = named surfaces
    and described =
      let noun word = List.exists (fits word) [ ("widget", Near); ("виджет", Near) ]
      and relative word =
        List.mem word [ "that"; "which"; "showing"; "listing"; "displaying"; "где"; "чтобы"; "показывающий" ]
        || List.exists (fun stem -> String.starts_with ~prefix:stem word) [ "котор" ]
      and article word = List.mem word [ "a"; "an"; "one"; "my"; "new"; "мой"; "новый" ] in
      let rec after = function
        | word :: (next :: _ as rest) -> (noun word && relative next) || after rest
        | [ _ ] | [] -> false
      in
      match (words, named verbs) with
      | first :: next :: _, _ when noun first && relative next -> Some Protocol.Widget
      | first :: second :: next :: _, _ when article first && noun second && relative next -> Some Protocol.Widget
      | _ :: _, Some _ when after words -> Some Protocol.Widget
      | _, (Some _ | None) -> None
    and labelled =
      Option.bind (String.index_opt lowered ':') (fun colon ->
          match String.split_on_char ' ' (String.trim (String.sub lowered 0 colon)) with
          | [ label ] -> List.find_opt (fits label) surfaces
          | _ -> None)
    and layer =
      named
        [
          ("theme", Whole); ("shortcut", Prefix); ("keybinding", Prefix); ("хоткей", Prefix); ("горяч", Prefix); ("status bar", Prefix); ("statusbar", Prefix);
          ("статусбар", Prefix); ("строк состояния", Prefix); ("строку состояния", Prefix);
        ]
    and laid_out = named [ ("layout", Prefix); ("раскладк", Prefix); ("лейаут", Prefix) ]
    and placing =
      named
        [
          ("move", Prefix); ("put", Exact); ("place", Exact); ("hide", Exact); ("show", Exact); ("switch", Prefix); ("save", Prefix); ("delete", Prefix);
          ("remove", Exact); ("dock", Exact); ("arrange", Exact); ("rearrange", Exact); ("add", Exact); ("pin", Exact); ("перенес", Prefix);
          ("перемест", Prefix); ("сдвин", Prefix); ("спрячь", Prefix); ("скрой", Prefix); ("убери", Prefix); ("покажи", Prefix); ("переключ", Prefix);
          ("сохрани", Prefix); ("удали", Prefix); ("добавь", Prefix); ("закрепи", Prefix); ("положи", Prefix); ("поставь", Prefix);
        ]
    and part =
      named
        [
          ("explorer", Prefix); ("sidebar", Prefix); ("side bar", Prefix); ("bottom panel", Prefix); ("left panel", Prefix); ("right panel", Prefix);
          ("terminal", Prefix); ("diff", Whole); ("editor", Prefix); ("rail", Whole); ("queue", Prefix); ("dock", Prefix); ("live tiles", Prefix);
          ("tiling wm", Prefix); ("tiling", Prefix); ("left", Whole); ("right", Whole); ("проводник", Prefix); ("панель", Prefix); ("панели", Prefix);
          ("терминал", Prefix); ("слева", Whole); ("справа", Whole); ("влево", Whole); ("вправо", Whole); ("плитки", Prefix);
        ]
    and making = named verbs
    and ide = named [ ("ide", Whole); ("teaide", Prefix); ("иде", Whole); ("workspace", Prefix); ("воркспейс", Prefix) ]
    and app =
      named
        [
          ("page", Whole); ("страниц", Prefix); ("app", Whole); ("приложен", Prefix); ("site", Whole); ("сайт", Prefix); ("component", Prefix);
          ("компонент", Prefix); ("landing", Prefix); ("лендинг", Prefix); ("frontend", Prefix); ("фронтенд", Prefix); ("react", Prefix); ("html", Whole); ("css", Whole);
        ]
    in
    let place : Protocol.workspace_place =
      Option.fold ~none:Protocol.Personal
        ~some:(fun _ -> Protocol.Shared)
        (named
           [
             ("for the team", Prefix); ("for my team", Prefix); ("для команды", Prefix); ("for this project", Prefix); ("для проекта", Prefix);
             ("для этого проекта", Prefix); ("for everyone", Prefix); ("для всех", Prefix);
           ])
    in
    let arranged =
      match (placing, part, laid_out, making) with
      | Some _, Some _, _, None | Some _, _, Some _, _ | None, _, Some _, Some _ | None, Some _, Some _, None -> Some Protocol.Arrangement
      | Some _, None, None, _ | Some _, Some _, None, Some _ | None, _, _, _ -> None
    in
    let surface : Protocol.workspace_surface option =
      match (layer, arranged, widget) with
      | Some _, _, _ -> Some Layer
      | None, Some _, _ -> arranged
      | None, None, Some _ -> Some Widget
      | None, None, None -> None
    in
    let code =
      let among = match surface with Some _ -> List.filter (fun word -> not (List.exists (fits word) verbs)) words | None -> words in
      Option.fold ~some:Option.some pathlike
        ~none:
          (named ~among
             ([
                ("test", Prefix); ("тест", Prefix); ("cram", Whole); ("qcheck", Prefix); ("fix", Prefix); ("почин", Prefix); ("исправ", Prefix);
                ("refactor", Prefix); ("рефактор", Prefix); ("bug", Prefix); ("баг", Prefix); ("migrat", Prefix); ("миграц", Prefix); ("compile", Prefix);
                ("компил", Prefix); ("build", Prefix); ("сборк", Prefix); ("endpoint", Prefix); ("route", Prefix); ("роут", Prefix); ("function", Prefix);
                ("функци", Prefix); ("module", Prefix); ("модул", Prefix); ("library", Prefix); ("библиотек", Prefix); ("opam", Whole); ("dune", Whole);
                ("readme", Prefix); ("commit", Prefix); ("коммит", Prefix);
              ]
             @ List.map (fun word -> (word, Prefix)) project_words))
    in
    Option.fold (match labelled with Some _ -> Some Protocol.Widget | None -> described)
      ~some:(fun surface -> Workspace { place; surface })
      ~none:
        (match (surface, code, app, ide) with
        | Some Arrangement, _, _, _ when Option.is_some laid_out -> Workspace { place; surface = Arrangement }
        | Some surface, None, None, _ | Some surface, None, Some _, Some _ -> Workspace { place; surface }
        | None, Some _, _, _ -> Project
        | Some _, Some _, _, _ | Some _, None, Some _, None | None, None, _, _ -> Unclear)
  in
  match hints with
  | Planner_only -> Unclear
  | Stock -> routed ~workspace_words:[] ~project_words:[]
  | Widened { workspace; project } -> routed ~workspace_words:workspace ~project_words:project
