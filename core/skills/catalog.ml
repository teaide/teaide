type roots = { built_in : string; person : string; org : string; project : string }

let roots ~built_in ~config ~project =
  {
    built_in;
    person = Filename.concat config "skills";
    org = List.fold_left Filename.concat config [ "org"; "skills" ];
    project = List.fold_left Filename.concat project [ ".teaide"; "skills" ];
  }

type rejected = { source : Skill.Source.t; folder : string; error : Skill.error }
type t = { skills : Skill.t list; hidden : Skill.t list; rejected : rejected list }

let discover roots =
  let found =
    List.concat_map
      (fun (source, root) ->
        match Sys.readdir root with
        | exception Sys_error _ -> []
        | names ->
            Array.sort compare names;
            List.filter_map
              (fun name ->
                let folder = Filename.concat root name in
                match (String.starts_with ~prefix:"." name, Sys.is_directory folder) with
                | exception Sys_error _ -> None
                | true, _ | _, false -> None
                | false, true -> Some (Result.map_error (fun (`Skill error) -> { source; folder; error }) (Skill.read source folder)))
              (Array.to_list names))
      [ (Skill.Source.Built_in, roots.built_in); (Person, roots.person); (Org, roots.org); (Project, roots.project) ]
  in
  let read = List.filter_map Result.to_option found in
  let wins (skill : Skill.t) =
    not (List.exists (fun (other : Skill.t) -> Skill.name other = Skill.name skill && Skill.Source.rank other.source > Skill.Source.rank skill.source) read)
  in
  {
    skills = List.sort (fun a b -> compare (Skill.name a) (Skill.name b)) (List.filter wins read);
    hidden = List.filter (fun skill -> not (wins skill)) read;
    rejected = List.filter_map (function Ok _ -> None | Error rejected -> Some rejected) found;
  }

let skills t = t.skills
let hidden t = t.hidden
let rejected t = t.rejected
let find t name = List.find_opt (fun skill -> Skill.name skill = name) t.skills

let applying ~touching t =
  List.filter
    (fun (skill : Skill.t) ->
      List.exists (fun glob -> List.exists (fun path -> Assist.Glob.test glob path = `Match) touching) skill.manifest.globs)
    t.skills

let prompt t =
  let quoted text = String.concat "&quot;" (String.split_on_char '"' (String.concat "&amp;" (String.split_on_char '&' text))) in
  match t.skills with
  | [] -> ""
  | skills ->
      String.concat "\n"
        (("<skills>"
         :: "Skills are guidance written for agents: a SKILL.md and reference files, text only. Read a skill before work \
             it describes with `Agents.skill { name = \"...\" }` and a file it names with `Agents.skillFile { name = \"...\", \
             path = \"reference/....md\" }`."
         :: List.map
              (fun (skill : Skill.t) ->
                Printf.sprintf "<skill name=\"%s\" source=\"%s\" description=\"%s\"/>" (Skill.name skill)
                  (Skill.Source.to_string skill.source) (quoted skill.manifest.description))
              skills)
        @ [ "</skills>" ])

let inlined ~cap skills =
  let _, parts =
    List.fold_left
      (fun (room, parts) (skill : Skill.t) ->
        let text, _ = Assist.Clip.cut ~room (String.trim skill.body) in
        match text with
        | "" -> (room, parts)
        | text ->
            ( room - String.length text,
              parts @ [ Printf.sprintf "<skill name=\"%s\" source=\"%s\">\n%s\n</skill>" (Skill.name skill) (Skill.Source.to_string skill.source) text ] ))
      (cap, []) skills
  in
  String.concat "\n" parts
