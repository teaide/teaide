module Domain = struct
  open Jsonkit.Primitives

  type t =
    | Style [@name "style"]
    | Palette [@name "palette"]
    | Typography [@name "typography"]
    | Ux [@name "ux"]
    | Chart [@name "chart"]
    | Product [@name "product"]
    | Stack of string [@name "stack"]
  [@@deriving json] [@@compact_variants]

  let stacks =
    [ "react"; "nextjs"; "vue"; "svelte"; "astro"; "nuxtjs"; "nuxt-ui"; "angular"; "laravel"; "swiftui"; "react-native"; "flutter"; "jetpack-compose";
      "html-tailwind"; "shadcn"; "threejs"; "javafx"; "wpf"; "winui"; "avalonia"; "uno"; "uwp"; "pyside6-qss" ]

  let names = [ "style"; "palette"; "typography"; "ux"; "chart"; "product"; "stack" ]

  let of_string ~stack = function
    | "stack" -> Option.bind stack (fun stack -> if List.mem stack stacks then Some (Stack stack) else None)
    | word -> Derived.Word.read of_json word

  let to_string = function
    | Stack stack -> "stack " ^ stack
    | (Style | Palette | Typography | Ux | Chart | Product) as domain -> Derived.Word.said to_json domain
end

let tokens text =
  let stopwords =
    [ "a"; "an"; "and"; "are"; "as"; "at"; "be"; "by"; "for"; "from"; "in"; "into"; "is"; "it"; "of"; "on"; "or"; "that"; "the"; "this"; "to"; "with" ]
  in
  let lowered = String.lowercase_ascii text in
  let words = ref [] and current = Buffer.create 16 in
  let flush () =
    let word = Buffer.contents current in
    Buffer.clear current;
    if String.length word >= 2 && not (List.mem word stopwords) then words := word :: !words
  in
  String.iter (fun c -> match c with 'a' .. 'z' | '0' .. '9' | '\x80' .. '\xff' -> Buffer.add_char current c | _ -> flush ()) lowered;
  flush ();
  List.rev !words

module Table = struct
  type t = {
    header : string list;
    rows : string list array;
    counts : (string, int) Hashtbl.t array;
    lengths : int array;
    average : float;
    documents : (string, int) Hashtbl.t;
  }

  let make ~header ~searched rows =
    let rows = Array.of_list rows in
    let positions = List.filter_map (fun column -> List.find_index (fun name -> name = column) header) searched in
    let counts =
      Array.map
        (fun fields ->
          let table = Hashtbl.create 32 in
          List.iter
            (fun position ->
              Option.iter
                (fun field -> List.iter (fun word -> Hashtbl.replace table word (1 + Option.value ~default:0 (Hashtbl.find_opt table word))) (tokens field))
                (List.nth_opt fields position))
            positions;
          table)
        rows
    in
    let lengths = Array.map (fun table -> Hashtbl.fold (fun _ count total -> total + count) table 0) counts in
    let documents = Hashtbl.create 512 in
    Array.iter (fun table -> Hashtbl.iter (fun word _ -> Hashtbl.replace documents word (1 + Option.value ~default:0 (Hashtbl.find_opt documents word))) table) counts;
    {
      header;
      rows;
      counts;
      lengths;
      average = (match Array.length rows with 0 -> 1. | n -> Float.max 1. (float_of_int (Array.fold_left ( + ) 0 lengths) /. float_of_int n));
      documents;
    }

  let rows t = Array.length t.rows
end

type hit = { row : int; score : float; fields : (string * string) list }

let hit (table : Table.t) index score =
  {
    row = index + 1;
    score;
    fields = List.filter (fun (_, value) -> value <> "") (List.mapi (fun at name -> (name, Option.value ~default:"" (List.nth_opt table.rows.(index) at))) table.header);
  }

let rank (table : Table.t) ~query ~limit =
  let asked =
    List.fold_left
      (fun counted word -> match List.assoc_opt word counted with Some n -> (word, n + 1) :: List.remove_assoc word counted | None -> (word, 1) :: counted)
      [] (tokens query)
    |> List.sort compare
  in
  let total = float_of_int (Array.length table.rows) in
  let scored =
    List.init (Array.length table.rows) (fun index ->
        let length = float_of_int table.lengths.(index) in
        ( index,
          List.fold_left
            (fun score (word, times) ->
              match (Hashtbl.find_opt table.documents word, Hashtbl.find_opt table.counts.(index) word) with
              | Some documents, Some count ->
                  let documents = float_of_int documents and count = float_of_int count in
                  let idf = log (((total -. documents +. 0.5) /. (documents +. 0.5)) +. 1.) in
                  score +. (float_of_int times *. idf *. (count *. 2.5) /. (count +. (1.5 *. (0.25 +. (0.75 *. length /. table.average)))))
              | _ -> score)
            0. asked ))
  in
  List.filteri
    (fun at _ -> at < max 0 limit)
    (List.map
       (fun (index, score) -> hit table index score)
       (List.stable_sort (fun (_, a) (_, b) -> Float.compare b a) (List.filter (fun (_, score) -> score > 0.) scored)))

let row (table : Table.t) number = match number >= 1 && number <= Array.length table.rows with true -> Some (hit table (number - 1) 0.) | false -> None

type error = Unreadable of string | Malformed of { file : string; record : int }
type t = { data : string; tables : (string, Table.t) Hashtbl.t }

let open_ ~data = { data; tables = Hashtbl.create 8 }

let table t domain =
  let file, searched =
    match (domain : Domain.t) with
    | Style -> ("styles.csv", [ "Style ID"; "Style Category"; "Aliases"; "Keywords"; "Best For"; "Type"; "AI Prompt Keywords" ])
    | Palette -> ("colors.csv", [ "Product Type"; "Notes" ])
    | Typography -> ("typography.csv", [ "Font Pairing Name"; "Category"; "Mood/Style Keywords"; "Best For"; "Heading Font"; "Body Font" ])
    | Ux -> ("ux-guidelines.csv", [ "Category"; "Issue"; "Description"; "Platform" ])
    | Chart -> ("charts.csv", [ "Data Type"; "Keywords"; "Best Chart Type"; "When to Use"; "When NOT to Use"; "Accessibility Notes" ])
    | Product -> ("products.csv", [ "Product Type"; "Keywords"; "Primary Style Recommendation"; "Key Considerations" ])
    | Stack stack -> (Filename.concat "stacks" (stack ^ ".csv"), [ "Category"; "Guideline"; "Description"; "Do"; "Don't"; "Code Good"; "Code Bad" ])
  in
  match Hashtbl.find_opt t.tables file with
  | Some table -> Ok table
  | None -> (
      match In_channel.with_open_bin (Filename.concat t.data file) In_channel.input_all with
      | exception Sys_error report -> Error (`Search (Unreadable report))
      | text -> (
          match Csv.parse text with
          | Error (`Csv (Csv.Unclosed_quote record)) -> Error (`Search (Malformed { file; record }))
          | Ok [] -> Error (`Search (Malformed { file; record = 1 }))
          | Ok (header :: rows) ->
              let table = Table.make ~header ~searched (List.filter (fun fields -> List.exists (fun field -> field <> "") fields) rows) in
              Hashtbl.replace t.tables file table;
              Ok table))
