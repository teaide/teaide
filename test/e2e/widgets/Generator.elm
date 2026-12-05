module Generator exposing (main)

import Action
import Live
import Widget


type alias Model =
    { gen : String, dialect : String, sql : String }


type Msg
    = RunNow
    | PickedGen String
    | PickedDialect String
    | Typed String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { gen = "caml", dialect = "mysql", sql = "" }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        RunNow ->
            ( model, Cmd.none )

        PickedGen gen ->
            ( { model | gen = gen }, Cmd.none )

        PickedDialect dialect ->
            ( { model | dialect = dialect }, Cmd.none )

        Typed sql ->
            ( { model | sql = sql }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        input =
            Widget.column
                [ Widget.heading "Query"
                , Widget.textArea "Write a query below, then run the generator" Typed
                ]

        result =
            Widget.emptyState Widget.NoData "No SQL yet" "Write a query below and run the generator to see its code." []
    in
    Widget.column
        [ Widget.paneBar [ Widget.iconButton Widget.PlayIcon "Run generator" (Action.Tell RunNow) ]
        , Widget.toolbar
            [ Widget.select "Generator" [ "caml", "cxx", "java", "xml" ] model.gen PickedGen
            , Widget.select "Dialect" [ "mysql", "postgresql", "sqlite", "tidb" ] model.dialect PickedDialect
            ]
        , Widget.columns [ input, result ]
        ]
