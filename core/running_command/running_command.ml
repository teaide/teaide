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
  let named =
    let holds text =
      let width = String.length words in
      width > 0 && List.exists (fun at -> String.equal (String.sub text at width) words) (List.init (max 0 (String.length text - width + 1)) Fun.id)
    in
    List.filter (fun each -> holds (bare each.line)) leaders
  in
  let recent = List.filter (fun each -> Duration.compare each.age (Duration.add ago (Duration.of_seconds 2.)) <= 0) in
  match (recent named, recent leaders) with
  | [ only ], _ | [], [ only ] -> Some only.group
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
