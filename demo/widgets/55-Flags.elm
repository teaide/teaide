module Flags exposing (main)

import Jira
import Json.Decode as Decode
import Json.Encode as Encode
import Launchdarkly
import Live
import Widget


{-| A feed as it arrives: not yet, parsed, or unreadable.
-}
type Feed a
    = Waiting
    | Ready a
    | Broken String


type alias Flag =
    { key : String, name : String, state : Widget.Switch, rollout : Int, maintainer : String, issue : String, updated : String }


type alias Issue =
    { key : String, kind : String, summary : String, status : String, assignee : String, priority : String }


{-| Which flag the detail shows: the first one, or one the person picked.
-}
type Focus
    = First
    | Picked String


{-| What the person asked LaunchDarkly to change.
-}
type Change
    = Flip String Widget.Switch
    | Roll String Int


{-| The last change and how it ended.
-}
type Outcome
    = Quiet
    | Asking Change
    | Did Change
    | Refused Change String


type alias Model =
    { flags : Feed (List Flag)
    , issues : Feed (List Issue)
    , sites : List String
    , projects : List String
    , environments : List String
    , keys : List String
    , focus : Focus
    , about : Feed String
    , outcome : Outcome
    }


type Msg
    = GotFlags (Feed (List Flag))
    | GotSites (List String)
    | GotProjects (List String)
    | GotEnvironments (List String)
    | GotKeys (List String)
    | GotFlag (Result Decode.Error Flag)
    | GotIssues (Feed (List Issue))
    | GotAbout (Feed String)
    | Pick String
    | Run Change
    | Ran Change (Result String Decode.Value)


