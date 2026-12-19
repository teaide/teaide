let variable name = Expr.Variable (Lower.known name)
let value qualifier name = Expr.Value (Module_name.known qualifier, Lower.known name)
let constructor ?qualifier name = Expr.Constructor { qualifier = Option.map Module_name.known qualifier; name = Upper.known name }
let apply f arguments = match arguments with [] -> f | first :: rest -> Expr.Apply (f, first, rest)
let named ?qualifier name arguments = Type.Named { qualifier = Option.map Module_name.known qualifier; name = Upper.known name; arguments }
let arrows arguments result = List.fold_right (fun argument result -> Type.Function (argument, result)) arguments result
let bound name = Pattern.Variable (Lower.known name)

let exposed_value name = Exposing.Value (Lower.known name)
let exposed_type name = Exposing.Type (Upper.known name)
let exposed_open name = Exposing.Type_open (Upper.known name)
let import ?alias ?exposing name = { Import.name = Module_name.known name; alias = Option.map Upper.known alias; exposing }
let matching ?qualifier name arguments = Pattern.Constructor { qualifier = Option.map Module_name.known qualifier; name = Upper.known name; arguments }
