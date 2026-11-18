module Search exposing (main)

import Json.Decode as Decode
import Json.Encode as Encode
import Live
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
                    Widget.muted "Введите текст, чтобы найти его в файлах проекта"

                Searching pattern ->
                    Widget.loading Widget.Active ("Ищу «" ++ pattern ++ "»")

                Found pattern [] ->
                    Widget.notification Widget.Info "Ничего не найдено" ("«" ++ pattern ++ "» нет ни в одном файле")

                Found pattern hits ->
                    Widget.column
                        [ Widget.muted (String.fromInt (List.length hits) ++ " совпадений для «" ++ pattern ++ "»")
                        , Widget.structuredList [ "Файл", "Строка", "Текст" ]
                            (List.map
                                (\hit -> [ Widget.text hit.path, Widget.muted (String.fromInt hit.line), Widget.code hit.text ])
                                hits
                            )
                        ]

                Failed pattern reason ->
                    Widget.notification Widget.Error ("Поиск «" ++ pattern ++ "» не удался") reason
    in
    Widget.panel "Поиск" [ Widget.search "Текст в файлах проекта" Asked, results ]
