open Jsonkit.Primitives

type destination = Named of string | Folder of Scope.place
type work = New_work [@name "new"] | Same_work [@name "same"] [@@deriving json, jsonschema] [@@compact_variants]
type base = Default_branch | From of Ownership.Branch.t
type branch_name = After_chat | Called of Ownership.Branch.t
type worktree = { base : base; name : branch_name }
type call_for = Person [@name "person"] | Agent [@name "agent"] [@@deriving json, jsonschema] [@@compact_variants]
type groom = { called_for : call_for; partner : string option }

type step = Todo of Derived.Words.t [@name "todo"] | Doing of Derived.Words.t [@name "doing"] | Done of Derived.Words.t [@name "done"]
[@@deriving json, jsonschema]

type comment = { path : string; line : Protocol.pull_line; text : string }
type suggestion = { answer : Protocol.review_answer; words : string; comments : comment list }

type helper = { called : string; task : string; on : string option }

type t =
  | Find of { name : string; under : Scope.place option }
  | Listing of Scope.place
  | Preview of Scope.place
  | Changes of Scope.place
  | Run of string
  | Open of Scope.place
  | Clone of { url : string; into : Scope.place }
  | Ask of string
  | Move of destination
  | Work of work
  | Worktree of worktree
  | Unworktree of string
  | Groom of groom
  | Plan of step list
  | Show
  | Pull of Pull_link.t
  | Suggest of suggestion
  | Switch of Derived.Words.t
  | Help of helper * helper list

type unfit =
  | Outside of string
  | Not_a_folder of string
  | Not_a_name of string
  | Not_a_branch of string
  | Not_a_pull of string
  | No_helper
  | Crowd of { most : int }

type error = Not_a_lookup of string | Malformed of string | Unfit of unfit

type finding = {
  name : Derived.Words.t; [@description "The project's name, or a glob such as sql*."]
  under : string option;
      [@option]
      [@description "A folder to look under, a few levels deep; ~ is the home folder. The projects TeaIDE knows, then the home folder, when left out."]
}
[@@deriving json, jsonschema]

type entering = { path : string option [@option] [@description "A folder; ~ is the home folder. The home folder when left out."] } [@@deriving json, jsonschema]
type looking = { path : Derived.Words.t [@description "A folder; ~ is the home folder."] } [@@deriving json, jsonschema]
type running = { line : Derived.Words.t [@description "The command line."] } [@@deriving json, jsonschema]
type asking = { question : Derived.Words.t [@description "The question, in the person's language."] } [@@deriving json, jsonschema]
type opening = { path : Derived.Words.t [@description "The folder; ~ is the home folder."] } [@@deriving json, jsonschema]

type moving = {
  project : Derived.Words.t;
      [@description "A project TeaIDE lists, by its name; a worktree of one, by its folder's or branch's name; or a folder, ~ being the home folder. A folder, a worktree's too, goes as it is, with no search first; find the project first only when you know neither."]
}
[@@deriving json, jsonschema]

type starting = {
  work : work option;
      [@option]
      [@description
        "\"new\" (the default) starts new work; \"same\" goes on with this chat's last work and its files, such as changing a widget it made."]
}
[@@deriving json, jsonschema]

type branching = {
  base : string option;
      [@option] [@description "The branch the worktree starts from, such as origin/master; the project's default branch when left out."]
  name : string option; [@option] [@description "The new branch and worktree's name; named after the chat when left out."]
}
[@@deriving json, jsonschema]

type removing = { path : Derived.Words.t [@description "The worktree's folder, as git worktree list shows it; ~ is the home folder."] }
[@@deriving json, jsonschema]

let groom_tool = "groom_task"
let plan_tool = "plan"
let diff_tool = "show_diff"
let pull_tool = "open_pull_request"
let review_tool = "suggest_review"
let model_tool = "use_model"
let helpers_tool = "use_helpers"
let of_the_chat =
  [ "move_chat"; "start_work"; "chat_worktree"; "remove_worktree"; "ask_person"; groom_tool; plan_tool; diff_tool; pull_tool; review_tool; model_tool; helpers_tool ]

