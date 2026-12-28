(* A browser's terminal over the real core and the real terminal server: a session outlives its sockets, its output
   arrives whole, in order and once, its end is told, and nothing runs that nobody was told of or allowed. *)
open QCheck2
open Lwt.Syntax

module Wire = struct
  open Jsonkit.Primitives

  type named = { id : string } [@@deriving of_json]
  type attached = { attached : named } [@@deriving of_json]
  type code = { code : int } [@@deriving of_json]
  type exited = { exited : code } [@@deriving of_json]
  type reason = { code : string } [@@deriving of_json]
  type refused = { refused : reason } [@@deriving of_json]
  type state = Live [@name "running"] | Ending [@name "ending"] | Ended [@name "exited"] [@@deriving of_json] [@@compact_variants]
  type session = { id : string; pid : int; state : state } [@@deriving of_json]
  type sessions = { sessions : session list } [@@deriving of_json]
end

(** What the core tells a browser, in the order it came. *)
type heard = Attached of string | Output of string | Exited of int | Refused of string | Ended

type browser = { fd : Lwt_unix.file_descr; input : Lwt_io.input_channel; served : unit Lwt.t }

let mcp = Filename.concat (Sys.getcwd ()) "../../../integrations/teaide_mcp.exe"

(** Whether the person let TeaIDE run code from the folder. *)
type standing = Trusted | Untrusted

let hub standing =
  let dir = Pbt.temp_dir "teaide-pbt-pty-" in
  Sys.mkdir (Filename.concat dir ".teaide") 0o755;
  Out_channel.with_open_bin
    (List.fold_left Filename.concat dir [ ".teaide"; "integrations.json" ])
    (fun channel ->
      Printf.fprintf channel
        {|{"integrations":[{"name":"terminal","title":"Terminal","category":"Test","use":"demo","demo":{"transport":"stdio","command":%S,"args":["terminal"],"env":{}},"needs":[]}]}|}
        mcp);
  (match standing with Trusted -> Result.iter_error (fun _ -> failwith "trust") (Trust.grant ~project:dir) | Untrusted -> ());
  (dir, Integration.Hub.start ~project:dir ~path:[])

let socket hub ~path ~query =
  let mine, theirs = Lwt_unix.socketpair ~cloexec:true PF_UNIX SOCK_STREAM 0 in
  let input = Lwt_io.of_fd ~mode:Lwt_io.input mine in
  let served =
    Lwt.finalize
      (fun () ->
        Lwt.catch
          (fun () ->
            let* socket = Collab.Socket.accept ~key:"k" (Lwt_io.of_fd ~mode:Lwt_io.input theirs) (Lwt_io.of_fd ~mode:Lwt_io.output theirs) in
            (Option.get (Pty.route hub ~path ~query)) socket)
          (function Unix.Unix_error _ | Lwt_io.Channel_closed _ -> Lwt.return_unit | other -> Lwt.reraise other))
      (fun () -> Lwt_unix.close theirs)
  in
  let rec greeted () = Lwt.bind (Lwt_io.read_line input) (function "" -> Lwt.return_unit | _ -> greeted ()) in
  Lwt.map (fun () -> { fd = mine; input; served }) (greeted ())

let rec written fd text at =
  if at >= String.length text then Lwt.return_unit
  else Lwt.bind (Lwt_unix.write_string fd text at (String.length text - at)) (fun some -> written fd text (at + some))

let sent browser opcode payload =
  let length = String.length payload in
  let head = Buffer.create 16 in
  Buffer.add_uint8 head (0x80 lor opcode);
  if length < 126 then Buffer.add_uint8 head (0x80 lor length)
  else (
    Buffer.add_uint8 head (0x80 lor 127);
    Buffer.add_int64_be head (Int64.of_int length));
  Buffer.add_string head "\000\000\000\000";
  written browser.fd (Buffer.contents head ^ payload) 0

let typed browser text = sent browser 0x2 text
let asked browser text = sent browser 0x1 text

let heard browser =
  let bytes count = Lwt_io.read ~count browser.input in
  let exactly count =
    let buffer = Bytes.create count in
    Lwt.map (fun () -> Bytes.to_string buffer) (Lwt_io.read_into_exactly browser.input buffer 0 count)
  in
  let* first = bytes 1 in
  if first = "" then Lwt.return Ended
  else
    let* short = exactly 1 in
    let* length =
      match Char.code short.[0] with
      | 126 -> Lwt.map (fun text -> String.get_uint16_be text 0) (exactly 2)
      | 127 -> Lwt.map (fun text -> Int64.to_int (String.get_int64_be text 0)) (exactly 8)
      | short -> Lwt.return short
    in
    let+ payload = exactly length in
    match Char.code first.[0] land 0x0f with
    | 0x2 -> Output payload
    | 0x1 -> (
        match (Derived.parsed Wire.attached_of_json payload, Derived.parsed Wire.exited_of_json payload, Derived.parsed Wire.refused_of_json payload) with
        | Ok { attached }, _, _ -> Attached attached.id
        | _, Ok { exited }, _ -> Exited exited.code
        | _, _, Ok { refused } -> Refused refused.code
        | Error _, Error _, Error _ -> Test.fail_reportf "the browser was told %s" payload)
    | _ -> Ended

