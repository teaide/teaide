type buffer = Main | Alternate
type cursor = { row : int; column : int }
type view = { size : Size.t; lines : string list; cursor : cursor; buffer : buffer; scrollback : string list }

(** Where the parser stands between two bytes. *)
type parse =
  | Ground
  | Escape
  | Designate  (** After ESC and an introducer that takes one more byte, such as a character set. *)
  | Control of Buffer.t  (** Inside CSI: the parameter and intermediate bytes so far. *)
  | Passage  (** Inside OSC, DCS, SOS, PM or APC, skipped up to BEL or ST. *)
  | Passage_escape  (** ESC inside such a string; a backslash ends it, anything else starts the next sequence. *)

(** Whether the next character goes at the cursor, or first wraps because the cursor passed the last column. *)
type edge = Inside | Beyond

(** The main grid and cursor, kept while the alternate screen is shown. *)
type shown = Primary | Secondary of { grid : Uchar.t array array; row : int; column : int }

(** Where lines that scroll off the top go. *)
type fate = Kept | Dropped

type t = {
  mutable size : Size.t;
  mutable grid : Uchar.t array array;
  mutable shown : shown;
  mutable row : int;
  mutable column : int;
  mutable edge : edge;
  mutable top : int;
  mutable bottom : int;
  mutable saved : int * int;
  mutable parse : parse;
  mutable carry : string;
  history : string Queue.t;
}

let blank = Uchar.of_char ' '
let fresh (size : Size.t) = Array.init size.rows (fun _ -> Array.make size.cols blank)

let rendered cells =
  let rec last i = if i >= 0 && Uchar.equal cells.(i) blank then last (i - 1) else i in
  let text = Buffer.create (Array.length cells) in
  for i = 0 to last (Array.length cells - 1) do
    Buffer.add_utf_8_uchar text cells.(i)
  done;
  Buffer.contents text

let create (size : Size.t) =
  {
    size;
    grid = fresh size;
    shown = Primary;
    row = 0;
    column = 0;
    edge = Inside;
    top = 0;
    bottom = size.rows - 1;
    saved = (0, 0);
    parse = Ground;
    carry = "";
    history = Queue.create ();
  }

let remember t line =
  Queue.push (rendered line) t.history;
  if Queue.length t.history > 5000 then ignore (Queue.pop t.history)

let place t row column =
  t.row <- max 0 (min (t.size.rows - 1) row);
  t.column <- max 0 (min (t.size.cols - 1) column);
  t.edge <- Inside

