(* Shared readings: whoever asks whenever, one reading of a key runs at a time, each asker gets one that began after
   they asked, a burst of askers costs at most two, and an asker who leaves takes no one's answer away. *)
open QCheck2

(** What a page does next. *)
type step = Ask | Ask_and_leave | Wait

let () =
  Pbt.run
    [
      Test.make ~name:"one reading at a time, never older than the ask, and a burst shares it" ~count:(Pbt.count 200)
        Gen.(list_size (int_range 1 40) (oneof_list [ Ask; Ask; Ask_and_leave; Wait ]))
        (fun steps ->
          let latest = Latest.create () and clock = ref 0 and running = ref 0 and most = ref 0 and readings = ref 0 in
          let reading () =
            incr clock;
            incr readings;
            incr running;
            most := max !most !running;
            let began = !clock in
            Lwt.bind (Lwt.pause ()) (fun () ->
                Lwt.bind (Lwt.pause ()) (fun () ->
                    decr running;
                    Lwt.return began))
          in
          let bursts = List.length (List.filter (( = ) Wait) steps) + 1 in
          let fresh = ref [] in
          let ask () =
            incr clock;
            let asked = !clock in
            (asked, Latest.read latest "here" reading)
          in
          let step = function
            | Wait -> Lwt.pause ()
            | Ask ->
                fresh := ask () :: !fresh;
                Lwt.return_unit
            | Ask_and_leave ->
                Lwt.cancel (snd (ask ()));
                Lwt.return_unit
          in
          Lwt_main.run
            (Lwt.bind (Lwt_list.iter_s step steps) (fun () ->
                 Lwt_list.for_all_s (fun (asked, answer) -> Lwt.map (fun began -> began > asked || Test.fail_report "an answer older than its ask") answer) !fresh))
          && (!most <= 1 || Test.fail_reportf "%d readings ran at once" !most)
          && (!readings <= bursts + 1 || Test.fail_reportf "%d readings for %d bursts" !readings bursts));
    ]
