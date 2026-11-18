module Search exposing (main)

import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Widget
import Workspace


type alias Hit =
    { path : String, line : Int, text : String }


{-| Where the last query stands.
-}
type Model
    = Idle
    | Searching String
    | Found String (List Hit)
    | Failed String String


type Msg
    = Asked String
    | Answered String (Result String Decode.Value)
    | Open Hit
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Idle, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Asked query ->
            case String.trim query of
                "" ->
                    ( Idle, Cmd.none )

                pattern ->
                    ( Searching pattern
                    , Live.attempt (Answered pattern)
                        (Workspace.grep (Encode.object [ ( "pattern", Encode.string pattern ) ]))
                    )

        Open hit ->
            ( model
            , Live.attempt Opened
                (Teaide.openFile (Encode.object [ ( "path", Encode.string hit.path ), ( "line", Encode.int hit.line ), ( "column", Encode.int 1 ) ]))
            )

        Opened _ ->
            ( model, Cmd.none )

        Answered pattern result ->
            let
                hits =
                    Decode.field "matches"
                        (Decode.list
                            (Decode.map3 Hit
                                (Decode.field "path" Decode.string)
                                (Decode.field "line" Decode.int)
                                (Decode.field "text" Decode.string)
                            )
                        )

                answered =
                    case result of
                        Ok value ->
                            case Decode.decodeValue hits value of
                                Ok found ->
                                    Found pattern found

                                Err error ->
                                    Failed pattern (Decode.errorToString error)

                        Err reason ->
                            Failed pattern reason
            in
            case model of
                Searching asked ->
                    if asked == pattern then
                        ( answered, Cmd.none )

                    else
                        ( model, Cmd.none )

                _ ->
                    ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        results =
            case model of
                Idle ->
                    Widget.muted "Type text to find it in the project files"

                Searching pattern ->
                    Widget.loading Widget.Active ("Searching for \"" ++ pattern ++ "\"")

                Found pattern [] ->
                    Widget.notification Widget.Info "Nothing found" ("\"" ++ pattern ++ "\" is not in any file")

                Found pattern hits ->
                    Widget.column
                        [ Widget.muted (String.fromInt (List.length hits) ++ " matches for \"" ++ pattern ++ "\"")
                        , Widget.structuredList [ "Where", "Text" ]
                            (List.map
                                (\hit -> [ Widget.link (hit.path ++ ":" ++ String.fromInt hit.line) (Open hit), Widget.code hit.text ])
                                hits
                            )
                        ]

                Failed pattern reason ->
                    Widget.notification Widget.Error ("Search for \"" ++ pattern ++ "\" failed") reason
    in
    Widget.panel "Search" [ Widget.search "Text in project files" Asked, results ]