let within what work = Lwt.pick [ work (); Lwt.bind (Lwt_unix.sleep 10.) (fun () -> Test.fail_reportf "%s: it takes over 10 s" what) ]

let hearing browser until =
  let rec go output rest =
    if Option.fold ~none:false ~some:(fun suffix -> String.ends_with ~suffix (Buffer.contents output)) until then Lwt.return (Buffer.contents output, List.rev rest)
    else
      Lwt.bind (heard browser) (function
        | Output text ->
            Buffer.add_string output text;
            go output rest
        | Ended -> Lwt.return (Buffer.contents output, List.rev rest)
        | (Attached _ | Exited _ | Refused _) as other -> go output (other :: rest))
  in
  go (Buffer.create 256) []

let left browser = Lwt.bind (Lwt_unix.close browser.fd) (fun () -> within "leaving" (fun () -> browser.served))

let going browser =
  Lwt_unix.shutdown browser.fd SHUTDOWN_SEND;
  let* _, told = within "going" (fun () -> hearing browser None) in
  Lwt.map (fun () -> told) (left browser)

let opened hub = socket hub ~path:"/pty/new" ~query:[ ("cols", "80"); ("rows", "24") ]

let attached browser =
  Lwt.bind (heard browser) (function Attached id -> Lwt.return id | Refused code -> Test.fail_reportf "refused: %s" code | Output _ | Exited _ | Ended -> Test.fail_report "it was not attached first")

