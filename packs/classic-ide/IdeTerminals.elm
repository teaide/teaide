module IdeTerminals exposing (main)

import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Terminal
import Widget


{-| A running process of the project and the terminal session it runs on.
-}
type Process
    = Process { name : String, session : String }


{-| What the terminal shows first: its own shells, or the session of a process the person opened.
-}
type Focus
    = Shells
    | Following String


type Model
    = Model { processes : Feed (List Process), focus : Focus }


type Msg
    = GotProcesses Decode.Value
    | Follow String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { processes = Waiting, focus = Shells }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Terminal.listProcessesFeed (Encode.object []) GotProcesses
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotProcesses value ->
            let
                running =
                    Decode.map3
                        (\name session state ->
                            if state == "running" then
                                Just (Process { name = name, session = session })

                            else
                                Nothing
                        )
                        (Decode.field "name" Decode.string)
                        (Decode.field "session" Decode.string)
                        (Decode.field "state" Decode.string)
            in
            ( Model { model | processes = Feed.decode (Decode.field "processes" (Decode.map (List.filterMap identity) (Decode.list running))) value }, Cmd.none )

        Follow session ->
            ( Model { model | focus = Following session }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        running =
            case model.processes of
                Ready all ->
                    all

                _ ->
                    []

        following =
            case model.focus of
                Following session ->
                    List.head (List.filter (\(Process process) -> process.session == session) running)

                Shells ->
                    Nothing
    in
    Widget.screen "Terminal"
        (Widget.page
            { title = "Terminal"
            , subtitle =
                following
                    |> Maybe.map (\(Process process) -> "Following " ++ process.name ++ " · its own terminal, with the keys going to it")
                    |> Maybe.withDefault "Shells in the project root. Tabs and splits survive a reload; the model and widgets reach the same sessions through the pty tools."
            , actions = List.map (\(Process process) -> Widget.tonedButton Widget.Normal ("Open " ++ process.name) (Follow process.session)) running
            , body =
                case following of
                    Just (Process process) ->
                        Widget.terminal { session = process.session }

                    Nothing ->
                        Widget.terminalNew
            }
        )
