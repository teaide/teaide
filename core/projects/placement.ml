type t = Here | There of string

let of_new ~general ~this (place : Protocol.new_chat_place) =
  let folder = match place with New_in_general -> general | New_in_project { folder } -> folder in
  match Project.of_folder ~general folder with
  | Ok project when Project.key project = Project.key this -> Here
  | Ok _ | Error (`Project _) -> There folder
