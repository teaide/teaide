open Lwt.Syntax

type process = { pid : int; parent : int; group : int; age : Duration.t; spent : Duration.t; line : string }
type t = int

let of_ps out =
  let clock text =
    let days, rest = match String.split_on_char '-' text with [ days; rest ] -> (float_of_string_opt days, rest) | _ -> (Some 0., text) in
    let whole = List.fold_left (fun total part -> Option.bind total (fun total -> Option.map (fun part -> (total *. 60.) +. part) (float_of_string_opt part))) (Some 0.) (String.split_on_char ':' rest) in
    Option.bind days (fun days -> Option.map (fun whole -> Duration.of_seconds ((days *. 86_400.) +. whole)) whole)
  in
  let process row =
    match List.filter (( <> ) "") (String.split_on_char ' ' row) with
    | pid :: parent :: group :: age :: spent :: line -> (
        match (int_of_string_opt pid, int_of_string_opt parent, int_of_string_opt group, clock age, clock spent) with
        | Some pid, Some parent, Some group, Some age, Some spent -> Some { pid; parent; group; age; spent; line = String.concat " " line }
        | _ -> None)
    | _ -> None
  in
  List.filter_map process (String.split_on_char '\n' out)

let read program arguments =
  Lwt.catch
    (fun () ->
      Children.within ~limit:(Duration.of_seconds 5.) (program, Array.of_list (program :: arguments)) (fun process ->
          let* () = Lwt_io.close process#stdin in
          Lwt_io.read process#stdout))
    (function Lwt.Canceled as stopped -> Lwt.fail stopped | _ -> Lwt.return "")

let processes () = Lwt.map of_ps (read "ps" [ "-axww"; "-o"; "pid=,ppid=,pgid=,etime=,time=,command=" ])

let find ~runtime ~line ~ago processes =
  let rec under pid = List.concat_map (fun child -> child :: under child.pid) (List.filter (fun each -> each.parent = pid && each.pid <> pid) processes) in
  let own = List.find_map (fun each -> if each.pid = runtime then Some each.group else None) processes in
  let leaders = List.filter (fun each -> each.pid = each.group && Some each.group <> own) (under runtime) in
  let bare text = String.concat "" (String.fold_right (fun char kept -> match char with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> String.make 1 char :: kept | _ -> kept) text []) in
  let words = bare line in
  let holds text =
    let width = String.length words in
    width > 0 && List.exists (fun at -> String.equal (String.sub text at width) words) (List.init (max 0 (String.length text - width + 1)) Fun.id)
  in
  let named = List.filter (fun each -> holds (bare each.line)) leaders in
  let spoken text = List.filter (fun word -> String.length word > 0) (List.map bare (List.concat_map (String.split_on_char ';') (List.concat_map (String.split_on_char '&') (String.split_on_char ' ' text)))) in
  let left_by_shell each = List.exists (fun last -> List.mem last (spoken line)) (List.take 1 (List.rev (spoken each.line))) in
  let recent = List.filter (fun each -> Duration.compare each.age (Duration.add ago (Duration.of_seconds 2.)) <= 0) in
  match (recent named, recent leaders) with
  | [ only ], _ -> Some only.group
  | [], [ only ] when left_by_shell only -> Some only.group
  | [], [ _ ] -> None
  | [], ([] | _ :: _ :: _) | _ :: _ :: _, _ -> None

let output command =
  let file = Printf.sprintf "/proc/%d/fd/1" command in
  let+ told =
    if Sys.file_exists "/proc/self/fd" then
      Lwt.catch (fun () -> Lwt.map Option.some (Lwt_unix.readlink file)) (fun _ -> Lwt.return_none)
    else
      Lwt.map
        (fun out -> List.find_map (fun row -> if String.starts_with ~prefix:"n/" row then Some (String.sub row 1 (String.length row - 1)) else None) (String.split_on_char '\n' out))
        (read "lsof" [ "-a"; "-p"; string_of_int command; "-d"; "1"; "-Fn" ])
  in
  Option.bind told (fun path -> match (Unix.stat path).st_kind with S_REG -> Some path | _ -> None | exception Unix.Unix_error _ -> None)

let ended command =
  let signal which = match Unix.kill (-command) which with () -> true | exception Unix.Unix_error _ -> false in
  let rec over until =
    match (signal 0, Unix.gettimeofday () > until) with
    | false, _ -> Lwt.return_unit
    | true, true -> ignore (signal Sys.sigkill); Lwt.return_unit
    | true, false -> Lwt.bind (Duration.sleep (Duration.of_ms 20)) (fun () -> over until)
  in
  ignore (signal Sys.sigterm);
  Lwt.no_cancel (over (Unix.gettimeofday () +. 1.))

module Pulse = struct
  type standing = Seen of { written : int; spent : Duration.t } | Unseen | Gone
  type t = { moved : float; standing : standing }
  type state = Working | Idle of { since : float } | Over

  let quiet = Duration.of_seconds 30.
  let first ~now = { moved = now; standing = Unseen }

  let seen ~now ~written command processes pulse =
    match List.filter (fun each -> each.group = command) processes with
    | [] -> { pulse with standing = Gone }
    | group ->
        let spent = List.fold_left (fun total each -> Duration.add total each.spent) Duration.zero group in
        let standing = Seen { written; spent } in
        { moved = (if standing = pulse.standing then pulse.moved else now); standing }

  let state ~now pulse =
    match pulse.standing with
    | Gone -> Over
    | Seen _ when Duration.compare (Duration.between pulse.moved now) quiet >= 0 -> Idle { since = pulse.moved }
    | Seen _ | Unseen -> Working
end

module Live = struct
  type t = {
    key : string;
    line : string;
    why : string option;
    runtime : int option;
    began : float;
    mutable lasted : Duration.t;
    mutable told : string option;
    mutable written : int;
    mutable found : int option;
    mutable pulse : Pulse.t;
  }

  type sight = Unfound | Found of Pulse.state
  type look = { sight : sight; lasted : Duration.t; output : string option }

  let kept = 16_000

  let began ~key ~line ~why ~runtime =
    let now = Unix.gettimeofday () in
    { key; line; why; runtime; began = now; lasted = Duration.zero; told = None; written = 0; found = None; pulse = Pulse.first ~now }

  let ending text = String.sub text (max 0 (String.length text - kept)) (min kept (String.length text))

  let said t more =
    t.written <- t.written + String.length more;
    t.told <- Some (ending (Option.value ~default:"" t.told ^ more))

  let found t processes =
    if Option.is_none t.found then
      t.found <- Option.bind t.runtime (fun runtime -> find ~runtime ~line:t.line ~ago:(Duration.between t.began (Unix.gettimeofday ())) processes);
    t.found

  let readable text =
    let uncoloured = Re.replace_string (Re.compile (Re.Perl.re "\027(?:\\[[0-9;?]*[ -/]*[@-~]|\\][^\007\027]*(?:\007|\027\\\\)|[@-Z\\\\^_])")) ~by:"" text in
    let shown line =
      let line = if String.ends_with ~suffix:"\r" line then String.sub line 0 (String.length line - 1) else line in
      Option.fold ~none:line ~some:(fun at -> String.sub line (at + 1) (String.length line - at - 1)) (String.rindex_opt line '\r')
    in
    let lines = String.concat "\n" (List.map shown (String.split_on_char '\n' uncoloured)) in
    let buffer = Buffer.create (String.length lines) in
    let rec kept_from at =
      if at < String.length lines then begin
        let decoded = String.get_utf_8_uchar lines at in
        (match Uchar.to_int (Uchar.utf_decode_uchar decoded) with
        | 0x09 | 0x0a -> Buffer.add_utf_8_uchar buffer (Uchar.utf_decode_uchar decoded)
        | point when point < 0x20 || point = 0x7f -> ()
        | _ -> Buffer.add_utf_8_uchar buffer (Uchar.utf_decode_uchar decoded));
        kept_from (at + Uchar.utf_decode_length decoded)
      end
    in
    kept_from 0;
    Buffer.contents buffer

  let look processes t =
    let+ file = Option.fold ~none:Lwt.return_none ~some:output (found t processes) in
    let read path =
      In_channel.with_open_bin path (fun channel ->
          let whole = Int64.to_int (In_channel.length channel) in
          In_channel.seek channel (Int64.of_int (max 0 (whole - kept)));
          (whole, Option.value ~default:"" (In_channel.really_input_string channel (min whole kept))))
    in
    let from_file = Option.bind file (fun path -> match read path with told -> Some told | exception Sys_error _ -> None) in
    let written, output = match (t.told, from_file) with Some told, _ -> (t.written, Some told) | None, Some (whole, text) -> (whole, Some text) | None, None -> (0, None) in
    let now = Unix.gettimeofday () in
    Option.iter (fun command -> t.pulse <- Pulse.seen ~now ~written command processes t.pulse) t.found;
    Option.iter (fun command -> Option.iter (fun each -> t.lasted <- each.age) (List.find_opt (fun each -> each.pid = command) processes)) t.found;
    let whole_lines text = Option.fold ~none:text ~some:(fun at -> String.sub text (at + 1) (String.length text - at - 1)) (String.index_opt text '\n') in
    let shown =
      Option.bind output (fun text ->
          match (readable text, written > kept) with
          | text, _ when String.trim text = "" -> None
          | text, true -> Some ("… earlier output is not shown\n" ^ whole_lines text)
          | text, false -> Some text)
    in
    match t.found with
    | Some _ -> { sight = Found (Pulse.state ~now t.pulse); lasted = t.lasted; output = shown }
    | None -> { sight = Unfound; lasted = Duration.between t.began now; output = shown }

  let skipped t = Option.fold ~none:Lwt.return_unit ~some:ended t.found
end