main =
    Live.program
        { init = ( { flags = Waiting, issues = Waiting, sites = [], projects = [], environments = [], keys = [], focus = First, about = Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


feed : Decode.Decoder a -> Decode.Value -> Feed a
feed decoder value =
    case Decode.decodeValue decoder value of
        Ok data ->
            Ready data

        Err problem ->
            Broken (Decode.errorToString problem)


flag : Decode.Decoder Flag
flag =
    Decode.map7 Flag
        (Decode.field "key" Decode.string)
        (Decode.field "name" Decode.string)
        (Decode.field "on"
            (Decode.bool
                |> Decode.map
                    (\on ->
                        if on then
                            Widget.On

                        else
                            Widget.Off
                    )
            )
        )
        (Decode.oneOf
            [ Decode.at [ "fallthrough", "rollout", "variations" ]
                (Decode.list (Decode.map2 Tuple.pair (Decode.field "variation" Decode.int) (Decode.field "weight" Decode.int))
                    |> Decode.map (List.filter (\( variation, _ ) -> variation == 0) >> List.map Tuple.second >> List.sum >> (\weight -> weight // 1000))
                )
            , Decode.at [ "fallthrough", "variation" ] Decode.int
                |> Decode.map
                    (\variation ->
                        if variation == 0 then
                            100

                        else
                            0
                    )
            ]
        )
        (Decode.oneOf [ Decode.at [ "maintainer", "name" ] Decode.string, Decode.succeed "" ])
        (Decode.oneOf [ Decode.field "tags" (Decode.index 0 Decode.string), Decode.succeed "" ])
        (Decode.oneOf [ Decode.field "lastModified" Decode.string, Decode.succeed "" ])


scoped : Model -> List (List ( String, Encode.Value ))
scoped model =
    List.concatMap
        (\project -> List.map (\environment -> [ ( "projectKey", Encode.string project ), ( "env", Encode.string environment ) ]) (List.take 1 model.environments))
        (List.take 1 model.projects)


focused : Model -> Maybe Flag
focused model =
    case model.flags of
        Ready flags ->
            case model.focus of
                First ->
                    List.head flags

                Picked key ->
                    flags |> List.filter (\one -> one.key == key) |> List.head

        _ ->
            Nothing


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        linked =
            case model.flags of
                Ready flags ->
                    List.filter (\key -> key /= "") (List.map .issue flags)

                _ ->
                    []
    in
    Sub.batch
        ([ Launchdarkly.getProjectsFeed (Encode.object []) (\value -> GotProjects (Result.withDefault [] (Decode.decodeValue (Decode.field "items" (Decode.list (Decode.field "key" Decode.string))) value)))
         , Jira.getAccessibleAtlassianResourcesFeed (Encode.object [])
            (\value -> GotSites (Result.withDefault [] (Decode.decodeValue (Decode.list (Decode.field "id" Decode.string)) value)))
         ]
            ++ List.map
                (\cloud ->
                    Jira.searchJiraIssuesUsingJqlFeed
                        (Encode.object
                            [ ( "cloudId", Encode.string cloud )
                            , ( "jql"
                              , Encode.string
("key in (" ++ String.join ", " linked ++ ")")
                              )
                            , ( "fields", Encode.list Encode.string [ "summary", "status", "issuetype", "priority", "assignee" ] )
                            ]
                        )
                        (\value ->
                            GotIssues
                                (feed
                                    (Decode.field "issues"
                                        (Decode.list
                                            (Decode.map6 Issue
                                                (Decode.field "key" Decode.string)
                                                (Decode.at [ "fields", "issuetype", "name" ] Decode.string)
                                                (Decode.at [ "fields", "summary" ] Decode.string)
                                                (Decode.at [ "fields", "status", "name" ] Decode.string)
                                                (Decode.at [ "fields", "assignee" ] (Decode.nullable (Decode.field "displayName" Decode.string)) |> Decode.map (Maybe.withDefault "Unassigned"))
                                                (Decode.at [ "fields", "priority", "name" ] Decode.string)
                                            )
                                        )
                                    )
                                    value
                                )
                        )
                )
                (if List.isEmpty linked then
                    []

                 else
                    List.take 1 model.sites
                )
            ++ List.map
                (\project ->
                    Launchdarkly.getProjectsFeed (Encode.object [ ( "projectKey", Encode.string project ) ])
                        (\value -> GotEnvironments (Result.withDefault [] (Decode.decodeValue (Decode.field "environments" (Decode.list (Decode.field "key" Decode.string))) value)))
                )
                (List.take 1 model.projects)
            ++ List.concatMap
                (\scope ->
                    Launchdarkly.getFlagsFeed (Encode.object scope)
                        (\value -> GotKeys (Result.withDefault model.keys (Decode.decodeValue (Decode.field "items" (Decode.list (Decode.field "key" Decode.string))) value)))
                        :: List.map (\key -> Launchdarkly.getFlagsFeed (Encode.object (( "flagKey", Encode.string key ) :: scope)) (\value -> GotFlag (Decode.decodeValue flag value))) model.keys
                        ++ Maybe.withDefault []
                            (Maybe.map
                                (\one ->
                                    [ Launchdarkly.getFlagsFeed (Encode.object (( "flagKey", Encode.string one.key ) :: ( "includeDescription", Encode.bool True ) :: scope))
                                        (\value -> GotAbout (feed (Decode.field "description" Decode.string) value))
                                    ]
                                )
                                (focused model)
                            )
                )
                (scoped model)
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotFlags flags ->
            ( { model | flags = flags }, Cmd.none )

        GotSites sites ->
            ( { model | sites = sites }, Cmd.none )

        GotProjects projects ->
            ( { model | projects = projects }, Cmd.none )

        GotEnvironments environments ->
            ( { model | environments = environments }, Cmd.none )

        GotKeys keys ->
            ( { model | keys = keys }, Cmd.none )

        GotFlag (Ok one) ->
            let
                known =
                    case model.flags of
                        Ready flags ->
                            flags

                        _ ->
                            []

                merged =
                    if List.any (\other -> other.key == one.key) known then
                        List.map
                            (\other ->
                                if other.key == one.key then
                                    one

                                else
                                    other
                            )
                            known

                    else
                        known ++ [ one ]
            in
            ( { model | flags = Ready (List.concatMap (\key -> List.filter (\other -> other.key == key) merged) model.keys) }, Cmd.none )

        GotFlag (Err problem) ->
            ( { model | flags = Broken (Decode.errorToString problem) }, Cmd.none )

        GotIssues issues ->
            ( { model | issues = issues }, Cmd.none )

        GotAbout about ->
            ( { model | about = about }, Cmd.none )

        Pick key ->
            ( { model | focus = Picked key, about = Waiting }, Cmd.none )

        Run change ->
            ( { model | outcome = Asking change }
            , let
                scope =
                    Maybe.withDefault [] (List.head (scoped model))
              in
              Live.attempt (Ran change)
                (case change of
                    Flip key Widget.On ->
                        Launchdarkly.toggleFlag (Encode.object (scope ++ [ ( "flagKey", Encode.string key ), ( "on", Encode.bool True ) ]))

                    Flip key Widget.Off ->
                        Launchdarkly.toggleFlag (Encode.object (scope ++ [ ( "flagKey", Encode.string key ), ( "on", Encode.bool False ) ]))

                    Roll key percent ->
                        Launchdarkly.updateRollout
                            (Encode.object
                                (scope
                                    ++ [ ( "flagKey", Encode.string key )
                                       , ( "weights"
                                         , Encode.list identity
                                            [ Encode.object [ ( "variationIndex", Encode.int 0 ), ( "percent", Encode.int percent ) ]
                                            , Encode.object [ ( "variationIndex", Encode.int 1 ), ( "percent", Encode.int (100 - percent) ) ]
                                            ]
                                         )
                                       ]
                                )
                            )
                )
            )

        Ran change (Ok value) ->
            ( { model
                | outcome = Did change
                , flags =
                    case ( model.flags, Decode.decodeValue flag value ) of
                        ( Ready flags, Ok changed ) ->
                            Ready
                                (List.map
                                    (\one ->
                                        if one.key == changed.key then
                                            changed

                                        else
                                            one
                                    )
                                    flags
                                )

                        _ ->
                            model.flags
              }
            , Cmd.none
            )

        Ran change (Err why) ->
            ( { model | outcome = Refused change why }, Cmd.none )


shown : (a -> Widget.Widget Msg) -> Feed a -> Widget.Widget Msg
shown draw data =
    case data of
        Waiting ->
            Widget.skeleton 3

        Ready value ->
            draw value

        Broken why ->
            Widget.emptyState Widget.Unexpected "Could not read" why []


view : Model -> Widget.Widget Msg
view model =
    let
        described change =
            case change of
                Flip key Widget.On ->
                    "Turn on " ++ key

                Flip key Widget.Off ->
                    "Turn off " ++ key

                Roll key percent ->
                    "Roll out " ++ key ++ " to " ++ String.fromInt percent ++ " %"

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Asking change ->
                    [ Widget.loading Widget.Active (described change ++ ": waiting for confirmation") ]

                Did change ->
                    [ Widget.notification Widget.Success "LaunchDarkly" (described change ++ ": done") ]

                Refused change why ->
                    [ Widget.notification Widget.Error (described change) why ]

        linked one =
            case model.issues of
                Ready issues ->
                    issues |> List.filter (\issue -> issue.key == one.issue) |> List.head

                _ ->
                    Nothing

        rollout one =
            case one.state of
                Widget.Off ->
                    Widget.tag Widget.Gray "off"

                Widget.On ->
                    if one.rollout < 100 then
                        Widget.tag Widget.Purple (String.fromInt one.rollout ++ " %")

                    else
                        Widget.tag Widget.Green "100 %"

        counted flags pick =
            toFloat (List.length (List.filter pick flags))
    in
    Widget.screen "Flags"
        (Widget.page
            { title = "Feature flags"
            , subtitle = "LaunchDarkly · production"
            , actions = []
            , body =
                Widget.column
                    (outcome
                        ++ [ shown
                                (\flags ->
                                    Widget.dashboard
                                        [ Widget.metric "Flags" (toFloat (List.length flags))
                                        , Widget.metric "On for everyone" (counted flags (\one -> one.state == Widget.On && one.rollout == 100))
                                        , Widget.metric "Partial rollout" (counted flags (\one -> one.state == Widget.On && one.rollout < 100))
                                        , Widget.metric "Off" (counted flags (\one -> one.state == Widget.Off))
                                        ]
                                )
                                model.flags
                           , Widget.grid
                                [ ( 10
                                  , Widget.card "Flags"
                                        (shown
                                            (\flags ->
                                                Widget.table [ "", "Flag", "Rollout", "Issue", "Issue status", "Updated" ]
                                                    (List.map
                                                        (\one ->
                                                            [ Widget.toggle "" one.state (\state -> Run (Flip one.key state))
                                                            , Widget.column [ Widget.link one.name (Pick one.key), Widget.code one.key ]
                                                            , rollout one
                                                            , Widget.column
                                                                [ Widget.text one.issue
                                                                , linked one |> Maybe.map (\issue -> Widget.muted issue.summary) |> Maybe.withDefault (Widget.muted "")
                                                                ]
                                                            , linked one |> Maybe.map (\issue -> Widget.tag Widget.Blue issue.status) |> Maybe.withDefault (Widget.muted "—")
                                                            , Widget.muted one.updated
                                                            ]
                                                        )
                                                        flags
                                                    )
                                            )
                                            model.flags
                                        )
                                        []
                                  )
                                , ( 6
                                  , focused model
                                        |> Maybe.map
                                            (\one ->
                                                Widget.card one.name
                                                    (Widget.column
                                                        [ shown Widget.text model.about
                                                        , Widget.keyValue
                                                            [ ( "Key", one.key )
                                                            , ( "Rollout", String.fromInt one.rollout ++ " %" )
                                                            , ( "Owner", one.maintainer )
                                                            , ( "Updated", one.updated )
                                                            ]
                                                        , Widget.label ("Jira " ++ one.issue)
                                                        , linked one
                                                            |> Maybe.map
                                                                (\issue ->
                                                                    Widget.keyValue
                                                                        [ ( "Issue", issue.summary )
                                                                        , ( "Type", issue.kind )
                                                                        , ( "Status", issue.status )
                                                                        , ( "Assignee", issue.assignee )
                                                                        , ( "Priority", issue.priority )
                                                                        ]
                                                                )
                                                            |> Maybe.withDefault (Widget.emptyState Widget.NotFound one.issue "Issue is not in the sprint" [])
                                                        ]
                                                    )
                                                    [ Widget.toggle "Flag" one.state (\state -> Run (Flip one.key state))
                                                    , Widget.menuButton "Rollout"
                                                        (List.map (\percent -> ( String.fromInt percent ++ " %", Run (Roll one.key percent) )) [ 0, 10, 20, 50, 100 ])
                                                    ]
                                            )
                                        |> Maybe.withDefault (Widget.skeleton 6)
                                  )
                                ]
                           ]
                    )
            }
        )
