type style
type root

external root : root = "documentElement" [@@mel.scope "document"]
external styled : root -> style = "getComputedStyle"
external value : style -> string -> string = "getPropertyValue" [@@mel.send]

(** One hue of Carbon's palette, by step. *)
type hue = {
  s20 : string; [@mel.as "20"]
  s30 : string; [@mel.as "30"]
  s40 : string; [@mel.as "40"]
  s50 : string; [@mel.as "50"]
  s60 : string; [@mel.as "60"]
  s70 : string; [@mel.as "70"]
  s80 : string; [@mel.as "80"]
  s100 : string; [@mel.as "100"]
}
[@@warning "-69"]

external red : hue = "red" [@@mel.module "@carbon/colors"]
external green : hue = "green" [@@mel.module "@carbon/colors"]
external yellow : hue = "yellow" [@@mel.module "@carbon/colors"]
external blue : hue = "blue" [@@mel.module "@carbon/colors"]
external magenta : hue = "magenta" [@@mel.module "@carbon/colors"]
external cyan : hue = "cyan" [@@mel.module "@carbon/colors"]
external gray : hue = "gray" [@@mel.module "@carbon/colors"]
external white : string = "white" [@@mel.module "@carbon/colors"]

type t = {
  background : string;
  foreground : string;
  cursor : string;
  cursorAccent : string;
  selectionBackground : string;
  selectionForeground : string;
  black : string;
  red : string;
  green : string;
  yellow : string;
  blue : string;
  magenta : string;
  cyan : string;
  white : string;
  brightBlack : string;
  brightRed : string;
  brightGreen : string;
  brightYellow : string;
  brightBlue : string;
  brightMagenta : string;
  brightCyan : string;
  brightWhite : string;
}
[@@warning "-69"]

let shown () =
  let token name = Js.String.trim (value (styled root) ("--cds-" ^ name)) in
  let dark =
      {
        background = token "background";
        foreground = token "text-primary";
        cursor = token "focus";
        cursorAccent = token "background";
        selectionBackground = token "highlight";
        selectionForeground = token "text-primary";
        black = gray.s80;
        red = red.s50;
        green = green.s40;
        yellow = yellow.s30;
        blue = blue.s40;
        magenta = magenta.s40;
        cyan = cyan.s40;
        white = gray.s20;
        brightBlack = gray.s60;
        brightRed = red.s40;
        brightGreen = green.s30;
        brightYellow = yellow.s20;
        brightBlue = blue.s30;
        brightMagenta = magenta.s30;
        brightCyan = cyan.s30;
        brightWhite = white;
      }
  in
  match Theme.shown () with
  | Dark -> dark
  | Light ->
      {
        dark with
        black = gray.s100;
        red = red.s60;
        green = green.s60;
        yellow = yellow.s60;
        blue = blue.s60;
        magenta = magenta.s60;
        cyan = cyan.s60;
        white = gray.s60;
        brightBlack = gray.s70;
        brightRed = red.s70;
        brightGreen = green.s70;
        brightYellow = yellow.s70;
        brightBlue = blue.s70;
        brightMagenta = magenta.s70;
        brightCyan = cyan.s70;
        brightWhite = gray.s80;
      }
