module Ui.Running exposing (Extent(..), Shown, State(..), view, waiting)

{-| What the agent does now (board G): one block from the first second. Each command under way has the agent's own words for it, the command, how long it has run, the end of its output, and a way to end only it.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Events exposing (onClick)
import Steps
import Ui.Os


{-| How much of the output, or of a long command, is shown.
-}
type Extent
    = Brief
    | Whole


{-| Where the step is: the model is awaited, a command runs, it runs unseen by TeaIDE, the person ends it, it has done nothing for some seconds, or it ended and the agent has not gone on.
-}
type State msg
    = Awaited
    | Works { skip : msg }
    | Unseen
    | Ending
    | DoesNothing { seconds : Float, skip : msg }
    | Ended


{-| One step under way: its words, how long it has lasted, and for a command its line and its output, each with how much of it is shown.
-}
type alias Shown msg =
    { said : String
    , seconds : Maybe Float
    , state : State msg
    , command : Maybe { line : String, extent : Extent, onExtent : Extent -> msg }
    , output : Maybe { text : String, extent : Extent, onExtent : Extent -> msg }
    }


waiting : { step : String, seconds : Maybe Float } -> Shown msg
waiting { step, seconds } =
    { said = step, seconds = seconds, state = Awaited, command = Nothing, output = Nothing }


view : Shown msg -> List (Shown msg) -> Html msg
view first rest =
    let
        flipped extent =
            case extent of
                Brief ->
                    ( "false", Whole )

                Whole ->
                    ( "true", Brief )

        mark state =
            case state of
                DoesNothing _ ->
                    Html.span [ class "rc-mark rc-warn" ] [ Ui.Os.glyph "warning--alt--filled" ]

                Ended ->
                    Html.span [ class "rc-mark" ] [ Ui.Os.glyph "time" ]

                _ ->
                    Html.span [ class "ch-spin", attribute "aria-hidden" "true" ] []

        skipping words attributes =
            Html.button (class "hs-ghost rc-skip" :: attribute "type" "button" :: attribute "aria-label" "Skip this command" :: attributes) [ Html.text words ]

        press state =
            case state of
                Works { skip } ->
                    skipping "Skip" [ onClick skip ]

                DoesNothing { skip } ->
                    skipping "Skip" [ onClick skip ]

                Ending ->
                    skipping "Skipping…" [ attribute "aria-disabled" "true" ]

                _ ->
                    Html.span [ class "rc-skip" ] []

        about shown =
            case ( shown.state, shown.seconds ) of
                ( DoesNothing { seconds }, _ ) ->
                    [ Html.p [ class "rc-says" ] [ Html.text ("It stopped doing anything " ++ Steps.lasted seconds ++ " ago. It may be waiting for an answer it cannot get. You can skip it, and I go on without it.") ] ]

                ( Ended, Just seconds ) ->
                    [ Html.p [ class "rc-says" ] [ Html.text ("It ended after " ++ Steps.lasted seconds ++ ". The agent has not gone on yet.") ] ]

                _ ->
                    []

        ticking shown =
            let
                seconds =
                    Maybe.withDefault 0 shown.seconds
            in
            if seconds >= 2 then
                Html.time [ class "ch-lasted", attribute "role" "timer" ] [ Html.text (Steps.lasted seconds) ]

            else
                Html.span [] []

        toned line =
            let
                ending read =
                    if String.isEmpty read.word then
                        read

                    else
                        let
                            ( tone, place ) =
                                if String.startsWith "-" read.word then
                                    ( "option", read.place )

                                else
                                    case read.place of
                                        Program ->
                                            if String.contains "=" read.word then
                                                ( "word", Program )

                                            else
                                                ( "program", Argument )

                                        Argument ->
                                            ( "word", Argument )
                        in
                        { read | word = "", place = place, pieces = ( tone, read.word ) :: read.pieces }

                step letter read =
                    case read.quote of
                        Just { mark, text } ->
                            if letter == mark then
                                { read | quote = Nothing, pieces = ( "string", text ++ String.fromChar letter ) :: read.pieces }

                            else
                                { read | quote = Just { mark = mark, text = text ++ String.fromChar letter } }

                        Nothing ->
                            let
                                ended =
                                    ending read
                            in
                            if letter == '\'' || letter == '"' then
                                { ended | quote = Just { mark = letter, text = String.fromChar letter } }

                            else if letter == '|' || letter == ';' || letter == '&' then
                                { ended | place = Program, pieces = ( "part", String.fromChar letter ) :: ended.pieces }

                            else if letter == ' ' || letter == '\n' || letter == '\t' then
                                { ended | pieces = ( "word", String.fromChar letter ) :: ended.pieces }

                            else
                                { read | word = read.word ++ String.fromChar letter }

                over =
                    ending (String.foldl step { quote = Nothing, word = "", place = Program, pieces = [] } line)
            in
            List.reverse (Maybe.withDefault over.pieces (Maybe.map (\{ text } -> ( "string", text ) :: over.pieces) over.quote))

        written { line, extent, onExtent } =
            let
                ( expanded, next ) =
                    flipped extent
            in
            Html.button [ class "rc-code", attribute "type" "button", attribute "aria-expanded" expanded, attribute "title" "Show the whole command", onClick (onExtent next) ]
                [ Html.code [] (List.map (\( tone, text ) -> Html.span [ attribute "data-tone" tone ] [ Html.text text ]) (toned line)) ]

        spoken output =
            let
                rows =
                    String.lines (String.trimRight output.text)

                short =
                    3

                hidden =
                    List.length rows - short

                ( expanded, next ) =
                    flipped output.extent

                ( name, lines, words ) =
                    case output.extent of
                        Brief ->
                            ( "last", List.drop hidden rows, "Show all output" )

                        Whole ->
                            ( "all", rows, "Show the last lines" )
            in
            Html.div [ class "rc-out", attribute "role" "log", attribute "tabindex" "0", attribute "aria-label" "Its output", attribute "data-extent" name ]
                [ Html.div [] [ Html.text (String.join "\n" lines) ] ]
                :: (if hidden > 0 then
                        [ Html.button [ class "hs-ghost rc-all", attribute "type" "button", attribute "aria-expanded" expanded, onClick (output.onExtent next) ] [ Html.text words ] ]

                    else
                        []
                   )

        one shown =
            Html.section [ class "rc-one", attribute "aria-label" shown.said ]
                (Html.div [ class "rc-top" ]
                    ([ mark shown.state
                     , Html.strong
                        [ class
                            (case shown.state of
                                Awaited ->
                                    "rc-awaited"

                                _ ->
                                    "rc-said"
                            )
                        ]
                        [ Html.text shown.said ]
                     , ticking shown
                     , press shown.state
                     ]
                        ++ Maybe.withDefault [] (Maybe.map (List.singleton << written) shown.command)
                        ++ about shown
                    )
                    :: Maybe.withDefault [] (Maybe.map spoken shown.output)
                )
    in
    Html.section [ class "rc ch-live", attribute "data-steps" "doing", attribute "aria-label" "Running now" ]
        (Html.span [ class "rc-heard", attribute "role" "status" ] [ Html.text (String.join ", " (List.map .said (first :: rest))) ]
            :: List.map one (first :: rest)
        )


{-| Whether the next word of a shell line is a program or something given to it.
-}
type Place
    = Program
    | Argument
