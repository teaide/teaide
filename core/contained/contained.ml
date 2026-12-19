type ending = Exited of int | Stopped of int
type t = { output : string; printed : int; ending : ending; took : Duration.t; written : Tools.change list }

let workspace ~project = Os.workspace (Servers.granted ~project ~apis:[] ~untrusted:[])

let run ~project ~seconds command =
  let started = Unix.gettimeofday () in
  let program, arguments = Toolchain.wrapped ~root:project "/bin/sh" [ "-c"; command ] in
  Lwt.map
    (fun ((ran : Tools.ran), written, _) ->
      let kept = String.sub ran.out 0 (min (200 * 1024) (String.length ran.out)) in
      let text = Buffer.create (String.length kept) in
      let rec decode at =
        match at < String.length kept with
        | false -> ()
        | true ->
            let decoded = String.get_utf_8_uchar kept at in
            Buffer.add_utf_8_uchar text (Uchar.utf_decode_uchar decoded);
            decode (at + Uchar.utf_decode_length decoded)
      in
      decode 0;
      let took = Duration.between started (Unix.gettimeofday ()) in
      let stopped = Printf.sprintf "teagent: the command ran out of its %d seconds and was stopped" seconds in
      let rec holds at =
        at + String.length stopped <= String.length ran.out
        && (String.equal (String.sub ran.out at (String.length stopped)) stopped || holds (at + 1))
      in
      {
        output = Buffer.contents text;
        printed = String.length ran.out;
        ending = (match Duration.compare took (Duration.of_seconds (float_of_int seconds)) >= 0 && holds 0 with true -> Stopped seconds | false -> Exited ran.code);
        took;
        written;
      })
    (Tools.contained
       (Tools.limited { mounts = []; reads = Anywhere; net = []; seconds; apis = [] } (workspace ~project))
       [] (Filename.quote_command program arguments))
