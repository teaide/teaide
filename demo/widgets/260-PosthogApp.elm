module PosthogApp exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Posthog
import Widget


{-| What an insight's query computes.
-}
type Kind
    = Trends
    | Funnel
    | OtherKind String


type alias Insight =
    { id : Int, name : String, description : String, kind : Kind, modified : String }


type alias Step =
    { name : String, count : Int }


type alias Series =
    { label : String, labels : List String, values : List Float }


{-| The results of an insight's query: funnel steps or trend series.
-}
type Results
    = Steps (List Step)
    | Lines (List Series)


{-| Whether a flag is served at all.
-}
type Activity
    = Enabled
    | Disabled


type alias Flag =
    { id : Int, key : String, name : String, activity : Activity, rollout : Int, tags : List String, version : Int }


{-| Which screen of the app is open.
-}
type Place
    = Home
    | InsightPage Int
    | Featured
    | Flags


{-| What the person asked PostHog to change on a flag.
-}
type Change
    = Enable Flag
    | Disable Flag
    | Roll Flag Int


{-| The last change sent to PostHog and how it ended.
-}
type Outcome
    = Quiet
    | Working String
    | Done String
    | Refused String String


type alias Model =
    { projects : Feed.Feed (List String)
    , insights : Feed.Feed (List Insight)
    , results : Feed.Feed Results
    , flags : Feed.Feed (List Flag)
    , query : String
    , place : Place
    , outcome : Outcome
    }


