type t = string

let of_text =
  let secret =
    lazy
      (match In_channel.with_open_bin "/dev/urandom" (fun channel -> really_input_string channel 32) with
      | key -> key
      | exception (Sys_error _ | End_of_file) ->
          let state = Random.State.make_self_init () in
          String.init 32 (fun _ -> Char.chr (Random.State.int state 256)))
  in
  fun text -> Digestif.SHA256.(to_hex (hmac_string ~key:(Lazy.force secret) text))

let to_string signature = signature
let checked text ~key = if Eqaf.equal key (of_text text) then Some text else None
