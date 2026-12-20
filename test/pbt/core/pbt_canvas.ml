open QCheck2

(** The [time] uniform a canvas gives: the shell's clock, or a fixed float. *)
type clock = Ticking | Fixed of float

(** Which vertex shader the canvas carries: one that compiles, or one with a statement left unfinished. *)
type shader = Sound | Broken

(** A [Canvas.gl] in a widget's view: its size, its triangles' corners, its uniforms and its shader. *)
type drawn = { width : int; height : int; corners : (float * float) list; clock : clock; tint : (float * float * float) option; shader : shader }

let drawn =
  Gen.(
    let quarter = map (fun k -> Float.of_int k /. 4.) (int_range (-8) 8) in
    map
      (fun ((width, height), corners, (clock, tint, shader)) -> { width; height; corners; clock; tint; shader })
      (triple
         (pair (int_range 1 2048) (int_range 1 2048))
         (bind (int_range 1 4) (fun triangles -> list_size (return (3 * triangles)) (pair quarter quarter)))
         (triple
            (oneof [ return Ticking; map (fun f -> Fixed f) quarter ])
            (option (triple quarter quarter quarter))
            (oneof_list_weighted [ (3, Sound); (1, Broken) ]))))

let print drawn =
  Printf.sprintf "%dx%d, %d corners, %s, %s, %s" drawn.width drawn.height (List.length drawn.corners)
    (match drawn.clock with Ticking -> "time ticking" | Fixed f -> Printf.sprintf "time %g" f)
    (Option.fold ~none:"no tint" ~some:(fun (r, g, b) -> Printf.sprintf "tint %g %g %g" r g b) drawn.tint)
    (match drawn.shader with Sound -> "sound shader" | Broken -> "broken shader")

let vertex = function
  | Sound -> "attribute vec2 position;\nvoid main() { gl_Position = vec4(position, 0.0, 1.0); }"
  | Broken -> "attribute vec2 position\nvoid main() { gl_Position = vec4(position, 0.0, 1.0); }"

let fragment drawn =
  String.concat "\n"
    ([ "precision mediump float;"; "uniform float time;" ]
    @ Option.fold ~none:[] ~some:(fun _ -> [ "uniform vec3 tint;" ]) drawn.tint
    @ [ Printf.sprintf "void main() { gl_FragColor = vec4(%s, fract(time)); }" (Option.fold ~none:"vec3(1.0, 0.5, 0.25)" ~some:(fun _ -> "tint") drawn.tint) ])

let source drawn =
  let elm text = "\"" ^ String.concat "\\n" (String.split_on_char '\n' text) ^ "\"" in
  let number f = Printf.sprintf "%g" f in
  String.concat "\n"
    [
      "module Shader exposing (main)";
      "";
      "import Canvas";
      "import Live";
      "import Widget";
      "";
      "";
      "main =";
      "    Live.program";
      "        { init = ( (), Cmd.none )";
      "        , update = \\_ model -> ( model, Cmd.none )";
      "        , view =";
      "            \\_ ->";
      "                Widget.column";
      "                    [ Widget.heading \"Shader\"";
      "                    , Widget.drawing";
      "                        (Canvas.gl";
      Printf.sprintf "                            { width = %d" drawn.width;
      Printf.sprintf "                            , height = %d" drawn.height;
      "                            , vertex = " ^ elm (vertex drawn.shader);
      "                            , fragment = " ^ elm (fragment drawn);
      "                            , meshes = [ { mode = Canvas.Triangles, attributes = [ { name = \"position\", size = 2, data = [ "
      ^ String.concat ", " (List.concat_map (fun (x, y) -> [ number x; number y ]) drawn.corners)
      ^ " ] } ] } ]";
      "                            , uniforms = [ "
      ^ String.concat ", "
          ((match drawn.clock with Ticking -> "( \"time\", Canvas.Time )" | Fixed f -> Printf.sprintf "( \"time\", Canvas.Float %s )" (number f))
          :: Option.fold ~none:[] ~some:(fun (r, g, b) -> [ Printf.sprintf "( \"tint\", Canvas.Vec3 %s %s %s )" (number r) (number g) (number b) ]) drawn.tint)
      ^ " ]";
      "                            }";
      "                        )";
      "                    ]";
      "        , subscriptions = \\_ -> Sub.none";
      "        }";
      "";
    ]

let () =
  Pbt.run
    [
      Test.make
        ~name:
          "a Canvas.gl in a widget's view reaches the display channel as teagent's canvas, unchanged; a shader that does not \
           compile makes the view a misshaped failure with Dartea's own report"
        ~count:(Pbt.count 20) ~print drawn
        (fun drawn ->
          let main = { Value.module_name = "Shader"; name = "main" } in
          let modules =
            Result.get_ok
              (Lang.compile_modules (Lang.Calls.plugging [] Lang.Calls.pure)
                 [ ("Action", Widgets.Library.action); ("Bus", Widgets.Library.bus); ("Widget", Widgets.Library.widget); ("Shader", source drawn) ]
                 ~entries:[ main ])
          in
          let live, _ = Result.get_ok (Live.started (Interp.load ~budget:(Each 5_000_000) modules) main) in
          let view = Result.get_ok (Live.drawn live) in
          match (drawn.shader, Widgets.Host.displayed view) with
          | Broken, Error (Misshaped { report }) -> Error report = Result.map ignore (Dartea.Glsl.parse ~file:"vertex" (vertex Broken))
          | Broken, (Ok _ | Error _) | Sound, Error _ -> false
          | Sound, Ok tree -> (
              let display = Display.create () and received = ref [] in
              let session =
                Display.attach display
                  ~send:(fun reply ->
                    received := reply :: !received;
                    Lwt.return_unit)
                  ()
              in
              Display.seen session (Widget_id "Shader") Shown;
              ignore (Display.publish display (Widget_id "Shader") tree);
              match !received with
              | [ Display_frame { edits = `List [ `Assoc [ ("path", `List []); ("set", `List [ `String "Stack"; _; `List [ _; `List [ `String "Drawing"; node ] ] ]) ] ]; _ } ] -> (
                  match Canvas.of_json node with
                  | Error _ -> false
                  | Ok canvas -> (
                      Yojson.Safe.equal (Canvas.to_json canvas) node
                      && canvas.width = drawn.width && canvas.height = drawn.height && canvas.pointer = None
                      &&
                      match canvas.picture with
                      | Gl { vertex = shown; fragment = coloured; meshes = [ { mode = Triangles; vertices; attributes = [ { name = "position"; size = 2; data } ] } ]; uniforms } ->
                          shown = vertex Sound && coloured = fragment drawn
                          && vertices = List.length drawn.corners
                          && Array.to_list data = List.concat_map (fun (x, y) -> [ x; y ]) drawn.corners
                          && uniforms
                             = (("time", match drawn.clock with Ticking -> Canvas.Time | Fixed f -> Float f)
                               :: Option.fold ~none:[] ~some:(fun (r, g, b) -> [ ("tint", Canvas.Vec3 (r, g, b)) ]) drawn.tint)
                      | Gl _ | Drawn _ -> false))
              | _ -> false));
    ]
