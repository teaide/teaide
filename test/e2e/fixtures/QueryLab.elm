module QueryLab exposing (main)

import Live
import Widget


type alias Model =
    { generator : String, dialect : String, sql : String }


type Msg
    = Generated String
    | Dialected String
    | Written String


main =
    Live.program
        { init = ( { generator = "caml", dialect = "mysql", sql = "" }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update msg model =
    case msg of
        Generated generator ->
            ( { model | generator = generator }, Cmd.none )

        Dialected dialect ->
            ( { model | dialect = dialect }, Cmd.none )

        Written sql ->
            ( { model | sql = sql }, Cmd.none )


view model =
    Widget.column
        [ Widget.columns
            [ Widget.select "Generator" [ "caml", "cxx", "java", "xml" ] model.generator Generated
            , Widget.select "Dialect" [ "mysql", "postgresql", "sqlite", "tidb" ] model.dialect Dialected
            ]
        , Widget.textArea "SELECT id, title FROM posts WHERE author_id = @author" Written
        , Widget.text "No SQL yet: write a query and run it."
        , Widget.text "Signatures and generated code appear here after a run."
        ]
