module Orchestra exposing (main)

import Agents
import Bus
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget


type alias Goal =
    { id : String, text : String, tokens : Int, budget : Int, ended : String, agents : Int }


{-| Whether a schedule starts goals now, waits for its last goal, is paused, or ran out of runs.
-}
type Phase
    = Active
    | Waiting
    | Paused
    | Finished


type alias Schedule =
    { id : String, text : String, every : Int, fired : Int, phase : Phase, next : Maybe String }


type alias Wait =
    { id : String, agent : String, title : String }


type alias Model =
    { goals : Feed (List Goal), schedules : Feed (List Schedule), waiting : Feed (List Wait), draft : String, told : String }


type Msg
    = GotGoals Decode.Value
    | GotSchedules Decode.Value
    | GotWaiting Decode.Value
    | Typed String
    | Start
    | Daily
    | Stop String
    | Pause String
    | Resume String
    | RunNow String
    | Acted (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { goals = Feed.Waiting, schedules = Feed.Waiting, waiting = Feed.Waiting, draft = "", told = "" }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Agents.goalsFeed (Encode.object []) GotGoals
                    , Agents.schedulesFeed (Encode.object []) GotSchedules
                    , Agents.waitingFeed (Encode.object []) GotWaiting
                    ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        act task =
            ( model, Live.attempt Acted task )

        named key value =
            Encode.object [ ( key, Encode.string value ) ]
    in
    case msg of
        GotGoals value ->
            ( { model | goals = Feed.decode (Decode.field "goals" (Decode.list goal)) value }, Cmd.none )

        GotSchedules value ->
            ( { model | schedules = Feed.decode (Decode.field "schedules" (Decode.list schedule)) value }, Cmd.none )

        GotWaiting value ->
            ( { model | waiting = Feed.decode (Decode.field "waiting" (Decode.list wait)) value }, Cmd.none )

        Typed text ->
            ( { model | draft = text }, Cmd.none )

        Start ->
            act (Agents.startGoal (named "text" model.draft))

        Daily ->
            act (Agents.scheduleGoal (Encode.object [ ( "text", Encode.string model.draft ), ( "every_minutes", Encode.int 1440 ) ]))

        Stop id ->
            act (Agents.stopGoal (named "goal" id))

        Pause id ->
            act (Agents.pauseSchedule (named "schedule" id))

        Resume id ->
            act (Agents.resumeSchedule (named "schedule" id))

        RunNow id ->
            act (Agents.runSchedule (named "schedule" id))

        Acted (Ok _) ->
            ( { model | told = "" }, Cmd.none )

        Acted (Err reason) ->
            ( { model | told = reason }, Cmd.none )


goal : Decode.Decoder Goal
goal =
    Decode.map6 Goal
        (Decode.field "id" Decode.string)
        (Decode.field "text" Decode.string)
        (Decode.field "tokens" Decode.int)
        (Decode.field "budget" Decode.int)
        (Decode.field "ended" Decode.string)
        (Decode.field "agents" Decode.int)


schedule : Decode.Decoder Schedule
schedule =
    Decode.map6 Schedule
        (Decode.field "id" Decode.string)
        (Decode.field "text" Decode.string)
        (Decode.field "every_minutes" Decode.int)
        (Decode.field "fired" Decode.int)
        (Decode.field "state"
            (Decode.string
                |> Decode.andThen
                    (\state ->
                        case state of
                            "active" ->
                                Decode.succeed Active

                            "waiting" ->
                                Decode.succeed Waiting

                            "paused" ->
                                Decode.succeed Paused

                            "finished" ->
                                Decode.succeed Finished

                            other ->
                                Decode.fail other
                    )
            )
        )
        (Decode.field "next" (Decode.nullable Decode.string))


wait : Decode.Decoder Wait
wait =
    Decode.map3 Wait
        (Decode.field "id" Decode.string)
        (Decode.field "agent" Decode.string)
        (Decode.field "title" Decode.string)


view : Model -> Widget.Widget Msg
view model =
    let
        shown feed draw =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 3

                Ready items ->
                    draw items

                Refused error ->
                    Widget.notification Widget.Error "The agents integration refused" (Encode.encode 0 error)

                Garbled report ->
                    Widget.notification Widget.Error "The agents integration answered something else" report

        count feed =
            case feed of
                Ready items ->
                    List.length items

                _ ->
                    0

        running =
            case model.goals of
                Ready goals ->
                    List.length (List.filter (\g -> g.ended == "") goals)

                _ ->
                    0

        tokens =
            case model.goals of
                Ready goals ->
                    List.sum (List.map .tokens goals)

                _ ->
                    0

        goalState g =
            case g.ended of
                "" ->
                    Widget.status Bus.Running "Running"

                "done" ->
                    Widget.status Bus.Done "Done"

                "failed" ->
                    Widget.status Bus.Failed "Failed"

                _ ->
                    Widget.status Bus.Stopped "Stopped"

        goalRow g =
            [ Widget.text g.text
            , goalState g
            , if g.budget > 0 then
                Widget.progress (String.fromInt g.tokens ++ " of " ++ String.fromInt g.budget ++ " tokens") g.tokens g.budget

              else
                Widget.muted (String.fromInt g.tokens ++ " tokens")
            , if g.ended == "" then
                Widget.button "Stop" (Stop g.id)

              else
                Widget.none
            ]

        scheduleRow s =
            [ Widget.text s.text
            , Widget.muted ("every " ++ String.fromInt s.every ++ " min · " ++ String.fromInt s.fired ++ " runs")
            , case s.phase of
                Active ->
                    Widget.status Bus.Queued ("Next " ++ Maybe.withDefault "" s.next)

                Waiting ->
                    Widget.status Bus.Running "Waiting for its last goal"

                Paused ->
                    Widget.status Bus.Stopped "Paused"

                Finished ->
                    Widget.status Bus.Done "Finished"
            , case s.phase of
                Active ->
                    Widget.line [ Widget.button "Run now" (RunNow s.id), Widget.button "Pause" (Pause s.id) ]

                Paused ->
                    Widget.button "Resume" (Resume s.id)

                Waiting ->
                    Widget.button "Pause" (Pause s.id)

                Finished ->
                    Widget.none
            ]
    in
    Widget.screen "Orchestra"
        (Widget.page
            { title = "Orchestra"
            , subtitle = "Goals, schedules and what waits for you, through the agents integration."
            , actions = []
            , body =
                Widget.column
                    [ Widget.dashboard
                        [ Widget.metric "Running goals" (toFloat running)
                        , Widget.metric "Waiting for you" (toFloat (count model.waiting))
                        , Widget.metric "Schedules" (toFloat (count model.schedules))
                        , Widget.metric "Tokens" (toFloat tokens)
                        ]
                    , Widget.form
                        [ Widget.textInput "Goal" "What should the agents do?" Typed
                        , Widget.button "Every day" Daily
                        ]
                        "Start goal"
                        Start
                    , if model.told == "" then
                        Widget.none

                      else
                        Widget.notification Widget.Error "The agents integration refused" model.told
                    , Widget.card "Goals" (shown model.goals (\goals -> Widget.table [ "Goal", "State", "Tokens", "" ] (List.map goalRow goals))) []
                    , Widget.card "Schedules"
                        (shown model.schedules
                            (\schedules ->
                                case schedules of
                                    [] ->
                                        Widget.emptyState Widget.NoData "No schedules" "Type a goal and press Every day." []

                                    _ ->
                                        Widget.table [ "Goal", "Interval", "State", "" ] (List.map scheduleRow schedules)
                            )
                        )
                        []
                    , Widget.card "Waiting for you"
                        (shown model.waiting
                            (\waiting ->
                                case waiting of
                                    [] ->
                                        Widget.emptyState Widget.NoNotifications "Nothing waits for you" "Agents ask here when they need you." []

                                    _ ->
                                        Widget.list "Review queue" (List.map (\w -> Widget.text (w.agent ++ " · " ++ w.title)) waiting)
                            )
                        )
                        []
                    ]
            }
        )