let sessions hub =
  Lwt.map
    (function
      | Ok answer -> Result.fold ~ok:(fun ({ sessions } : Wire.sessions) -> sessions) ~error:(fun _ -> Test.fail_report "the list has another shape") (Derived.read Wire.sessions_of_json answer)
      | Error error -> Test.fail_reportf "no list: %s" (Integration.Hub.said error))
    (Integration.Hub.call hub ~integration:"terminal" ~tool:"pty_list" (`Assoc []))

let eventually what holds =
  let rec go tries =
    Lwt.bind (holds ()) (function
      | Ok () -> Lwt.return_unit
      | Error why when tries = 0 -> Test.fail_reportf "%s: %s" what why
      | Error _ -> Lwt.bind (Lwt_unix.sleep 0.02) (fun () -> go (tries - 1)))
  in
  go 250

let running hub =
  Lwt.map
    (List.filter_map (fun (session : Wire.session) -> match session.state with Live | Ending -> Some session.id | Ended -> None))
    (sessions hub)

let closed hub id =
  let* browser = socket hub ~path:("/pty/" ^ id) ~query:[] in
  let* _ = attached browser in
  let* () = asked browser {|{"close":{}}|} in
  let* _ = within "closing" (fun () -> hearing browser None) in
  left browser

let gone pid = match Unix.kill pid 0 with () -> Error (Printf.sprintf "process %d is left" pid) | exception Unix.Unix_error _ -> Ok ()

(** One step of a person with a few terminals; a number picks the session. *)
type step =
  | Open
  | Say of int * string * int  (** A line to echo, typed in frames of so many bytes. *)
  | Resize of int * int * int
  | Leave of int  (** The browser goes away and the session stays. *)
  | Join of int  (** Another browser comes to it. *)
  | Finish of int * int  (** The program ends by itself with a code. *)
  | Close of int  (** The person ends the session. *)

let shown = function
  | Open -> "open"
  | Say (at, text, cut) -> Printf.sprintf "say %d %S by %d" at text cut
  | Resize (at, cols, rows) -> Printf.sprintf "resize %d %dx%d" at cols rows
  | Leave at -> Printf.sprintf "leave %d" at
  | Join at -> Printf.sprintf "join %d" at
  | Finish (at, code) -> Printf.sprintf "finish %d with %d" at code
  | Close at -> Printf.sprintf "close %d" at

(** A session as the model knows it: all it has shown, and the browser that watches. *)
type known = { id : string; pid : int; mutable said : string; mutable watcher : browser option }

let words = Gen.(string_size ~gen:(oneof [ char_range 'a' 'z'; char_range '0' '9' ]) (oneof [ int_range 1 12; int_range 500 3_000 ]))

let step =
  let at = Gen.int_range 0 3 in
  Gen.(
    oneof_weighted
      [
        (3, pure Open);
        (5, map3 (fun at text cut -> Say (at, text, cut)) at words (oneof_list [ 1; 7; 1_000; 100_000 ]));
        (2, map3 (fun at cols rows -> Resize (at, cols, rows)) at (int_range 20 200) (int_range 5 60));
        (2, map (fun at -> Leave at) at);
        (3, map (fun at -> Join at) at);
        (1, map2 (fun at code -> Finish (at, code)) at (int_range 0 125));
        (1, map (fun at -> Close at) at);
      ])

let noted = function
  | Attached id -> "attached " ^ id
  | Output text -> Printf.sprintf "output %S" text
  | Exited code -> Printf.sprintf "exited %d" code
  | Refused code -> "refused " ^ code
  | Ended -> "ended"

let said browser text =
  let+ output, told = within "hearing" (fun () -> hearing browser (Some text)) in
  if not (String.equal output text && told = []) then
    Test.fail_reportf "heard %S (%d bytes) and %s for %S (%d bytes)" output (String.length output) (Print.list noted told) text (String.length text)

let cut text size =
  let size = max size ((String.length text / 40) + 1) in
  List.init ((String.length text + size - 1) / size) (fun at -> String.sub text (at * size) (min size (String.length text - (at * size))))

let walked hub steps =
  let live = ref [] in
  let nth at = match !live with [] -> None | some -> Some (List.nth some (at mod List.length some)) in
  let joined known =
    let* browser = socket hub ~path:("/pty/" ^ known.id) ~query:[] in
    let* id = attached browser in
    if id <> known.id then Test.fail_reportf "joined %s for %s" id known.id;
    known.watcher <- Some browser;
    said browser known.said
  in
  let watching known =
    match known.watcher with
    | Some browser -> Lwt.return browser
    | None -> Lwt.map (fun () -> Option.get known.watcher) (joined known)
  in
  let away known =
    let watcher = known.watcher in
    known.watcher <- None;
    Option.fold ~none:Lwt.return_unit ~some:left watcher
  in
  let order known browser line cut_by answer =
    let* () = Lwt_list.iter_s (typed browser) (cut (line ^ "\n") cut_by) in
    known.said <- known.said ^ answer;
    said browser answer
  in
  let over known = live := List.filter (fun other -> other != known) !live in
  let ended known browser fits =
    over known;
    let* output, told = within "the end" (fun () -> hearing browser None) in
    if output <> "" then Test.fail_reportf "after all was said came %S" output;
    if not (fits told) then Test.fail_report "its end was not told once";
    let* () = left browser in
    eventually "after its end" (fun () -> Lwt.return (gone known.pid))
  in
  let take = function
    | Open ->
        let* browser = opened hub in
        let* id = attached browser in
        let* listed = sessions hub in
        let pid = (List.find (fun (session : Wire.session) -> session.id = id) listed).pid in
        let known = { id; pid; said = "ready\n"; watcher = Some browser } in
        live := !live @ [ known ];
        said browser known.said
    | Say (at, text, by) ->
        Option.fold ~none:Lwt.return_unit ~some:(fun known -> Lwt.bind (watching known) (fun browser -> order known browser ("echo " ^ text) by (text ^ "\n"))) (nth at)
    | Resize (at, cols, rows) ->
        Option.fold ~none:Lwt.return_unit
          ~some:(fun known ->
            let* browser = watching known in
            let* () = asked browser (Printf.sprintf {|{"resize":{"cols":%d,"rows":%d}}|} cols rows) in
            order known browser "size" 100 (Printf.sprintf "%d %d\n" rows cols))
          (nth at)
    | Leave at -> Option.fold ~none:Lwt.return_unit ~some:away (nth at)
    | Join at -> Option.fold ~none:Lwt.return_unit ~some:(fun known -> Lwt.bind (away known) (fun () -> joined known)) (nth at)
    | Finish (at, code) ->
        Option.fold ~none:Lwt.return_unit
          ~some:(fun known ->
            let* browser = watching known in
            let* () = typed browser (Printf.sprintf "end %d\n" code) in
            let* () = ended known browser (( = ) [ Exited code ]) in
            let* browser = socket hub ~path:("/pty/" ^ known.id) ~query:[] in
            let* output, told = within "joining an ended one" (fun () -> hearing browser None) in
            if not (output = known.said && told = [ Attached known.id; Exited code ]) then Test.fail_report "an ended session does not show all it said and its end";
            left browser)
          (nth at)
    | Close at ->
        Option.fold ~none:Lwt.return_unit
          ~some:(fun known ->
            let* browser = watching known in
            let* () = asked browser {|{"close":{}}|} in
            ended known browser (function [ Exited _ ] -> true | _ -> false))
          (nth at)
  in
  let* () = Lwt_list.iter_s take steps in
  Lwt_list.iter_s (fun known -> Lwt.bind (away known) (fun () -> take (Close 0))) !live

let descriptors () = Array.length (Sys.readdir "/dev/fd")

let () =
  Unix.putenv "TEAIDE_KEYCHAIN" "memory";
  Unix.putenv "TEAIDE_CONFIG" (Pbt.temp_dir "teaide-pbt-pty-config-");
  let folder = Pbt.temp_dir "teaide-pbt-pty-shell-" in
  let ran = Filename.concat folder "ran" in
  let shell = Filename.concat folder "shell" in
  Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_binary ] 0o755 shell (fun channel ->
      Printf.fprintf channel
        {|#!/bin/sh
echo $$ >> %s
stty raw -echo
echo ready
while read -r verb words; do
  case $verb in
    echo) printf '%%s\n' "$words" ;;
    keep) echo go; head -c "$words" > "%s/kept" ;;
    size) stty size ;;
    flood) head -c "$words" /dev/zero | tr '\0' x; exit 7 ;;
    end) exit "$words" ;;
  esac
done
|}
        (Filename.quote ran) folder);
  Unix.putenv "SHELL" shell;
  let runs () = match In_channel.with_open_bin ran In_channel.input_all with exception Sys_error _ -> [] | text -> List.filter_map int_of_string_opt (String.split_on_char '\n' text) in
  let _, unasked = hub Untrusted in
  let consent =
    Test.make ~name:"nothing runs from a folder the person has not allowed, whatever socket asks" ~count:(Pbt.count 20) ~print:Print.string
      Gen.(oneof [ pure "new"; map (Printf.sprintf "t%d") (int_range 0 20) ])
      (fun path ->
        let told =
          Lwt_main.run
            (let* browser = socket unasked ~path:("/pty/" ^ path) ~query:[] in
             let* _, told = within "refusing" (fun () -> hearing browser None) in
             Lwt.map (fun () -> told) (left browser))
        in
        (told = [ Refused "untrusted" ] || Test.fail_report "it was not refused as untrusted") && (runs () = [] || Test.fail_report "a shell ran"))
  in
  let _, hub = hub Trusted in
  let ready = lazy (Lwt_main.run (within "the hub" (fun () -> Integration.Hub.connected hub))) in
  let cleared work =
    let tidied () = Lwt.bind (running hub) (Lwt_list.iter_s (fun id -> Lwt.map ignore (Integration.Hub.call hub ~integration:"terminal" ~tool:"pty_close" (`Assoc [ ("id", `String id) ])))) in
    Lwt_main.run (Lwt.catch work (fun failure -> Lwt.bind (tidied ()) (fun () -> Lwt.reraise failure)))
  in
  Pbt.run
    [
      consent;
      Test.make ~name:"when the terminal's server starts again its sessions are over: nothing they ran is left, and joining one says it is unknown, whatever was opened since" ~count:2 ~print:Print.int
        Gen.(int_range 1 4)
        (fun count ->
          Lazy.force ready;
          cleared (fun () ->
              let* before =
                Lwt_list.map_s
                  (fun _ ->
                    let* browser = opened hub in
                    let* id = attached browser in
                    Lwt.map (fun () -> (id, browser)) (said browser "ready\n"))
                  (List.init count Fun.id)
              in
              let* pids = Lwt.map (List.map (fun (session : Wire.session) -> session.pid)) (sessions hub) in
              Integration.Hub.restarted hub [ "terminal" ];
              let* () = Lwt_list.iter_s (fun (_, browser) -> within "the server's end" (fun () -> Lwt.map ignore (hearing browser None))) before in
              let* () = Lwt_list.iter_s (fun (_, browser) -> left browser) before in
              let* () = Lwt_list.iter_s (fun pid -> eventually "after the server's end" (fun () -> Lwt.return (gone pid))) pids in
              let rec another tries =
                let* browser = opened hub in
                Lwt.bind (heard browser) (function
                  | Attached id -> Lwt.return (id, browser)
                  | (Refused _ | Ended | Output _ | Exited _) when tries > 0 -> Lwt.bind (left browser) (fun () -> Lwt.bind (Lwt_unix.sleep 0.02) (fun () -> another (tries - 1)))
                  | other -> Test.fail_reportf "after the server's end: %s" (noted other))
              in
              let* after, browser = another 250 in
              let* () =
                Lwt_list.iter_s
                  (fun (id, _) ->
                    let joined () =
                      let* browser = socket hub ~path:("/pty/" ^ id) ~query:[] in
                      let* told = within "joining" (fun () -> heard browser) in
                      Lwt.map (fun () -> [ told ]) (left browser)
                    in
                    eventually "joining after the server's end" (fun () ->
                        Lwt.map (function [ Refused "unknown_session" ] -> Ok () | told -> Error (Print.list noted told)) (joined ())))
                  before
              in
              let* () = left browser in
              closed hub after);
          true);
      Test.make ~name:"however sessions are opened, typed into, resized, left, joined and ended, each shows all it said once and leaves nothing"
        ~count:(Pbt.count 25) ~print:Print.(list shown)
        Gen.(list_size (int_range 1 14) step)
        (fun steps ->
          Lazy.force ready;
          let before = descriptors () in
          cleared (fun () -> walked hub steps);
          Lwt_main.run
            (eventually "the core's own" (fun () ->
                 let after = descriptors () in
                 Lwt.return (if after <= before then Ok () else Error (Printf.sprintf "%d descriptors, then %d" before after))));
          (Lwt_main.run (running hub) = [] || Test.fail_report "a session is left"));
      Test.make ~name:"a browser that goes before it is told its session leaves none behind" ~count:(Pbt.count 40) ~print:Print.float
        Gen.(oneof_list [ 0.; 0.0005; 0.001; 0.002; 0.004; 0.008 ])
        (fun late ->
          Lazy.force ready;
          cleared (fun () ->
             let* browser = opened hub in
             let* () = Lwt_unix.sleep late in
             let* told = going browser in
             let* () = Option.fold ~none:Lwt.return_unit ~some:(closed hub) (List.find_map (function Attached id -> Some id | Output _ | Exited _ | Refused _ | Ended -> None) told) in
             eventually "nobody was told of it" (fun () -> Lwt.map (function [] -> Ok () | id :: _ -> Error ("session " ^ id ^ " is left")) (running hub)));
          true);
      Test.make ~name:"what was typed last reaches the program though the browser goes at once" ~count:(Pbt.count 30) ~print:Print.(pair int int)
        Gen.(pair (oneof [ int_range 1 20_000; int_range 100_000 400_000 ]) (int_range 0 20))
        (fun (length, echoes) ->
          Lazy.force ready;
          let kept = Filename.concat folder "kept" in
          let text = String.make length 'k' in
          if Sys.file_exists kept then Sys.remove kept;
          cleared (fun () ->
             let* browser = opened hub in
             let* id = attached browser in
             let* () = said browser "ready\n" in
             let* () = Lwt_list.iter_s (fun at -> typed browser (Printf.sprintf "echo %s\n" (String.make 900 (Char.chr (97 + at))))) (List.init echoes Fun.id) in
             let* () = typed browser (Printf.sprintf "keep %d\n" length) in
             let* _ = within "going on" (fun () -> hearing browser (Some "go\n")) in
             let* () = typed browser text in
             let* () = left browser in
             let* () =
               eventually "the last words" (fun () ->
                   Lwt.return
                     (match In_channel.with_open_bin kept In_channel.input_all with
                     | exception Sys_error _ -> Error "they never came"
                     | came when String.equal came text -> Ok ()
                     | came -> Error (Printf.sprintf "%d bytes of %d came" (String.length came) length)))
             in
             closed hub id);
          true);
      Test.make ~name:"a program's last output and its end are told though the person types on" ~count:(Pbt.count 30) ~print:Print.int
        Gen.(int_range 1 900_000)
        (fun length ->
          Lazy.force ready;
          cleared (fun () ->
             let* browser = opened hub in
             let* _ = attached browser in
             let* () = said browser "ready\n" in
             let* () = typed browser (Printf.sprintf "flood %d\n" length) in
             let rec types () = Lwt.bind (typed browser (String.make 500 'x')) (fun () -> Lwt.bind (Lwt.pause ()) types) in
             let typing = Lwt.catch types (function Unix.Unix_error _ -> Lwt.return_unit | other -> Lwt.reraise other) in
             let* output, told = within "the end" (fun () -> hearing browser None) in
             Lwt.cancel typing;
             let+ () = left browser in
             (told = [ Exited 7 ] || Test.fail_report "its end was not told once")
             && (String.equal output (String.make length 'x') || Test.fail_reportf "%d bytes of %d" (String.length output) length)));
    ]
