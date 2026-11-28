type revision = Stamped of int | Unstamped | Reviewing
type holder = Disk | Editor of int
type t = { version : int; text : Lsp_text.t; holder : holder }
type step = Kept of t | Opened of t | Changed of { before : Lsp_text.t; after : t }
type release = Closed | Untouched

let step held revision text =
  let holder =
    match revision with
    | Stamped stamp -> Editor stamp
    | Unstamped -> Disk
    | Reviewing -> Option.fold ~none:Disk ~some:(fun (held : t) -> held.holder) held
  in
  match (held, revision) with
  | Some ({ holder = Editor newest; _ } as held), Stamped given when given < newest -> Kept held
  | Some ({ holder = Editor _; _ } as held), Unstamped -> Kept held
  | Some held, (Stamped _ | Unstamped | Reviewing) when held.text.Lsp_text.text = text -> Kept { held with holder }
  | Some held, (Stamped _ | Unstamped | Reviewing) -> Changed { before = held.text; after = { version = held.version + 1; text = Lsp_text.of_string text; holder } }
  | None, (Stamped _ | Unstamped | Reviewing) -> Opened { version = 1; text = Lsp_text.of_string text; holder }

let held = function Kept t | Opened t | Changed { after = t; _ } -> t

let release held stamp =
  match held with
  | Some { holder = Editor written; _ } when written <= stamp -> Closed
  | Some { holder = Editor _ | Disk; _ } | None -> Untouched
