module LaunchdarklyApp exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Launchdarkly
import Live
import Widget


type alias Named =
    { key : String, name : String }


type alias Summary =
    { key : String, name : String, targeting : Widget.Switch, maintainer : String, tags : List String }


{-| What the default rule serves when targeting is on.
-}
type Fallthrough
    = Everyone
    | NoOne
    | Percent Int


type alias Rule =
    { description : String, clauses : List String }


type alias Detail =
    { key : String
    , name : String
    , description : String
    , targeting : Widget.Switch
    , fallthrough : Fallthrough
    , rules : List Rule
    , targets : List String
    , maintainer : String
    , tags : List String
    , modified : String
    }


type alias Lifecycle =
    { environment : String, status : String }


{-| Which screen of the app is open.
-}
type Place
    = Home
    | FlagPage String
    | Featured


{-| Which environment the flags are shown in: the project's first, or one the person picked.
-}
type Environment
    = Critical
    | Chosen String


{-| What the person asked LaunchDarkly to change.
-}
type Change
    = Turn String Widget.Switch
    | Roll String Int


{-| The last change sent to LaunchDarkly and how it ended.
-}
type Outcome
    = Quiet
    | Working String
    | Done String
    | Refused String String


type alias Model =
    { projects : Feed.Feed (List Named)
    , environments : Feed.Feed (List Named)
    , environment : Environment
    , flags : Feed.Feed (List Summary)
    , detail : Feed.Feed Detail
    , lifecycle : Feed.Feed (List Lifecycle)
    , query : String
    , place : Place
    , asked : Maybe Change
    , outcome : Outcome
    }