type helping = {
  name : Derived.Words.t; [@description "What this helper does, in a few words in the person's language: they see it on the screen as the helper's name."]
  task : Derived.Words.t;
      [@description
        "The whole task as you would give it to someone who has read nothing of this chat: what to do, where, what you know already, and what to answer with."]
  model : string option;
      [@option]
      [@description "The model it runs on: its name or code, in Latin letters, with its version when the person gave one. The model you are when left out."]
}
[@@deriving json, jsonschema]

type crewing = { helpers : helping list [@description "The helpers to start now; they work at the same time, each on its own task."] } [@@deriving json, jsonschema]

type switching = { model : Derived.Words.t [@description "The model: its name or code, in Latin letters, with its version when the person gave one."] }
[@@deriving json, jsonschema]

type pulling = { pull : Derived.Words.t [@description "The pull request's link, or its number in this project's own repository."] }
[@@deriving json, jsonschema]

type side = Before [@name "before"] | After [@name "after"] [@@deriving json, jsonschema] [@@compact_variants]
type answer = Only_comment [@name "comment"] | Approve [@name "approve"] | Ask_for_changes [@name "ask_for_changes"] [@@deriving json, jsonschema] [@@compact_variants]

type commenting = {
  path : Derived.Words.t; [@description "The file, from the top of the repository."]
  line : Derived.Number.t; [@description "The line's number in the file."]
  side : side option;
      [@option] [@description "\"after\" (the default) counts lines of the file as the pull request leaves it; \"before\" is for a line it takes out."]
  text : Derived.Words.t; [@description "What to say about that line: short, plain, and what to do about it."]
}
[@@deriving json, jsonschema]

type suggesting = {
  answer : answer; [@description "What you would answer; the person decides."]
  words : string option; [@option] [@description "A few words for the whole review, as the person would write them to the author."]
  comments : commenting list; [@description "Comments on lines the pull request changes, or up to three lines from a change. Only what matters."]
}
[@@deriving json, jsonschema]

type grooming = {
  called_for : call_for; [@description "\"person\" when their message asks for it, \"agent\" when it is your own idea."]
  partner : string option; [@option] [@description "The model to think with, as the person named it; TeaIDE picks when left out."]
}
[@@deriving json, jsonschema]

type planning = {
  steps : step list;
      [@description
        "The whole plan, in order, as it stands now: each step is \"todo\", \"doing\" or \"done\" with what it does in a few words, in the person's language, such as [\"doing\", \"Read the parser\"]. Keep the same words on every call."]
}
[@@deriving json, jsonschema]

type cloning = { url : Derived.Words.t [@description "The repository: an https or ssh URL."] } [@@deriving json, jsonschema]

type placing = {
  folder : Derived.Words.t; [@description "The project's folder on that machine."]
  host : string option; [@option] [@description "A connected host's id or name; this machine when left out."]
}
[@@deriving json, jsonschema]

type asked =
  | Finding of finding
  | Entering of entering
  | Previewing of looking
  | Counting of looking
  | Running of running
  | Asking of asking
  | Opening of opening
  | Moving of moving
  | Starting of starting
  | Branching of branching
  | Removing of removing
  | Cloning of cloning
  | Grooming of grooming
  | Planning of planning
  | Showing
  | Pulling of pulling
  | Suggesting of suggesting
  | Switching of switching
  | Crewing of crewing

type reach = Discovery | Scoped

let reach = function Finding _ | Entering _ | Previewing _ | Counting _ | Opening _ -> Discovery | _ -> Scoped

