module AgentsAtWork exposing (main)

{-| Agents at work: what each agent of the session is doing now, and a filter for the ones that wait for you.
-}

import Bus
import Live
import Widget exposing (Widget)


type Filter
    = Everyone
    | WaitingForYou


type alias Model =
    { agents : List Bus.Agent, filter : Filter }


type Msg
    = GotAgents (List Bus.Agent)
    | Show Filter


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { agents = [], filter = Everyone }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Bus.on Bus.agents GotAgents
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotAgents agents ->
            ( { model | agents = agents }, Cmd.none )

        Show filter ->
            ( { model | filter = filter }, Cmd.none )


view : Model -> Widget Msg
view model =
    let
        shown =
            case model.filter of
                Everyone ->
                    model.agents

                WaitingForYou ->
                    List.filter (\agent -> agent.state == Bus.NeedsYou) model.agents
    in
    Widget.panel "Agents at work"
        [ Widget.line
            [ Widget.button "Everyone" (Show Everyone)
            , Widget.button "Waiting for you" (Show WaitingForYou)
            ]
        , if List.isEmpty shown then
            Widget.muted "No agent here."

          else
            Widget.keyValue (List.map (\agent -> ( agent.title, agent.doing )) shown)
        ]
