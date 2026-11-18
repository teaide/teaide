(** How one written file fared in the host. *)
type outcome = Runs | Breaks of string | Silent

let ask log ~project ~reply wish =
  let notice text = reply (Protocol.Notice { text }) in
  let system =
    String.concat "\n"
      [
        "Ты пишешь виджеты для TeaIDE на Dartea — подмножестве Elm, которое интерпретирует ядро.";
        "Ответь ровно одним блоком ```elm с модулем целиком и больше ничем.";
        "Имя модуля — имя виджета: латиница, с большой буквы, не занятое (Bus, Widget, Live, Main, Agent и модули интеграций).";
        "Рисуй только конструкторами модуля Widget. Данные бери из Bus и модулей интеграций ниже; ничего не выдумывай.";
        "";
        (match In_channel.with_open_bin (List.fold_left Filename.concat project [ ".teaide"; "brief.md" ]) In_channel.input_all with
        | exception Sys_error _ -> "(справка ещё не готова)"
        | text -> text);
      ]
  in
  let code answer =
    let lines = String.split_on_char '\n' answer in
    let rec inside acc = function
      | [] -> List.rev acc
      | line :: _ when String.starts_with ~prefix:"```" (String.trim line) -> List.rev acc
      | line :: rest -> inside (line :: acc) rest
    in
    let rec opening = function
      | [] -> None
      | line :: rest when String.starts_with ~prefix:"```" (String.trim line) -> Some (String.concat "\n" (inside [] rest))
      | _ :: rest -> opening rest
    in
    Option.value ~default:answer (opening lines)
  in
  let named source =
    List.find_map
      (fun line ->
        match String.split_on_char ' ' (String.trim line) with
        | "module" :: name :: _ when String.length name > 0 && Char.uppercase_ascii name.[0] = name.[0] -> Some name
        | _ -> None)
      (String.split_on_char '\n' source)
  in
  let settled name seen =
    let rec watch seen =
      Lwt.bind (Log.after log seen) (fun events ->
          let mine =
            List.find_map
              (fun (event : Protocol.event) ->
                match event.body with
                | Widget_failed { widget = Widget_id widget; report } when widget = name -> Some (Breaks report)
                | Widget_tree { widget = Widget_id widget; _ } when widget = name -> Some Runs
                | _ -> None)
              events
          in
          Option.fold ~none:(watch (Log.last log)) ~some:Lwt.return mine)
    in
    Lwt.pick [ watch seen; Lwt.map (fun () -> Silent) (Lwt_unix.sleep 30.) ]
  in
  let rec attempt model number prompt =
    Lwt.bind (Model.answer model ~system prompt) (function
      | Error (`Model reason) -> notice ("Модель не ответила: " ^ reason)
      | Ok answer -> (
          let source = code answer in
          match named source with
          | None when number < 3 ->
              attempt model (number + 1)
                (prompt ^ "\n\nТвой ответ:\n" ^ answer ^ "\n\nВ нём нет строки `module Имя exposing (main)`. Пришли модуль целиком.")
          | None -> notice "Модель трижды не прислала модуль. Виджет не создан."
          | Some name ->
              let seen = Log.last log in
              Out_channel.with_open_bin (List.fold_left Filename.concat project [ "widgets"; name ^ ".elm" ]) (fun channel ->
                  output_string channel source);
              Lwt.bind (settled name seen) (function
                | Runs -> notice (Printf.sprintf "Виджет %s готов (попытка %d)." name number)
                | Silent -> notice ("Виджет " ^ name ^ " записан, но ядро не ответило за 30 с.")
                | Breaks report when number < 3 ->
                    Lwt.bind (notice (Printf.sprintf "Виджет %s не собрался, модель исправляет (попытка %d)." name (number + 1))) (fun () ->
                        attempt model (number + 1)
                          (String.concat "\n\n"
                             [ prompt; "Твой код:\n```elm\n" ^ source ^ "\n```"; "Ядро ответило:\n" ^ report; "Исправь и пришли модуль целиком." ]))
                | Breaks _ -> notice ("Виджет " ^ name ^ " не собрался за три попытки; ошибка видна на холсте."))))
  in
  match Model.read ~project with
  | Error (`Model reason) -> notice ("Писать виджеты некому: " ^ reason)
  | Ok model ->
      Lwt.bind (notice ("Модель пишет виджет: " ^ Model.describe model)) (fun () -> attempt model 1 ("Просьба человека: " ^ wish))

let wish text =
  List.find_map
    (fun prefix -> if String.starts_with ~prefix text then Some (String.trim (String.sub text (String.length prefix) (String.length text - String.length prefix))) else None)
    [ "виджет:"; "Виджет:"; "виджет "; "Виджет " ]