let touches : asked -> Integration.Touch.t = function
  | Finding { under; _ } -> Names (Option.to_list under)
  | Entering { path } -> Names (Option.to_list path)
  | Previewing { path } | Counting { path } -> Names [ Derived.Words.said path ]
  | Running { line } -> Script (Derived.Words.said line)
  | Opening { path } -> Root [ Derived.Words.said path ]
  | Moving { project } -> Root [ Derived.Words.said project ]
  | Removing _ -> Project
  | Asking _ | Starting _ | Branching _ | Cloning _ | Grooming _ | Planning _ | Showing | Pulling _ | Suggesting _ | Switching _ | Crewing _ -> Nothing

let offers : asked Integration.Offer.t list =
  [
    Offer
      {
        name = "find_project";
        about =
          "Finds git repositories and TeaIDE projects whose folder name, or the repository name of their origin remote, matches a name or a glob in any case: among the projects TeaIDE knows, or under one folder. Answers each one's path, branch and remote, and where it looked.";
        access = Reads;
        arguments = { schema = finding_jsonschema; of_json = finding_of_json };
        call = (fun asked -> Finding asked);
      };
    Offer
      {
        name = "folders";
        about =
          "The folders inside one: each one's name, path and whether it is a git repository or a TeaIDE project already.";
        access = Reads;
        arguments = { schema = entering_jsonschema; of_json = entering_of_json };
        call = (fun asked -> Entering asked);
      };
    Offer
      {
        name = "folder_preview";
        about =
          "One folder in detail: its git state (branch, changed files, last commit), its languages, how many files and bytes it holds, its chats in TeaIDE and its README's first lines.";
        access = Reads;
        arguments = { schema = looking_jsonschema; of_json = looking_of_json };
        call = (fun asked -> Previewing asked);
      };
    Offer
      {
        name = "folder_changes";
        about = "How many files are changed in each git repository directly inside a folder.";
        access = Reads;
        arguments = { schema = looking_jsonschema; of_json = looking_of_json };
        call = (fun asked -> Counting asked);
      };
    Offer
      {
        name = "command";
        about =
          "Runs one shell command line on this computer from the home folder, for at most 20 seconds, and answers its exit code and output. A line that may change anything, or that reads keys, sign-ins, the environment or files of the home folder outside the person's projects and git checkouts, runs only after the person allows it.";
        access = Changes;
        arguments = { schema = running_jsonschema; of_json = running_of_json };
        call = (fun asked -> Running asked);
      };
    Offer
      {
        name = "ask_person";
        about =
          "Asks the person a question in this chat and answers with what they write back, for what only they know, such as where a project is. Only an agent's call asks.";
        access = Reads;
        arguments = { schema = asking_jsonschema; of_json = asking_of_json };
        call = (fun asked -> Asking asked);
      };
    Offer
      {
        name = "open_project";
        about =
          "Opens a folder on this computer as a project in this window: its chats join the list.";
        access = Changes;
        arguments = { schema = opening_jsonschema; of_json = opening_of_json };
        call = (fun asked -> Opening asked);
      };
    Offer
      {
        name = "move_chat";
        about =
          "Moves the chat you work for into a project, when the person's request is about that project's files: the chat is listed there from now on, and the request goes on in that project's checkout in a turn of its own. Use it once, before you work on the files; do nothing more after it. A general question needs no project: answer it and do not move the chat.";
        access = Changes;
        arguments = { schema = moving_jsonschema; of_json = moving_of_json };
        call = (fun asked -> Moving asked);
      };
    Offer
      {
        name = "start_work";
        about =
          "Starts work on the person's request in this chat: agents plan it, change files, run commands, and find, open or clone projects. Use it when the request needs more than reading and answering, and only then; a question, or text to write, needs no work. The work goes on in a turn of its own: after this call, end your turn with one short sentence.";
        access = Changes;
        arguments = { schema = starting_jsonschema; of_json = starting_of_json };
        call = (fun asked -> Starting asked);
      };
    Offer
      {
        name = "chat_worktree";
        about =
          "Moves the chat you work for into a new worktree of its project, made from base (a branch; origin/<branch> fetches it \
           first; the project's default branch when left out), named after the chat when name is left out. Use it when the person \
           asks for a fresh worktree or branch to work in; then the request goes on there.";
        access = Changes;
        arguments = { schema = branching_jsonschema; of_json = branching_of_json };
        call = (fun asked -> Branching asked);
      };
    Offer
      {
        name = "remove_worktree";
        about =
          "Removes a worktree of the project the chat you work for is in, when the person asks for it: git worktree remove, with \
           the person's own git, outside your sandbox. Your shell cannot do this: it runs in a copy, and what it changes outside \
           the project's files is thrown away. The main folder, TeaIDE's own worktrees for running work, a worktree another chat \
           is in, and one with uncommitted changes stay; the answer says why. When this chat is in the worktree, the chat moves \
           to the main folder first. Its branch stays. Find the worktrees with git worktree list.";
        access = Changes;
        arguments = { schema = removing_jsonschema; of_json = removing_of_json };
        call = (fun asked -> Removing asked);
      };
    Offer
      {
        name = "clone_project";
        about =
          "Clones a git repository with the person's own git and credentials into a new folder of their projects folder, named after the repository (with -2, -3… when it is taken), then opens it as a project in this window. TeaIDE asks the person before it clones.";
        access = Changes;
        arguments = { schema = cloning_jsonschema; of_json = cloning_of_json };
        call = (fun asked -> Cloning asked);
      };
    Offer
      {
        name = groom_tool;
        about =
          "Has a second model think the person's request through with you before any code changes: both read the code apart, settle what they can, ask the person what only they can decide, and write the task down. Call it when the person asks for it in any words. As your own idea offer it at most once in a chat, before the first change, and only when the request reaches across several parts of the project or hides a choice that is the person's: they then see a button for it and one to start now. What is small or clear, just do.";
        access = Changes;
        arguments = { schema = grooming_jsonschema; of_json = grooming_of_json };
        call = (fun asked -> Grooming asked);
      };
    Offer
      {
        name = plan_tool;
        about =
          "Shows the person your plan for this message as a list of steps in the chat, and keeps it current. Call it when the message takes three or more steps, before the first one, and again each time a step begins or is done, with every step of the plan. TeaIDE times the steps. A step is done only when what it says has happened: one that failed or could not run, such as a build that did not go through, stays todo to the end, and your reply says why. Bring the plan up to date before your final reply. A question, or one small step, needs no plan.";
        access = Reads;
        arguments = { schema = planning_jsonschema; of_json = planning_of_json };
        call = (fun asked -> Planning asked);
      };
    Offer
      {
        name = diff_tool;
        about =
          "Shows the person the chat's changes as a diff they can open beside the chat: what its agents changed, and what else is not \
           committed in the folder the chat works in. Call it when the person asks to see the diff or the changes, or asks where the \
           work stands. Then say in a sentence or two what the changes are, without repeating the diff in words.";
        access = Reads;
        arguments = Derived.nothing;
        call = (fun () -> Showing);
      };
    Offer
      {
        name = pull_tool;
        about =
          "Opens a pull request of this project's repository for review: fetches it with the person's own git and gh, puts its code in a worktree \
           of its own, moves the chat you work for there, and shows the person its changes. Their branch and files stay untouched. Call it when \
           the person asks to review, read or try a pull request; again when its author has pushed more. Then read the changes there against the \
           commit it answers with, run what is worth running, and end with suggest_review.";
        access = Changes;
        arguments = { schema = pulling_jsonschema; of_json = pulling_of_json };
        call = (fun asked -> Pulling asked);
      };
    Offer
      {
        name = review_tool;
        about =
          "Puts your comments into the person's review of the pull request this chat has open, each on its line. Nothing goes to GitHub: the person \
           reads them, changes or removes them, adds their own, and sends the review. Never send it yourself in any other way. Call it once when \
           you have read the changes, and again only to add what is new. Then say in two or three sentences what the pull request does and what \
           to fix, without repeating the comments.";
        access = Changes;
        arguments = { schema = suggesting_jsonschema; of_json = suggesting_of_json };
        call = (fun asked -> Suggesting asked);
      };
    Offer
      {
        name = model_tool;
        about =
          "Puts this chat itself on another model, of any provider the person set up, and back again. Call it only when the person asks for the chat to \
           change: \"switch to GPT\", \"go on with Opus here\". When they ask for a piece of work to be done by another model, \"have Opus do the rebase\", \
           the chat stays as it is and you call use_helpers. Call it first, before any other work; the same request then goes on in a turn of its own \
           on that model, with everything said so far. After it, do nothing more: end your turn with one short sentence. The person picks the model, so \
           never call it on your own idea. When the name fits none or several, the answer lists the models there are.";
        access = Changes;
        arguments = { schema = switching_jsonschema; of_json = switching_of_json };
        call = (fun asked -> Switching asked);
      };
    Offer
      {
        name = helpers_tool;
        about =
          "Starts one or more helpers in this chat and answers with the final answer of each once all have ended. A helper is an agent of its own, on this chat's model or \
           on any other the person set up, that does one task in the chat's folder with the same tools and the same questions to the person as you. Call it \
           when the person asks for a piece of work to be done by a model they name, or for a helper, a subagent or a second opinion, and when parts of a \
           task are independent and worth doing at the same time: give those in one call. The person sees each helper work and can stop any. Name another \
           model only when the person did. What a helper changes is in the project at once, so never give two the same files to change. A helper knows \
           only its task, not this chat. When it ends, check its answer and tell the person the outcome in your own words. When a model's name fits none \
           or several, nothing starts and the answer lists the models there are.";
        access = Changes;
        arguments = { schema = crewing_jsonschema; of_json = crewing_of_json };
        call = (fun asked -> Crewing asked);
      };
  ]

