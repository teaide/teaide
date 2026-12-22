(** The calls under way, by the request that asked for each and by the thread that runs it: a pipe whose end is read once the client cancels the call. *)
type under_way = { request : Derived.Foreign.t; thread : int; heard : Unix.file_descr; told : Unix.file_descr }

let under_way = ref []
let lock = Mutex.create ()

let within request work =
  let heard, told = Unix.pipe () in
  List.iter Unix.set_close_on_exec [ heard; told ];
  let call = { request; thread = Thread.id (Thread.self ()); heard; told } in
  Mutex.protect lock (fun () -> under_way := call :: !under_way);
  Fun.protect work ~finally:(fun () ->
      Mutex.protect lock (fun () ->
          under_way := List.filter (fun other -> other != call) !under_way;
          List.iter Unix.close [ heard; told ]))

let cancelled request =
  Mutex.protect lock (fun () ->
      List.iter
        (fun call -> ignore (Unix.write_substring call.told "x" 0 1))
        (List.filter (fun call -> Yojson.Basic.equal (Derived.Foreign.to_json call.request) (Derived.Foreign.to_json request)) !under_way))

let heard () =
  let thread = Thread.id (Thread.self ()) in
  Mutex.protect lock (fun () -> List.find_map (fun call -> match call.thread = thread with true -> Some call.heard | false -> None) !under_way)