let feed t chunk =
  let lift ~from count fate =
    for _ = 1 to max 0 (min count (t.bottom - from + 1)) do
      let first = t.grid.(from) in
      (match (fate, t.shown, from) with Kept, Primary, 0 -> remember t first | Kept, (Primary | Secondary _), _ | Dropped, _, _ -> ());
      Array.blit t.grid (from + 1) t.grid from (t.bottom - from);
      Array.fill first 0 t.size.cols blank;
      t.grid.(t.bottom) <- first
    done
  in
  let lower ~from count =
    for _ = 1 to max 0 (min count (t.bottom - from + 1)) do
      let last = t.grid.(t.bottom) in
      Array.blit t.grid from t.grid (from + 1) (t.bottom - from);
      Array.fill last 0 t.size.cols blank;
      t.grid.(from) <- last
    done
  in
  let line_feed () =
    t.edge <- Inside;
    if t.row = t.bottom then lift ~from:t.top 1 Kept else if t.row < t.size.rows - 1 then t.row <- t.row + 1
  in
  let put c =
    (match t.edge with
    | Beyond ->
        t.column <- 0;
        line_feed ()
    | Inside -> ());
    t.grid.(t.row).(t.column) <- c;
    if t.column = t.size.cols - 1 then t.edge <- Beyond else t.column <- t.column + 1
  in
  let blanked row first last = Array.fill t.grid.(row) first (max 0 (min t.size.cols last - first)) blank in
  let alternate entering =
    match (entering, t.shown) with
    | `Enter, Primary ->
        t.shown <- Secondary { grid = t.grid; row = t.row; column = t.column };
        t.grid <- fresh t.size
    | `Leave, Secondary kept ->
        t.grid <- kept.grid;
        t.shown <- Primary;
        place t kept.row kept.column
    | `Enter, Secondary _ | `Leave, Primary -> ()
  in
  let control text final =
    let marker, body =
      match text with "" -> (None, "") | _ when String.contains "?><=" text.[0] -> (Some text.[0], String.sub text 1 (String.length text - 1)) | _ -> (None, text)
    in
    let farthest = 9_999 in
    let number text = match int_of_string_opt text with Some n -> Some (min n farthest) | None -> if String.length text > 9 then Some farthest else None in
    let numbers = List.map number (String.split_on_char ';' body) in
    let argument i = Option.join (List.nth_opt numbers i) in
    let moves i = match argument i with Some n when n > 0 -> n | Some _ | None -> 1 in
    let mode i = Option.value ~default:0 (argument i) in
    let cols = t.size.cols and rows = t.size.rows in
    match (marker, String.exists (fun c -> c >= ' ' && c <= '/') body, final) with
    | _, true, _ -> ()
    | None, false, '@' ->
        let line = t.grid.(t.row) and n = min (moves 0) (cols - t.column) in
        Array.blit line t.column line (t.column + n) (cols - t.column - n);
        blanked t.row t.column (t.column + n);
        t.edge <- Inside
    | None, false, 'A' -> place t (t.row - moves 0) t.column
    | None, false, ('B' | 'e') -> place t (t.row + moves 0) t.column
    | None, false, ('C' | 'a') -> place t t.row (t.column + moves 0)
    | None, false, 'D' -> place t t.row (t.column - moves 0)
    | None, false, 'E' -> place t (t.row + moves 0) 0
    | None, false, 'F' -> place t (t.row - moves 0) 0
    | None, false, ('G' | '`') -> place t t.row (moves 0 - 1)
    | None, false, ('H' | 'f') -> place t (moves 0 - 1) (moves 1 - 1)
    | None, false, 'd' -> place t (moves 0 - 1) t.column
    | None, false, 'J' -> (
        match mode 0 with
        | 0 ->
            blanked t.row t.column cols;
            for row = t.row + 1 to rows - 1 do
              blanked row 0 cols
            done
        | 1 ->
            blanked t.row 0 (t.column + 1);
            for row = 0 to t.row - 1 do
              blanked row 0 cols
            done
        | 2 ->
            for row = 0 to rows - 1 do
              blanked row 0 cols
            done
        | 3 -> Queue.clear t.history
        | _ -> ())
    | None, false, 'K' -> (
        match mode 0 with
        | 0 -> blanked t.row t.column cols
        | 1 -> blanked t.row 0 (t.column + 1)
        | 2 -> blanked t.row 0 cols
        | _ -> ())
    | None, false, 'L' -> if t.row >= t.top && t.row <= t.bottom then lower ~from:t.row (moves 0)
    | None, false, 'M' -> if t.row >= t.top && t.row <= t.bottom then lift ~from:t.row (moves 0) Dropped
    | None, false, 'P' ->
        let line = t.grid.(t.row) and n = min (moves 0) (cols - t.column) in
        Array.blit line (t.column + n) line t.column (cols - t.column - n);
        blanked t.row (cols - n) cols;
        t.edge <- Inside
    | None, false, 'S' -> lift ~from:t.top (moves 0) Dropped
    | None, false, 'T' -> lower ~from:t.top (moves 0)
    | None, false, 'X' -> blanked t.row t.column (t.column + moves 0)
    | None, false, 'r' ->
        let top = moves 0 - 1 and bottom = Option.fold ~none:rows ~some:(fun n -> if n > 0 then n else rows) (argument 1) - 1 in
        if top < bottom && bottom < rows then (
          t.top <- top;
          t.bottom <- bottom;
          place t 0 0)
    | None, false, 's' -> t.saved <- (t.row, t.column)
    | None, false, 'u' -> place t (fst t.saved) (snd t.saved)
    | Some '?', false, (('h' | 'l') as set) ->
        List.iter
          (function
            | Some (1049 | 1047 | 47) -> alternate (if set = 'h' then `Enter else `Leave)
            | Some _ | None -> ())
          numbers
    | _, false, _ -> ()
  in
  let escape byte =
    t.parse <- Ground;
    match byte with
    | '\x1b' -> t.parse <- Escape
    | '[' -> t.parse <- Control (Buffer.create 16)
    | ']' | 'P' | 'X' | '^' | '_' -> t.parse <- Passage
    | '(' | ')' | '*' | '+' | '-' | '.' | '/' | '#' | '%' | ' ' -> t.parse <- Designate
    | '7' -> t.saved <- (t.row, t.column)
    | '8' -> place t (fst t.saved) (snd t.saved)
    | 'D' -> line_feed ()
    | 'E' ->
        t.column <- 0;
        line_feed ()
    | 'M' -> if t.row = t.top then lower ~from:t.top 1 else place t (t.row - 1) t.column
    | 'c' ->
        t.grid <- fresh t.size;
        t.shown <- Primary;
        t.top <- 0;
        t.bottom <- t.size.rows - 1;
        place t 0 0
    | _ -> ()
  in
  let executed byte =
    match byte with
    | '\x1b' -> t.parse <- Escape
    | '\r' -> place t t.row 0
    | '\n' | '\x0b' | '\x0c' -> line_feed ()
    | '\b' -> place t t.row (t.column - 1)
    | '\t' -> place t t.row (min (t.size.cols - 1) (((t.column / 8) + 1) * 8))
    | _ -> ()
  in
  let data = t.carry ^ chunk in
  let n = String.length data in
  t.carry <- "";
  let rec step i =
    if i < n then
      let byte = data.[i] in
      match t.parse with
      | Ground when byte >= ' ' && byte < '\x7f' ->
          put (Uchar.of_char byte);
          step (i + 1)
      | Ground when byte < ' ' || byte = '\x7f' ->
          executed byte;
          step (i + 1)
      | Ground ->
          let decoded = String.get_utf_8_uchar data i in
          let expected = match byte with '\xc2' .. '\xdf' -> 2 | '\xe0' .. '\xef' -> 3 | '\xf0' .. '\xf4' -> 4 | _ -> 1 in
          if Uchar.utf_decode_is_valid decoded then (
            let c = Uchar.utf_decode_uchar decoded in
            if Uchar.to_int c >= 0xa0 then put c;
            step (i + Uchar.utf_decode_length decoded))
          else if n - i < expected && Uchar.utf_decode_length decoded = n - i then t.carry <- String.sub data i (n - i)
          else (
            put Uchar.rep;
            step (i + Uchar.utf_decode_length decoded))
      | Escape ->
          escape byte;
          step (i + 1)
      | Designate ->
          t.parse <- Ground;
          step (i + 1)
      | Control text when byte >= '@' && byte <= '~' ->
          t.parse <- Ground;
          control (Buffer.contents text) byte;
          step (i + 1)
      | Control text when byte >= ' ' && byte <= '?' ->
          if Buffer.length text < 64 then Buffer.add_char text byte;
          step (i + 1)
      | Control _ when byte = '\x18' || byte = '\x1a' ->
          t.parse <- Ground;
          step (i + 1)
      | Control _ when byte < ' ' ->
          executed byte;
          step (i + 1)
      | Control _ ->
          t.parse <- Ground;
          step (i + 1)
      | Passage ->
          (match byte with '\x07' -> t.parse <- Ground | '\x1b' -> t.parse <- Passage_escape | _ -> ());
          step (i + 1)
      | Passage_escape ->
          (match byte with '\\' -> t.parse <- Ground | _ -> escape byte);
          step (i + 1)
  in
  step 0

