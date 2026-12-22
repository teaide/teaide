module Media exposing (Media, Problem(..), image, load, sound, video)

{-| Sounds, pictures and videos from the network, played and shown inside the widget.

    update msg model =
        case msg of
            Open url ->
                ( model, Live.attempt Opened (Media.load url) )

            Opened (Ok media) ->
                ( { model | media = Just media }, Cmd.none )

`Media.load url` asks the person about the URL's host, as `Fetch.get` does, and one yes for a host covers both. Call it
from a control. Then `Media.sound label media` draws a player, `Media.image label media` a picture and
`Media.video label media` a video; the label says what it is. A sound or a video loaded from a press starts playing
for whoever pressed, in their own browser. The host streams it to the person's screen, and the widget never reads its
bytes. An app also needs `"media": "acts"` in app.json's rights.modules and the hosts in its
`rights.network`.

-}

import Agent exposing (Task)
import Widget exposing (Widget)


{-| Something at a URL the person let this widget load, only ever made by `load`.
-}
type Media
    = Media String


{-| Why it was not loaded.
-}
type Problem
    = Declined
    | NotGranted
    | Failed String


load : String -> Task Problem Media
load url =
    let
        problem said =
            case said of
                "declined" ->
                    Declined

                "not_granted" ->
                    NotGranted

                _ ->
                    if String.startsWith "the manifest does not grant" said then
                        NotGranted

                    else
                        Failed said
    in
    Elm.Kernel.Agent.call "media.load" url
        |> Agent.mapErr problem
        |> Agent.map Media


sound : String -> Media -> Widget msg
sound label (Media address) =
    Widget.sound { address = address, label = label }


image : String -> Media -> Widget msg
image label (Media address) =
    Widget.photo { address = address, label = label }


video : String -> Media -> Widget msg
video label (Media address) =
    Widget.film { address = address, label = label }
