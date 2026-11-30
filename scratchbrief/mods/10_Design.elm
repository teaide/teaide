module Design exposing (search, searchFeed, screenshot, screenshotFeed, zoom, zoomFeed, diff, diffFeed, review, reviewFeed, critique, critiqueFeed)

{-| Design (TeaIDE): the integration's calls over MCP.
-}

import Agent exposing (Task)
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| Searches the design data of the ui-ux-pro-max skill (styles, palettes, font pairings, UX guidelines, charts, product types, stack guidelines), best match first.

Only reads.
Arguments (Encode.object):
    domain : string - style, palette, typography, ux, chart, product or stack.
    query : string (optional) - Two to five words of one intent, such as dense developer tool dark.
    stack : string (optional) - With domain stack: react, nextjs, vue, svelte, html-tailwind, shadcn, flutter, swiftui and others.
    limit : integer (optional) - How many results, 5 when left out, at most 50.
    row : integer (optional) - One row by its number instead of a query.
-}
search : Encode.Value -> Task String Decode.Value
search arguments =
    Elm.Kernel.Agent.call "design.search" arguments


{-| Live data of search: it arrives again whenever it changes.
-}
searchFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
searchFeed arguments toMsg =
    Live.listen ("mcp:design/search?" ++ Encode.encode 0 arguments) toMsg


{-| Draws a page, a file or a widget in a headless browser at up to four viewports and keeps each as a shot the review shows; answers each shot's id and the marker that shows it to a model.

Only reads.
Arguments (Encode.object):
    url : string (optional) - A page served on this machine: http://localhost:3000/settings, http://127.0.0.1:5173/.
    file : string (optional) - A file of your tree drawn as a page, such as design/status.html; its other files load beside it.
    widget : string (optional) - A widget TeaIDE runs, by its module name, such as Deploys.
    label : string (optional) - What this shot is, such as before or after.
    viewports : string (optional) - Comma-separated WIDTHxHEIGHT, such as 1440x900,390x844; 1440x900 when left out.
-}
screenshot : Encode.Value -> Task String Decode.Value
screenshot arguments =
    Elm.Kernel.Agent.call "design.screenshot" arguments


{-| Live data of screenshot: it arrives again whenever it changes.
-}
screenshotFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
screenshotFeed arguments toMsg =
    Live.listen ("mcp:design/screenshot?" ++ Encode.encode 0 arguments) toMsg


{-| Draws a page, a file or a widget at one viewport and shoots one element (a CSS selector) or one region of it at twice the pixels, at most about 1000 px on the long edge, with each critique finding drawn as a numbered box measured in the page; answers the findings with the same numbers and their boxes.

Only reads.
Arguments (Encode.object):
    url : string (optional) - A page served on this machine: http://localhost:3000/settings, http://127.0.0.1:5173/.
    file : string (optional) - A file of your tree drawn as a page, such as design/status.html; its other files load beside it.
    widget : string (optional) - A widget TeaIDE runs, by its module name, such as Deploys.
    label : string (optional) - What this shot is, such as before or after.
    element : string (optional) - A CSS selector, such as .w-table or #composer; the first visible match, with 16 px around it.
    region : string (optional) - x,y,width,height in CSS pixels of the page, instead of element.
    viewport : string (optional) - WIDTHxHEIGHT, 1440x900 when left out.
-}
zoom : Encode.Value -> Task String Decode.Value
zoom arguments =
    Elm.Kernel.Agent.call "design.zoom" arguments


{-| Live data of zoom: it arrives again whenever it changes.
-}
zoomFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
zoomFeed arguments toMsg =
    Live.listen ("mcp:design/zoom?" ++ Encode.encode 0 arguments) toMsg


{-| Compares two shots: the pixels that changed (pixelmatch's algorithm), the regions they make, a shot of them marked and shots of the largest regions before and after side by side, and what changed in each element's box and computed styles.

Only reads.
Arguments (Encode.object):
    before : string - The shot before, such as sh41-1440x900.
    after : string - The shot after.
    label : string (optional) - What this comparison is.
-}
diff : Encode.Value -> Task String Decode.Value
diff arguments =
    Elm.Kernel.Agent.call "design.diff" arguments


{-| Live data of diff: it arrives again whenever it changes.
-}
diffFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
diffFeed arguments toMsg =
    Live.listen ("mcp:design/diff?" ++ Encode.encode 0 arguments) toMsg


{-| A critic apart from you looks at a shot design.critique took: one question per measured finding ("no defect" is a fine answer), and what else it sees, each checked at its point with elementFromPoint and kept as verify when no measurement names it. With against, it also says which of the two shots is better, asked in both orders.

Only reads.
Arguments (Encode.object):
    shot : string - A shot design.critique took, such as sh41-1440x900.
    against : string (optional) - Another shot of the same thing, such as the one before a change.
    subject : string (optional) - What the shots show, such as the deploys page after the fix.
-}
review : Encode.Value -> Task String Decode.Value
review arguments =
    Elm.Kernel.Agent.call "design.review" arguments


{-| Live data of review: it arrives again whenever it changes.
-}
reviewFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
reviewFeed arguments toMsg =
    Live.listen ("mcp:design/review?" ++ Encode.encode 0 arguments) toMsg


{-| Draws a page, a file or a widget at one viewport and checks it: contrast, hierarchy, spacing and type against the scale (Carbon's, or DESIGN.md's tokens block), overflow and truncation, the states it shows, density and target sizes. Answers the findings and the shot.

Only reads.
Arguments (Encode.object):
    url : string (optional) - A page served on this machine: http://localhost:3000/settings, http://127.0.0.1:5173/.
    file : string (optional) - A file of your tree drawn as a page, such as design/status.html; its other files load beside it.
    widget : string (optional) - A widget TeaIDE runs, by its module name, such as Deploys.
    label : string (optional) - What this shot is, such as before or after.
    viewport : string (optional) - WIDTHxHEIGHT, 1440x900 when left out.
-}
critique : Encode.Value -> Task String Decode.Value
critique arguments =
    Elm.Kernel.Agent.call "design.critique" arguments


{-| Live data of critique: it arrives again whenever it changes.
-}
critiqueFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
critiqueFeed arguments toMsg =
    Live.listen ("mcp:design/critique?" ++ Encode.encode 0 arguments) toMsg