type Msg
    = GotProjects Json.Decode.Value
    | GotEnvironments Json.Decode.Value
    | GotFlags Json.Decode.Value
    | GotDetail Json.Decode.Value
    | GotLifecycle Json.Decode.Value
    | Go Place
    | Pick String
    | Find String
    | Ask Change
    | Cancel
    | Run Change
    | Ran String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { projects = Feed.Waiting
              , environments = Feed.Waiting
              , environment = Critical
              , flags = Feed.Waiting
              , detail = Feed.Waiting
              , lifecycle = Feed.Waiting
              , query = ""
              , place = Home
              , asked = Nothing
              , outcome = Quiet
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


switch : Json.Decode.Decoder Widget.Switch
switch =
    Json.Decode.map
        (\on ->
            if on then
                Widget.On

            else
                Widget.Off
        )
        (Json.Decode.field "on" Json.Decode.bool)


maintainer : Json.Decode.Decoder String
maintainer =
    Json.Decode.oneOf [ Json.Decode.at [ "maintainer", "name" ] Json.Decode.string, Json.Decode.field "maintainer" Json.Decode.string, Json.Decode.succeed "" ]


tags : Json.Decode.Decoder (List String)
tags =
    Json.Decode.oneOf [ Json.Decode.field "tags" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ]


named : Json.Decode.Decoder Named
named =
    Json.Decode.map2 Named (Json.Decode.field "key" Json.Decode.string) (Json.Decode.field "name" Json.Decode.string)


detailOf : Json.Decode.Decoder Detail
detailOf =
    let
        loose =
            Json.Decode.oneOf
                [ Json.Decode.string
                , Json.Decode.map String.fromInt Json.Decode.int
                , Json.Decode.map String.fromFloat Json.Decode.float
                , Json.Decode.map (Json.Encode.encode 0) Json.Decode.value
                ]

        clause =
            Json.Decode.map3 (\attribute op values -> attribute ++ " " ++ op ++ " " ++ String.join ", " values)
                (Json.Decode.field "attribute" Json.Decode.string)
                (Json.Decode.field "op" Json.Decode.string)
                (Json.Decode.field "values" (Json.Decode.list loose))

        optional name decoder fallback =
            Json.Decode.oneOf [ Json.Decode.field name decoder, Json.Decode.succeed fallback ]
    in
    Json.Decode.map5
        (\key name description targeting fallthrough ->
            \rules targets owner labels modified ->
                { key = key
                , name = name
                , description = description
                , targeting = targeting
                , fallthrough = fallthrough
                , rules = rules
                , targets = targets
                , maintainer = owner
                , tags = labels
                , modified = modified
                }
        )
        (Json.Decode.field "key" Json.Decode.string)
        (Json.Decode.field "name" Json.Decode.string)
        (optional "description" Json.Decode.string "")
        switch
        (Json.Decode.oneOf
            [ Json.Decode.at [ "fallthrough", "rollout", "variations" ]
                (Json.Decode.map
                    (\weights -> Percent (List.sum (List.map Tuple.second (List.filter (\( variation, _ ) -> variation == 0) weights)) // 1000))
                    (Json.Decode.list (Json.Decode.map2 Tuple.pair (Json.Decode.field "variation" Json.Decode.int) (Json.Decode.field "weight" Json.Decode.int)))
                )
            , Json.Decode.map
                (\variation ->
                    if variation == 0 then
                        Everyone

                    else
                        NoOne
                )
                (Json.Decode.at [ "fallthrough", "variation" ] Json.Decode.int)
            ]
        )
        |> Json.Decode.andThen
            (\build ->
                Json.Decode.map5 build
                    (optional "rules" (Json.Decode.list (Json.Decode.map2 Rule (optional "description" Json.Decode.string "") (optional "clauses" (Json.Decode.list clause) []))) [])
                    (optional "targets" (Json.Decode.map List.concat (Json.Decode.list (optional "values" (Json.Decode.list Json.Decode.string) []))) [])
                    maintainer
                    tags
                    (optional "lastModified" Json.Decode.string "")
            )


environmentOf : Model -> Maybe String
environmentOf model =
    case model.environment of
        Chosen key ->
            Just key

        Critical ->
            Maybe.map .key (List.head (Feed.withDefault [] model.environments))


opened : Model -> Maybe String
opened model =
    case model.place of
        Home ->
            Nothing

        FlagPage key ->
            Just key

        Featured ->
            Maybe.map .key (List.head (Feed.withDefault [] model.flags))


scope : Model -> Maybe (List ( String, Json.Encode.Value ))
scope model =
    Maybe.map2 (\project environment -> [ ( "projectKey", Json.Encode.string project.key ), ( "env", Json.Encode.string environment ) ])
        (List.head (Feed.withDefault [] model.projects))
        (environmentOf model)


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Launchdarkly.getProjectsFeed (Json.Encode.object []) GotProjects
            :: List.map (\project -> Launchdarkly.getProjectsFeed (Json.Encode.object [ ( "projectKey", Json.Encode.string project.key ) ]) GotEnvironments)
                (List.take 1 (Feed.withDefault [] model.projects))
            ++ Maybe.withDefault []
                (Maybe.map
                    (\scoped ->
                        Launchdarkly.getFlagsFeed (Json.Encode.object scoped) GotFlags
                            :: (case opened model of
                                    Nothing ->
                                        []

                                    Just key ->
                                        [ Launchdarkly.getFlagsFeed (Json.Encode.object (( "flagKey", Json.Encode.string key ) :: scoped)) GotDetail
                                        , Launchdarkly.getFlagStatusAcrossEnvsFeed
                                            (Json.Encode.object (( "flagKey", Json.Encode.string key ) :: ( "allEnvs", Json.Encode.bool True ) :: List.take 1 scoped))
                                            GotLifecycle
                                        ]
                               )
                    )
                    (scope model)
                )
        )


described : Change -> String
described change =
    case change of
        Turn key Widget.On ->
            "Turn on " ++ key

        Turn key Widget.Off ->
            "Turn off " ++ key

        Roll key percent ->
            "Roll out " ++ key ++ " to " ++ String.fromInt percent ++ "%"


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotProjects value ->
            ( { model | projects = Feed.decode (Json.Decode.field "items" (Json.Decode.list named)) value }, Cmd.none )

        GotEnvironments value ->
            ( { model | environments = Feed.decode (Json.Decode.field "environments" (Json.Decode.list named)) value }, Cmd.none )

        GotFlags value ->
            ( { model
                | flags =
                    Feed.decode
                        (Json.Decode.field "items"
                            (Json.Decode.list
                                (Json.Decode.map5 Summary (Json.Decode.field "key" Json.Decode.string) (Json.Decode.field "name" Json.Decode.string) switch maintainer tags)
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotDetail value ->
            ( { model | detail = Feed.decode detailOf value }, Cmd.none )

        GotLifecycle value ->
            let
                names =
                    List.map .key (Feed.withDefault [] model.environments)
            in
            ( { model
                | lifecycle =
                    Feed.decode
                        (Json.Decode.field "environments"
                            (Json.Decode.map (List.filterMap identity)
                                (List.foldr
                                    (\name rest ->
                                        Json.Decode.map2 (::)
                                            (Json.Decode.maybe (Json.Decode.at [ name, "name" ] (Json.Decode.map (Lifecycle name) Json.Decode.string)))
                                            rest
                                    )
                                    (Json.Decode.succeed [])
                                    names
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Go place ->
            ( { model | place = place, detail = Feed.Waiting, lifecycle = Feed.Waiting, asked = Nothing }, Cmd.none )

        Pick name ->
            ( { model
                | environment =
                    Maybe.withDefault model.environment
                        (Maybe.map (\environment -> Chosen environment.key) (List.head (List.filter (\environment -> environment.name == name) (Feed.withDefault [] model.environments))))
                , flags = Feed.Waiting
                , detail = Feed.Waiting
              }
            , Cmd.none
            )

        Find query ->
            ( { model | query = query }, Cmd.none )

        Ask change ->
            ( { model | asked = Just change }, Cmd.none )

        Cancel ->
            ( { model | asked = Nothing }, Cmd.none )

        Run change ->
            case scope model of
                Just scoped ->
                    ( { model | outcome = Working (described change), asked = Nothing }
                    , Live.attempt (Ran (described change))
                        (case change of
                            Turn key state ->
                                Launchdarkly.toggleFlag (Json.Encode.object (scoped ++ [ ( "flagKey", Json.Encode.string key ), ( "on", Json.Encode.bool (state == Widget.On) ) ]))

                            Roll key percent ->
                                Launchdarkly.updateRollout
                                    (Json.Encode.object
                                        (scoped
                                            ++ [ ( "flagKey", Json.Encode.string key )
                                               , ( "weights"
                                                 , Json.Encode.list identity
                                                    [ Json.Encode.object [ ( "variationIndex", Json.Encode.int 0 ), ( "percent", Json.Encode.int percent ) ]
                                                    , Json.Encode.object [ ( "variationIndex", Json.Encode.int 1 ), ( "percent", Json.Encode.int (100 - percent) ) ]
                                                    ]
                                                 )
                                               ]
                                        )
                                    )
                        )
                    )

                Nothing ->
                    ( { model | asked = Nothing }, Cmd.none )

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
            Widget.notification Widget.Error "LaunchDarkly refused" (Json.Encode.encode 0 error)

        Feed.Garbled report ->
            Widget.notification Widget.Error "Unexpected answer from LaunchDarkly" report


screen : Model -> { tab : String, account : String, body : Widget.Widget Msg }
screen model =
    let
        environments =
            Feed.withDefault [] model.environments

        current =
            Maybe.withDefault "" (environmentOf model)

        currentName =
            Maybe.withDefault current (Maybe.map .name (List.head (List.filter (\environment -> environment.key == current) environments)))

        picker =
            Widget.select "Environment" (List.map .name environments) currentName Pick

        targetingTag state =
            case state of
                Widget.On ->
                    Widget.tag Widget.Green "On"

                Widget.Off ->
                    Widget.tag Widget.Gray "Off"

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Working label ->
                    [ Widget.loading Widget.Active (label ++ "…") ]

                Done label ->
                    [ Widget.notification Widget.Success label ("Done in " ++ currentName) ]

                Refused label why ->
                    [ Widget.notification Widget.Error (label ++ " did not happen") why ]

        dialog =
            Maybe.withDefault []
                (Maybe.map
                    (\change ->
                        [ Widget.dangerDialog
                            { title = described change ++ " in " ++ currentName ++ "?"
                            , open = Widget.On
                            , body = Widget.text "The change takes effect at once for every context this environment serves."
                            , confirm = "Confirm"
                            , onConfirm = Run change
                            , onClose = Cancel
                            }
                        ]
                    )
                    model.asked
                )

        flip key state =
            case state of
                Widget.On ->
                    Ask (Turn key Widget.Off)

                Widget.Off ->
                    Ask (Turn key Widget.On)

        home =
            shown
                (\flags ->
                    let
                        matching =
                            List.filter (\flag -> String.contains (String.toLower model.query) (String.toLower (flag.key ++ " " ++ flag.name ++ " " ++ String.join " " flag.tags))) flags
                    in
                    Widget.column
                        [ Widget.dashboard
                            [ Widget.metric "Flags" (toFloat (List.length flags))
                            , Widget.metric ("On in " ++ currentName) (toFloat (List.length (List.filter (\flag -> flag.targeting == Widget.On) flags)))
                            , Widget.metric ("Off in " ++ currentName) (toFloat (List.length (List.filter (\flag -> flag.targeting == Widget.Off) flags)))
                            ]
                        , Widget.toolbar [ Widget.search "Search flags" Find, picker ]
                        , Widget.table [ "Flag", "Key", "Targeting", "Maintainer", "Tags", "" ]
                            (List.map
                                (\flag ->
                                    [ Widget.link flag.name (Go (FlagPage flag.key))
                                    , Widget.code flag.key
                                    , targetingTag flag.targeting
                                    , Widget.muted flag.maintainer
                                    , Widget.line (List.map (Widget.tag Widget.CoolGray) flag.tags)
                                    , Widget.tonedButton Widget.Muted
                                        (case flag.targeting of
                                            Widget.On ->
                                                "Turn off"

                                            Widget.Off ->
                                                "Turn on"
                                        )
                                        (flip flag.key flag.targeting)
                                    ]
                                )
                                matching
                            )
                        ]
                )
                model.flags

        page key =
            shown
                (\flag ->
                    let
                        serves =
                            case ( flag.targeting, flag.fallthrough ) of
                                ( Widget.Off, _ ) ->
                                    "Off: everyone gets the off variation"

                                ( Widget.On, Everyone ) ->
                                    "true for everyone"

                                ( Widget.On, NoOne ) ->
                                    "false for everyone"

                                ( Widget.On, Percent percent ) ->
                                    "true for " ++ String.fromInt percent ++ "%, false for " ++ String.fromInt (100 - percent) ++ "%"

                        percentage =
                            case flag.fallthrough of
                                Everyone ->
                                    100

                                NoOne ->
                                    0

                                Percent percent ->
                                    percent
                    in
                    Widget.column
                        [ Widget.breadcrumb [ ( "Flags", Go Home ), ( flag.name, Go (FlagPage key) ) ]
                        , Widget.line [ Widget.heading flag.name, targetingTag flag.targeting, Widget.code flag.key ]
                        , Widget.text flag.description
                        , Widget.grid
                            [ ( 10
                              , Widget.card ("Targeting in " ++ currentName)
                                    (Widget.column
                                        [ picker
                                        , Widget.label "Individual targets"
                                        , if List.isEmpty flag.targets then
                                            Widget.muted "No individual targets"

                                          else
                                            Widget.line (Widget.muted "Serve true to" :: List.map (Widget.tag Widget.Blue) flag.targets)
                                        , Widget.label "Rules"
                                        , if List.isEmpty flag.rules then
                                            Widget.muted "No rules"

                                          else
                                            Widget.structuredList [ "Rule", "If", "Serve" ]
                                                (List.map (\rule -> [ Widget.text rule.description, Widget.code (String.join " AND " rule.clauses), Widget.tag Widget.Green "true" ]) flag.rules)
                                        , Widget.label "Default rule"
                                        , Widget.progress serves percentage 100
                                        ]
                                    )
                                    [ Widget.tonedButton
                                        (case flag.targeting of
                                            Widget.On ->
                                                Widget.Danger

                                            Widget.Off ->
                                                Widget.Accent
                                        )
                                        (case flag.targeting of
                                            Widget.On ->
                                                "Turn targeting off"

                                            Widget.Off ->
                                                "Turn targeting on"
                                        )
                                        (flip flag.key flag.targeting)
                                    , Widget.menuButton "Set rollout" (List.map (\percent -> ( String.fromInt percent ++ "%", Ask (Roll flag.key percent) )) [ 0, 10, 20, 50, 100 ])
                                    ]
                              )
                            , ( 6
                              , Widget.column
                                    [ Widget.card "Details"
                                        (Widget.keyValueWith
                                            [ ( "Maintainer", Widget.text flag.maintainer )
                                            , ( "Tags", Widget.line (List.map (Widget.tag Widget.CoolGray) flag.tags) )
                                            , ( "Last modified", Widget.text flag.modified )
                                            ]
                                        )
                                        []
                                    , Widget.card "Status across environments"
                                        (shown
                                            (\statuses ->
                                                Widget.structuredList [ "Environment", "Status" ]
                                                    (List.map
                                                        (\status ->
                                                            [ Widget.text status.environment
                                                            , Widget.tag
                                                                (case status.status of
                                                                    "launched" ->
                                                                        Widget.Green

                                                                    "active" ->
                                                                        Widget.Blue

                                                                    _ ->
                                                                        Widget.Gray
                                                                )
                                                                status.status
                                                            ]
                                                        )
                                                        statuses
                                                    )
                                            )
                                            model.lifecycle
                                        )
                                        []
                                    ]
                              )
                            ]
                        ]
                )
                model.detail
    in
    { tab = Maybe.withDefault "Feature flags" (opened model)
    , account =
        Maybe.withDefault "…" (Maybe.map .name (List.head (Feed.withDefault [] model.projects))) ++ " · " ++ currentName
    , body =
        Widget.column
            (outcome
                ++ dialog
                ++ [ Maybe.withDefault home (Maybe.map page (opened model)) ]
            )
    }


view : Model -> Widget.Widget Msg
view model =
    let
        drawn =
            screen model
    in
    Widget.screen "LaunchDarkly" (Widget.page { title = drawn.tab, subtitle = "LaunchDarkly · " ++ drawn.account, actions = [], body = drawn.body })