let placing = { Derived.schema = placing_jsonschema; of_json = placing_of_json }

let clone_folder ~projects url =
  let trimmed = List.fold_left (fun url suffix -> Option.value ~default:url (Filename.chop_suffix_opt ~suffix url)) (String.trim url) [ "/"; ".git"; "/" ] in
  let last = List.nth_opt (List.rev (String.split_on_char '/' (String.map (function ':' -> '/' | c -> c) trimmed))) 0 in
  Filename.concat projects (match Option.value ~default:"" last with "" | "." | ".." -> "project" | name -> name)

let resolved scope ~projects asked =
  let placed words = Option.to_result ~none:(Outside words) (Scope.place scope words) in
  let folder words =
    Result.bind (placed words) (fun place ->
        match Sys.is_directory (Scope.path place) with
        | true -> Ok place
        | false | (exception Sys_error _) -> Error (Not_a_folder words))
  in
  match asked with
  | Finding { name; under } -> (
      let name = Derived.Words.said name in
      match (String.contains name '/', Derived.Words.spoken under) with
      | true, _ -> Error (Not_a_name name)
      | false, None -> Ok (Find { name; under = None })
      | false, Some under -> Result.map (fun under -> Find { name; under = Some under }) (folder under))
  | Entering { path } -> Result.map (fun place -> Listing place) (placed (Option.value ~default:"~" (Derived.Words.spoken path)))
  | Previewing { path } -> Result.map (fun place -> Preview place) (folder (Derived.Words.said path))
  | Counting { path } -> Result.map (fun place -> Changes place) (folder (Derived.Words.said path))
  | Running { line } -> Ok (Run (Derived.Words.said line))
  | Asking { question } -> Ok (Ask (Derived.Words.said question))
  | Moving { project } -> (
      let project = Derived.Words.said project in
      match Filename.is_relative project && not (String.starts_with ~prefix:"~" project) with
      | false -> Result.map (fun place -> Move (Folder place)) (folder project)
      | true -> Ok (Move (Named project)))
  | Starting { work } -> Ok (Work (Option.value ~default:New_work work))
  | Branching { base; name } ->
      let parsed words ~none ~some =
        Option.fold ~none:(Ok none)
          ~some:(fun words -> Result.map some (Result.map_error (fun (`Branch name) -> Not_a_branch name) (Ownership.Branch.of_string words)))
          (Derived.Words.spoken words)
      in
      Result.bind
        (parsed base ~none:Default_branch ~some:(fun branch -> From branch))
        (fun base -> Result.map (fun name -> Worktree { base; name }) (parsed name ~none:After_chat ~some:(fun branch -> Called branch)))
  | Removing { path } ->
      let path = Derived.Words.said path in
      Ok
        (Unworktree
           (match String.starts_with ~prefix:"~" path with
           | true -> Option.value ~default:"/" (Sys.getenv_opt "HOME") ^ String.sub path 1 (String.length path - 1)
           | false -> path))
  | Grooming { called_for; partner } -> Ok (Groom { called_for; partner = Derived.Words.spoken partner })
  | Planning { steps } -> Ok (Plan steps)
  | Showing -> Ok Show
  | Switching { model } -> Ok (Switch model)
  | Crewing { helpers } -> (
      let most = 8 in
      let read ({ name; task; model } : helping) = { called = Derived.Words.said name; task = Derived.Words.said task; on = Derived.Words.spoken model } in
      match helpers with
      | [] -> Error No_helper
      | _ :: _ when List.compare_length_with helpers most > 0 -> Error (Crowd { most })
      | first :: rest -> Ok (Help (read first, List.map read rest)))
  | Pulling { pull } -> Result.map (fun link -> Pull link) (Result.map_error (fun (`Pull_link said) -> Not_a_pull said) (Pull_link.of_string (Derived.Words.said pull)))
  | Suggesting { answer; words; comments } ->
      Ok
        (Suggest
           {
             answer = (match answer with Only_comment -> Review_comment | Approve -> Review_approve | Ask_for_changes -> Review_changes);
             words = Option.value ~default:"" (Derived.Words.spoken words);
             comments =
               List.map
                 (fun ({ path; line; side; text } : commenting) ->
                   let line = Derived.Number.value ~default:0 (Some line) in
                   {
                     path = Derived.Words.said path;
                     line = (match side with Some Before -> Protocol.Old_line { line } | Some After | None -> New_line { line });
                     text = Derived.Words.said text;
                   })
                 comments;
           })
  | Opening { path } -> Result.map (fun place -> Open place) (folder (Derived.Words.said path))
  | Cloning { url } ->
      let url = Derived.Words.said url in
      let reached =
        match scope with
        | Scope.Person _ -> Ok url
        | Scratch _ ->
            let local = match String.starts_with ~prefix:"file://" url with true -> String.sub url 7 (String.length url - 7) | false -> url in
            Result.map (fun _ -> url) (placed local)
      in
      Result.bind reached (fun url -> Result.map (fun into -> Clone { url; into }) (placed (clone_folder ~projects url)))

let read scope ~projects ~tool arguments =
  let looked asked = Result.map_error (fun unfit -> Unfit unfit) (resolved scope ~projects asked) in
  match tool with
  | "open" ->
      Result.bind
        (Result.map_error (fun (`Arguments why) -> Malformed ("open: " ^ why)) (Derived.given placing arguments))
        (fun { folder; host } ->
          Option.fold ~none:(looked (Opening { path = folder })) ~some:(fun _ -> Error (Not_a_lookup "open")) (Derived.Words.spoken host))
  | tool ->
      Result.bind
        (Result.map_error
           (function `Offer (Integration.Offer.Unoffered tool) -> Not_a_lookup tool | `Offer (Malformed why) -> Malformed why)
           (Integration.Offer.read offers ~tool arguments))
        looked

let projects () =
  Option.value
    ~default:(Filename.concat (Option.value ~default:"/" (Sys.getenv_opt "HOME")) "Work")
    (Option.bind (Sys.getenv_opt "TEAIDE_PROJECTS") (function "" -> None | folder -> Some folder))
