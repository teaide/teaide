module Todo exposing (main)

import Live
import Widget exposing (Widget)


type alias Model =
    { draft : String, tasks : List String }


type Msg
    = Typed String
    | Added


main =
    Live.program
        { init = ( { draft = "", tasks = [] }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Typed text ->
            ( { model | draft = text }, Cmd.none )

        Added ->
            case String.trim model.draft of
                "" ->
                    ( model, Cmd.none )

                task ->
                    ( { draft = "", tasks = model.tasks ++ [ task ] }, Cmd.none )


view : Model -> Widget Msg
view model =
    Widget.screen "Todo"
        (Widget.page
            { title = "Todo"
            , subtitle = "A form of one field"
            , actions = []
            , body =
                Widget.column
                    [ Widget.form [ Widget.textInput "New task" "What needs doing?" Typed ] "Add task" Added
                    , Widget.text ("tasks: " ++ String.join " | " model.tasks)
                    ]
            }
        )
