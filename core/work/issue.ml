type link = { relation : Event.relation; direction : Event.direction; target : Event.target }
type comment = { author : Chat.Author.t; text : string; stamp : Chat.Stamp.t }

type t = {
  id : Chat.Ulid.t;
  title : string;
  body : string;
  status : Event.status;
  assignee : string option;
  labels : string list;
  links : link list;
  comments : comment list;
  origin : Event.origin option;
  created : Chat.Stamp.t;
  updated : Chat.Stamp.t;
}

let of_events events =
  match List.sort Event.compare events with
  | [] -> None
  | first :: _ as ordered ->
      Option.bind
        (List.find_map (fun (event : Event.t) -> match event.change with Created kind -> Some (kind, event.stamp) | _ -> None) ordered)
        (function
          | Board, _ -> None
          | Issue, created ->
              let start =
                {
                  id = first.subject;
                  title = "";
                  body = "";
                  status = { name = "To Do"; category = To_do };
                  assignee = None;
                  labels = [];
                  links = [];
                  comments = [];
                  origin = None;
                  created;
                  updated = created;
                }
              in
              Some
                (List.fold_left
                   (fun issue (event : Event.t) ->
                     let issue = { issue with updated = Chat.Stamp.later issue.updated event.stamp } in
                     match event.change with
                     | Created _ -> issue
                     | Set (Title title) -> { issue with title }
                     | Set (Body body) -> { issue with body }
                     | Set (Status status) -> { issue with status }
                     | Set (Assignee assignee) -> { issue with assignee }
                     | Set (Labels labels) -> { issue with labels }
                     | Set (Columns _ | Card _) -> issue
                     | Linked { relation; direction; target } ->
                         let link = { relation; direction; target } in
                         if List.mem link issue.links then issue else { issue with links = issue.links @ [ link ] }
                     | Commented text -> { issue with comments = issue.comments @ [ { author = event.author; text; stamp = event.stamp } ] }
                     | Imported origin -> { issue with origin = Some (Option.value issue.origin ~default:origin) })
                   start ordered))

let handle issue =
  Option.fold issue.origin
    ~none:
      (let text = Chat.Ulid.to_string issue.id in
       "#" ^ String.sub text 20 6)
    ~some:(fun (origin : Event.origin) -> origin.key)
