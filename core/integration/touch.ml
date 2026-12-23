type t =
  | Nothing
  | Project
  | Contents of string list
  | Names of string list
  | Tree of string list
  | Root of string list
  | Script of string
  | Ssh_aliases
  | Ssh_hosts
  | Host_place of string
  | Named of string list
  | Page of string
  | Sealed of { folder : string; line : string }

type asked = { question : string; reading : Protocol.private_reading; command : string option }
type answer = Allowed | Declined

let named arguments =
  let rec strings = function
    | `String text -> [ text ]
    | `Assoc fields -> List.concat_map (fun (_, value) -> strings value) fields
    | `List values | `Tuple values -> List.concat_map strings values
    | `Variant (_, value) -> Option.fold ~none:[] ~some:strings value
    | `Null | `Bool _ | `Int _ | `Intlit _ | `Float _ -> []
  in
  Named (strings arguments)

let asked ground touch =
  let reason read = String.capitalize_ascii (Shell_reach.told read) ^ "." in
  let held reading = match Shell_reach.exposure ground reading with Shareable -> None | Private read -> Some read in
  let first verb placed paths =
    List.find_map
      (fun path ->
        Option.map
          (fun read -> { question = "Let the agent " ^ verb ^ " " ^ path ^ " on this computer? " ^ reason read; reading = Protocol.Reading_opens; command = None })
          (placed path))
      paths
  in
  match touch with
  | Nothing | Project | Ssh_aliases -> None
  | Ssh_hosts ->
      Some
        {
          question = "Let the agent read where the hosts in ~/.ssh/config lead: their users, addresses, ports and key files?";
          reading = Protocol.Reading_opens;
          command = None;
        }
  | Host_place host ->
      Some
        {
          question = "Let the agent list the folders on " ^ host ^ " and read which Claude account is signed in there?";
          reading = Protocol.Reading_opens;
          command = None;
        }
  | Contents paths -> first "read" (fun path -> held (Contents path)) paths
  | Names folders -> first "list" (fun folder -> held (Names folder)) folders
  | Tree folders -> first "search all of" (fun folder -> held (Tree folder)) folders
  | Root folders ->
      first "open as a project"
        (fun folder -> Option.bind (held (Tree folder)) (function Shell_reach.Personal _ -> None | (Secret _ | Around_secret _ | Environment | Unplaced _) as read -> Some read))
        folders
  | Named texts -> first "read" (fun text -> held (Mention text)) texts
  | Page address -> first "open" (fun path -> held (Contents path)) (Option.to_list (Capability.Origin.file address))
  | Sealed { folder; line } ->
      Option.map
        (fun read -> { question = "Run " ^ line ^ " on this computer? " ^ reason read; reading = Protocol.Reading_runs; command = Some line })
        (Option.bind (held (Contained { folder; script = line })) (function
           | Shell_reach.Environment -> None
           | (Secret _ | Around_secret _ | Personal _ | Unplaced _) as read -> Some read))
  | Script line -> (
      let question = "Run " ^ line ^ " on this computer?" in
      match Shell_reach.of_script line with
      | Changes _ -> Some { question; reading = Protocol.Reading_runs; command = Some line }
      | Reads -> Option.map (fun read -> { question = question ^ " " ^ reason read; reading = Protocol.Reading_runs; command = Some line }) (held (Script line)))
