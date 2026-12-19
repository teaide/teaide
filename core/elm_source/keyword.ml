type t = If | Then | Else | Case | Of | Let | In | Type | Alias | Module | Where | Import | Exposing | As | Port | Infix | Effect
[@@deriving string ~capitalize:"snake_case", enumerate, eq, show]
