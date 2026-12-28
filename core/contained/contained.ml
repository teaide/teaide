type ending = Exited of int | Stopped of int
type t = { output : string; printed : int; ending : ending; took : Duration.t; written : Tools.change list }

let workspace ~project = Os.workspace (Servers.granted ~project ~apis:[] ~untrusted:[])

let run ~project ~seconds command =
  let started = Unix.gettimeofday () in
  let program, arguments = Toolchain.wrapped ~root:project "/bin/sh" [ "-c"; command ] in
  Lwt.map
    (fun ((ran : Tools.ran), written, _) ->
      let took = Duration.between started (Unix.gettimeofday ()) in
      let stopped = Printf.sprintf "teagent: the command ran out of its %d seconds and was stopped" seconds in
      let rec holds at =
        at + String.length stopped <= String.length ran.out
        && (String.equal (String.sub ran.out at (String.length stopped)) stopped || holds (at + 1))
      in
      {
        output = Utf8.of_raw (Utf8.first (Utf8.Size.kib 200) ran.out);
        printed = String.length ran.out;
        ending = (match Duration.compare took (Duration.of_seconds (float_of_int seconds)) >= 0 && holds 0 with true -> Stopped seconds | false -> Exited ran.code);
        took;
        written;
      })
    (Tools.contained
       (Tools.limited { mounts = []; reads = Anywhere; net = []; seconds; apis = [] } (workspace ~project))
       [] (Filename.quote_command program arguments))