let resize t (size : Size.t) =
  let regrown grid row ~gone =
    let next = fresh size in
    Array.iteri
      (fun at line -> if at >= gone && at - gone < size.rows then Array.blit line 0 next.(at - gone) 0 (min size.cols (Array.length line)))
      grid;
    (next, max 0 (min (size.rows - 1) (row - gone)))
  in
  let scrolled grid gone = Array.iter (remember t) (Array.sub grid 0 gone) in
  let gone = max 0 (t.row - (size.rows - 1)) in
  (match t.shown with
  | Primary -> scrolled t.grid gone
  | Secondary kept ->
      let gone = max 0 (kept.row - (size.rows - 1)) in
      scrolled kept.grid gone;
      let grid, row = regrown kept.grid kept.row ~gone in
      t.shown <- Secondary { grid; row; column = min kept.column (size.cols - 1) });
  let grid, row = regrown t.grid t.row ~gone in
  t.grid <- grid;
  t.size <- size;
  t.top <- 0;
  t.bottom <- size.rows - 1;
  place t row t.column

let view t ~scrollback =
  let history = List.of_seq (Queue.to_seq t.history) in
  let skipped = List.length history - scrollback in
  {
    size = t.size;
    lines = Array.to_list (Array.map rendered t.grid);
    cursor = { row = t.row + 1; column = t.column + 1 };
    buffer = (match t.shown with Primary -> Main | Secondary _ -> Alternate);
    scrollback = List.filteri (fun at _ -> at >= skipped) history;
  }

let transcript t =
  let all = List.of_seq (Queue.to_seq t.history) @ Array.to_list (Array.map rendered t.grid) in
  List.fold_left (fun kept line -> match (kept, line) with [], "" -> [] | _ -> line :: kept) [] (List.rev all)
