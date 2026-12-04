type link = { seq : int; digest : string }

let digest text = Digestif.SHA256.(to_hex (digest_string text))
let link journal seq = Option.map (fun line -> { seq; digest = digest line }) (Journal.line journal seq)

let record ~change links =
  List.fold_left (fun previous link -> digest (previous ^ "\n" ^ string_of_int link.seq ^ "\n" ^ link.digest)) (digest ("teaide-evidence/1 record " ^ change)) links

let pack ~header chains = List.fold_left (fun previous chain -> digest (previous ^ "\n" ^ chain)) (digest ("teaide-evidence/1 pack\n" ^ header)) chains