type Msg
    = GotProjects Json.Decode.Value
    | GotInsights Json.Decode.Value
    | GotResults Json.Decode.Value
    | GotFlags Json.Decode.Value
    | Go Place
    | Find String
    | Run Change
    | Ran String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { projects = Feed.Waiting
              , insights = Feed.Waiting
              , results = Feed.Waiting
              , flags = Feed.Waiting
              , query = ""
              , place = Home
              , outcome = Quiet
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


text : String -> Json.Decode.Decoder String
text name =
    Json.Decode.oneOf [ Json.Decode.field name Json.Decode.string, Json.Decode.succeed "" ]


listOf : Json.Decode.Decoder a -> Json.Decode.Decoder (List a)
listOf item =
    Json.Decode.oneOf [ Json.Decode.field "results" (Json.Decode.list item), Json.Decode.list item ]


opened : Model -> Maybe Int
opened model =
    case model.place of
        InsightPage id ->
            Just id

        Featured ->
            Maybe.map .id (List.head (Feed.withDefault [] model.insights))

        Home ->
            Nothing

        Flags ->
            Nothing


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        ([ Posthog.projectsGetFeed (Json.Encode.object []) GotProjects
         , Posthog.insightsListFeed (Json.Encode.object [ ( "limit", Json.Encode.int 100 ) ]) GotInsights
         , Posthog.featureFlagGetAllFeed (Json.Encode.object []) GotFlags
         ]
            ++ Maybe.withDefault []
                (Maybe.map
                    (\id -> [ Posthog.insightQueryFeed (Json.Encode.object [ ( "insightId", Json.Encode.string (String.fromInt id) ), ( "output_format", Json.Encode.string "json" ) ]) GotResults ])
                    (opened model)
                )
        )


described : Change -> String
described change =
    case change of
        Enable flag ->
            "Enable " ++ flag.key

        Disable flag ->
            "Disable " ++ flag.key

        Roll flag percent ->
            "Roll out " ++ flag.key ++ " to " ++ String.fromInt percent ++ "%"


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotProjects value ->
            ( { model | projects = Feed.decode (listOf (text "name")) value }, Cmd.none )

        GotInsights value ->
            ( { model
                | insights =
                    Feed.decode
                        (listOf
                            (Json.Decode.map5 Insight
                                (Json.Decode.field "id" Json.Decode.int)
                                (text "name")
                                (text "description")
                                (Json.Decode.map
                                    (\kind ->
                                        case kind of
                                            "TrendsQuery" ->
                                                Trends

                                            "FunnelsQuery" ->
                                                Funnel

                                            other ->
                                                OtherKind other
                                    )
                                    (Json.Decode.oneOf [ Json.Decode.at [ "query", "source", "kind" ] Json.Decode.string, Json.Decode.at [ "query", "kind" ] Json.Decode.string, Json.Decode.succeed "" ])
                                )
                                (text "last_modified_at")
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotResults value ->
            let
                number =
                    Json.Decode.oneOf [ Json.Decode.float, Json.Decode.succeed 0 ]
            in
            ( { model
                | results =
                    Feed.decode
                        (Json.Decode.field "results"
                            (Json.Decode.oneOf
                                [ Json.Decode.map Lines
                                    (Json.Decode.list
                                        (Json.Decode.map3 Series
                                            (text "label")
                                            (Json.Decode.field "labels" (Json.Decode.list Json.Decode.string))
                                            (Json.Decode.field "data" (Json.Decode.list number))
                                        )
                                    )
                                , Json.Decode.map Steps (Json.Decode.list (Json.Decode.map2 Step (text "name") (Json.Decode.field "count" Json.Decode.int)))
                                ]
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotFlags value ->
            ( { model
                | flags =
                    Feed.decode
                        (listOf
                            (Json.Decode.map7 Flag
                                (Json.Decode.field "id" Json.Decode.int)
                                (text "key")
                                (text "name")
                                (Json.Decode.map
                                    (\active ->
                                        if active then
                                            Enabled

                                        else
                                            Disabled
                                    )
                                    (Json.Decode.field "active" Json.Decode.bool)
                                )
                                (Json.Decode.oneOf
                                    [ Json.Decode.at [ "filters", "groups" ] (Json.Decode.index 0 (Json.Decode.field "rollout_percentage" Json.Decode.int))
                                    , Json.Decode.succeed 100
                                    ]
                                )
                                (Json.Decode.oneOf [ Json.Decode.field "tags" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                                (Json.Decode.oneOf [ Json.Decode.field "version" Json.Decode.int, Json.Decode.succeed 0 ])
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Go place ->
            ( { model | place = place, results = Feed.Waiting }, Cmd.none )

        Find query ->
            ( { model | query = query }, Cmd.none )

        Run change ->
            let
                identified flag =
                    [ ( "id", Json.Encode.int flag.id ), ( "version", Json.Encode.int flag.version ) ]
            in
            ( { model | outcome = Working (described change) }
            , Live.attempt (Ran (described change))
                (case change of
                    Enable flag ->
                        Posthog.featureFlagEnable (Json.Encode.object (identified flag))

                    Disable flag ->
                        Posthog.featureFlagDisable (Json.Encode.object (identified flag))

                    Roll flag percent ->
                        Posthog.featureFlagSetReleaseConditionRollout
                            (Json.Encode.object (identified flag ++ [ ( "condition_index", Json.Encode.int 0 ), ( "rollout_percentage", Json.Encode.int percent ) ]))
                )
            )

        Ran label (Ok _) ->
            ( { model | outcome = Done label }, Cmd.none )

        Ran label (Err why) ->
            ( { model | outcome = Refused label why }, Cmd.none )


shown : (a -> Widget.Widget Msg) -> Feed.Feed a -> Widget.Widget Msg
shown draw feed =
    case feed of
        Feed.Waiting ->
            Widget.skeleton 4

        Feed.Ready value ->
            draw value

        Feed.Refused error ->
            Widget.notification Widget.Error "PostHog refused" (Json.Encode.encode 0 error)

        Feed.Garbled report ->
            Widget.notification Widget.Error "Unexpected answer from PostHog" report


screen : Model -> { tab : String, account : String, body : Widget.Widget Msg }
screen model =
    let
        kindTag kind =
            case kind of
                Trends ->
                    Widget.tag Widget.Blue "Trends"

                Funnel ->
                    Widget.tag Widget.Purple "Funnel"

                OtherKind other ->
                    Widget.tag Widget.Gray other

        home =
            shown
                (\insights ->
                    Widget.column
                        [ Widget.search "Search insights" Find
                        , Widget.table [ "Insight", "Type", "Description", "Last modified" ]
                            (List.map
                                (\insight ->
                                    [ Widget.link insight.name (Go (InsightPage insight.id))
                                    , kindTag insight.kind
                                    , Widget.muted insight.description
                                    , Widget.muted insight.modified
                                    ]
                                )
                                (List.filter (\insight -> String.contains (String.toLower model.query) (String.toLower (insight.name ++ " " ++ insight.description))) insights)
                            )
                        ]
                )
                model.insights

        percent part whole =
            if whole == 0 then
                "0%"

            else
                String.fromFloat (toFloat (round (toFloat part * 1000 / toFloat whole)) / 10) ++ "%"

        drawn data =
            case data of
                Steps steps ->
                    let
                        first =
                            Maybe.withDefault 0 (Maybe.map .count (List.head steps))

                        rows =
                            List.map2 (\step before -> ( step, before )) steps (first :: List.map .count steps)
                    in
                    Widget.column
                        [ Widget.chart Widget.BarChart "Users per step" (List.map (\step -> { group = "Users", key = step.name, value = toFloat step.count }) steps)
                        , Widget.table [ "Step", "Users", "Conversion", "From the previous step", "Dropped off" ]
                            (List.map
                                (\( step, before ) ->
                                    [ Widget.text step.name
                                    , Widget.text (String.fromInt step.count)
                                    , Widget.text (percent step.count first)
                                    , Widget.text (percent step.count before)
                                    , Widget.muted (String.fromInt (before - step.count))
                                    ]
                                )
                                rows
                            )
                        ]

                Lines series ->
                    Widget.column
                        [ Widget.chart Widget.LineChart "Trend"
                            (List.concatMap (\one -> List.map2 (\label value -> { group = one.label, key = label, value = value }) one.labels one.values) series)
                        , Widget.dashboard
                            (List.concatMap
                                (\one ->
                                    [ Widget.metric (one.label ++ ": latest") (Maybe.withDefault 0 (List.head (List.reverse one.values)))
                                    , Widget.metric "Peak" (Maybe.withDefault 0 (List.maximum one.values))
                                    , Widget.metric "Lowest" (Maybe.withDefault 0 (List.minimum one.values))
                                    ]
                                )
                                (List.take 1 series)
                            )
                        ]

        page id =
            shown
                (\insights ->
                    case List.head (List.filter (\insight -> insight.id == id) insights) of
                        Just insight ->
                            Widget.column
                                [ Widget.breadcrumb [ ( "Insights", Go Home ), ( insight.name, Go (InsightPage id) ) ]
                                , Widget.line [ Widget.heading insight.name, kindTag insight.kind ]
                                , Widget.text insight.description
                                , Widget.muted ("Last modified " ++ insight.modified)
                                , shown drawn model.results
                                ]

                        Nothing ->
                            Widget.emptyState Widget.NotFound "No such insight" (String.fromInt id) [ Widget.button "All insights" (Go Home) ]
                )
                model.insights

        flagsView =
            shown
                (\all ->
                    Widget.table [ "Flag", "Key", "Status", "Rollout", "Tags", "", "" ]
                        (List.map
                            (\flag ->
                                [ Widget.text flag.name
                                , Widget.code flag.key
                                , case flag.activity of
                                    Enabled ->
                                        Widget.tag Widget.Green "Enabled"

                                    Disabled ->
                                        Widget.tag Widget.Gray "Disabled"
                                , Widget.progress (String.fromInt flag.rollout ++ "% of users") flag.rollout 100
                                , Widget.line (List.map (Widget.tag Widget.CoolGray) flag.tags)
                                , case flag.activity of
                                    Enabled ->
                                        Widget.tonedButton Widget.Muted "Disable" (Run (Disable flag))

                                    Disabled ->
                                        Widget.tonedButton Widget.Muted "Enable" (Run (Enable flag))
                                , Widget.menu (List.map (\share -> ( "Roll out to " ++ String.fromInt share ++ "%", Run (Roll flag share) )) [ 0, 10, 25, 50, 100 ])
                                ]
                            )
                            all
                        )
                )
                model.flags

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Working label ->
                    [ Widget.loading Widget.Active (label ++ "…") ]

                Done label ->
                    [ Widget.notification Widget.Success label "Done in PostHog" ]

                Refused label why ->
                    [ Widget.notification Widget.Error (label ++ " did not happen") why ]
    in
    { tab =
        case model.place of
            Flags ->
                "Feature flags"

            _ ->
                "Insights"
    , account = Maybe.withDefault "…" (List.head (Feed.withDefault [] model.projects))
    , body =
        Widget.column
            (outcome
                ++ [ case model.place of
                        Flags ->
                            flagsView

                        _ ->
                            Maybe.withDefault home (Maybe.map page (opened model))
                   ]
            )
    }


view : Model -> Widget.Widget Msg
view model =
    let
        drawn =
            screen model
    in
    Widget.screen "PostHog"
        (Widget.page
            { title = drawn.tab
            , subtitle = "PostHog · " ++ drawn.account
            , actions = []
            , body =
                Widget.column
                    [ Widget.toolbar
                        (List.map
                            (\( label, place ) ->
                                if label == drawn.tab then
                                    Widget.tonedButton Widget.Accent label (Go place)

                                else
                                    Widget.tonedButton Widget.Muted label (Go place)
                            )
                            [ ( "Insights", Home ), ( "Feature flags", Flags ) ]
                        )
                    , drawn.body
                    ]
            }
        )
