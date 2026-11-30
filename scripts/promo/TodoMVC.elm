module TodoMVC exposing (main)

import Action exposing (Action(..))
import Live
import Widget exposing (Widget)


{-| Whether a todo is still to do.
-}
type Progress
    = Pending
    | Done


type alias Todo =
    { id : Int, title : String, progress : Progress }


{-| Which todos the list shows.
-}
type Filter
    = Everything
    | Remaining
    | Finished


type alias Model =
    { todos : List Todo, next : Int, filter : Filter }


type Msg
    = Added String
    | Checked Int Widget.Switch
    | Removed Int
    | Shown String
    | Cleared


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init =
            ( { todos = []
              , next = 1
              , filter = Everything
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Added typed ->
            case String.trim typed of
                "" ->
                    ( model, Cmd.none )

                title ->
                    ( { model | todos = model.todos ++ [ { id = model.next, title = title, progress = Pending } ], next = model.next + 1 }, Cmd.none )

        Checked id state ->
            ( { model
                | todos =
                    List.map
                        (\todo ->
                            if todo.id == id then
                                { todo
                                    | progress =
                                        case state of
                                            Widget.On ->
                                                Done

                                            Widget.Off ->
                                                Pending
                                }

                            else
                                todo
                        )
                        model.todos
              }
            , Cmd.none
            )

        Removed id ->
            ( { model | todos = List.filter (\todo -> todo.id /= id) model.todos }, Cmd.none )

        Shown name ->
            ( { model
                | filter =
                    case name of
                        "Active" ->
                            Remaining

                        "Done" ->
                            Finished

                        _ ->
                            Everything
              }
            , Cmd.none
            )

        Cleared ->
            ( { model | todos = List.filter (\todo -> todo.progress == Pending) model.todos }, Cmd.none )


view : Model -> Widget Msg
view model =
    let
        pending =
            List.length (List.filter (\todo -> todo.progress == Pending) model.todos)

        done =
            List.length model.todos - pending

        shown =
            List.filter
                (\todo ->
                    case ( model.filter, todo.progress ) of
                        ( Remaining, Done ) ->
                            False

                        ( Finished, Pending ) ->
                            False

                        _ ->
                            True
                )
                model.todos

        item todo =
            ( String.fromInt todo.id
            , [ Widget.checkbox todo.title
                    (case todo.progress of
                        Done ->
                            Widget.On

                        Pending ->
                            Widget.Off
                    )
                    (Checked todo.id)
              , Widget.iconButton Widget.DeleteIcon ("Delete “" ++ todo.title ++ "”") (Tell (Removed todo.id))
              ]
            )

        left =
            (if pending == 1 then
                "1 item left"

             else
                String.fromInt pending ++ " items left"
            )
                ++ " · "
                ++ String.fromInt done
                ++ " done"
    in
    Widget.panel "Todos"
        ([ Widget.keyed [ ( "new-" ++ String.fromInt model.next, Widget.field "What needs to be done?" Added ) ]
         , Widget.tabNav [ "All", "Active", "Done" ]
            (case model.filter of
                Everything ->
                    "All"

                Remaining ->
                    "Active"

                Finished ->
                    "Done"
            )
            Shown
         , case shown of
            [] ->
                Widget.muted
                    (case model.filter of
                        Finished ->
                            "Nothing done yet."

                        _ ->
                            "Nothing left to do. Type a todo above and press Enter."
                    )

            _ ->
                Widget.keyedTable [ "Todo", "" ] (List.map item shown)
         ]
            ++ (case ( pending, done ) of
                    ( 0, 0 ) ->
                        []

                    ( _, 0 ) ->
                        [ Widget.muted left ]

                    _ ->
                        [ Widget.line [ Widget.muted left, Widget.tonedButton Widget.Normal "Clear done" Cleared ] ]
               )
        )
