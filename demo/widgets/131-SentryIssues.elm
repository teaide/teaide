module SentryIssues exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Sentry
import Widget


{-| The organization every Sentry call names.
-}
type alias Org =
    { slug : String, region : String }


{-| Where an issue stands.
-}
type Status
    = Unresolved
    | Resolved
    | Ignored
    | Elsewhere String


type alias Summary =
    { id : String, title : String, status : Status, substatus : Maybe String, events : Int, users : Int, assignee : Maybe String, lastSeen : String, culprit : String }


{-| What the person asked Sentry to do with one issue of the stream.
-}
type Change
    = Resolve String
    | Ignore String
    | Reopen String


{-| The last change and how it ended.
-}
type Outcome
    = Quiet
    | Asking Change
    | Did Change
    | Refused Change String


type alias Model =
    { org : Feed.Feed Org
    , issues : Feed.Feed (List Summary)
    , volume : Feed.Feed (List Widget.Point)
    , search : String
    , state : String
    , order : String
    , outcome : Outcome
    }


type Msg
    = GotOrg Json.Decode.Value
    | GotIssues Json.Decode.Value
    | GotVolume Json.Decode.Value
    | Search String
    | State String
    | Order String
    | Run Change
    | Ran Change (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { org = Feed.Waiting, issues = Feed.Waiting, volume = Feed.Waiting, search = "", state = "Unresolved", order = "Last seen", outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


with : Json.Decode.Decoder a -> Json.Decode.Decoder (a -> b) -> Json.Decode.Decoder b
with field decoder =
    Json.Decode.map2 (|>) field decoder


optional : String -> Json.Decode.Decoder a -> a -> Json.Decode.Decoder a
optional key decoder fallback =
    Json.Decode.oneOf [ Json.Decode.field key decoder, Json.Decode.succeed fallback ]


located : Org -> List ( String, Json.Encode.Value ) -> Json.Encode.Value
located org fields =
    Json.Encode.object ([ ( "organizationSlug", Json.Encode.string org.slug ), ( "regionUrl", Json.Encode.string org.region ) ] ++ fields)


states : List ( String, String )
states =
    [ ( "Unresolved", "is:unresolved" ), ( "Resolved", "is:resolved" ), ( "Ignored", "is:ignored" ), ( "Assigned to me", "is:unresolved assigned:me" ), ( "All", "" ) ]


orders : List ( String, String )
orders =
    [ ( "Last seen", "date" ), ( "Events", "freq" ), ( "Users", "user" ), ( "First seen", "new" ), ( "Recommended", "recommended" ) ]


chosen : List ( String, String ) -> String -> String
chosen options label =
    options |> List.filter (\( name, _ ) -> name == label) |> List.head |> Maybe.map Tuple.second |> Maybe.withDefault ""


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Sentry.findOrganizationsFeed (Json.Encode.object []) GotOrg
            :: (case model.org of
                    Feed.Ready org ->
                        [ Sentry.searchIssuesFeed
                            (located org
                                [ ( "query", Json.Encode.string (String.trim (chosen states model.state ++ " " ++ model.search)) )
                                , ( "sort", Json.Encode.string (chosen orders model.order) )
                                , ( "limit", Json.Encode.int 25 )
                                ]
                            )
                            GotIssues
                        , Sentry.searchErrorsFeed (located org [ ( "query", Json.Encode.string "errors per hour" ), ( "period", Json.Encode.string "24h" ) ]) GotVolume
                        ]

                    _ ->
                        []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotOrg value ->
            ( { model
                | org =
                    Feed.decode
                        (Json.Decode.field "organizations"
                            (Json.Decode.index 0
                                (Json.Decode.map2 Org
                                    (Json.Decode.field "slug" Json.Decode.string)
                                    (optional "regionUrl" (Json.Decode.map (Maybe.withDefault "") (Json.Decode.nullable Json.Decode.string)) "")
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotIssues value ->
            ( { model
                | issues =
                    Feed.decode
                        (Json.Decode.field "issues"
                            (Json.Decode.list
                                (Json.Decode.succeed Summary
                                    |> with (Json.Decode.field "shortId" Json.Decode.string)
                                    |> with (Json.Decode.field "title" Json.Decode.string)
                                    |> with
                                        (Json.Decode.field "status"
                                            (Json.Decode.map
                                                (\name ->
                                                    case name of
                                                        "unresolved" ->
                                                            Unresolved

                                                        "resolved" ->
                                                            Resolved

                                                        "ignored" ->
                                                            Ignored

                                                        other ->
                                                            Elsewhere other
                                                )
                                                Json.Decode.string
                                            )
                                        )
                                    |> with (optional "substatus" (Json.Decode.nullable Json.Decode.string) Nothing)
                                    |> with (Json.Decode.field "occurrences" Json.Decode.int)
                                    |> with (Json.Decode.field "usersImpacted" Json.Decode.int)
                                    |> with (optional "assignedTo" (Json.Decode.nullable Json.Decode.string) Nothing)
                                    |> with (optional "lastSeen" (Json.Decode.map (Maybe.withDefault "") (Json.Decode.nullable Json.Decode.string)) "")
                                    |> with (optional "culprit" (Json.Decode.map (Maybe.withDefault "") (Json.Decode.nullable Json.Decode.string)) "")
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotVolume value ->
            ( { model
                | volume =
                    Feed.decode
                        (Json.Decode.at [ "timeSeries", "buckets" ]
                            (Json.Decode.list
                                (Json.Decode.map2 (\time count -> { group = "events", key = String.slice 11 16 time, value = count })
                                    (Json.Decode.field "time" Json.Decode.string)
                                    (Json.Decode.field "value" Json.Decode.float)
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Search words ->
            ( { model | search = words, issues = Feed.Waiting }, Cmd.none )

        State label ->
            ( { model | state = label, issues = Feed.Waiting }, Cmd.none )

        Order label ->
            ( { model | order = label, issues = Feed.Waiting }, Cmd.none )

        Run change ->
            case model.org of
                Feed.Ready org ->
                    ( { model | outcome = Asking change }
                    , Live.attempt (Ran change)
                        (Sentry.updateIssue
                            (located org
                                (case change of
                                    Resolve id ->
                                        [ ( "issueId", Json.Encode.string id ), ( "status", Json.Encode.string "resolved" ) ]

                                    Ignore id ->
                                        [ ( "issueId", Json.Encode.string id ), ( "status", Json.Encode.string "ignored" ), ( "ignoreMode", Json.Encode.string "untilEscalating" ) ]

                                    Reopen id ->
                                        [ ( "issueId", Json.Encode.string id ), ( "status", Json.Encode.string "unresolved" ) ]
                                )
                            )
                        )
                    )

                _ ->
                    ( model, Cmd.none )

        Ran change (Ok _) ->
            ( { model | outcome = Did change }, Cmd.none )

        Ran change (Err why) ->
            ( { model | outcome = Refused change why }, Cmd.none )


shown : (a -> Widget.Widget Msg) -> Feed.Feed a -> Widget.Widget Msg
shown draw feed =
    case feed of
        Feed.Waiting ->
            Widget.skeleton 3

        Feed.Ready value ->
            draw value

        Feed.Refused error ->
            Widget.notification Widget.Error "Sentry refused" (Json.Encode.encode 0 error)

        Feed.Garbled report ->
            Widget.notification Widget.Error "Sentry answered something unexpected" report


view : Model -> Widget.Widget Msg
view model =
    let
        described change =
            case change of
                Resolve id ->
                    "Resolve " ++ id

                Ignore id ->
                    "Ignore " ++ id

                Reopen id ->
                    "Reopen " ++ id

        banner =
            case model.outcome of
                Quiet ->
                    []

                Asking change ->
                    [ Widget.loading Widget.Active (described change) ]

                Did change ->
                    [ Widget.notification Widget.Success "Sentry" (described change ++ ": done") ]

                Refused change why ->
                    [ Widget.notification Widget.Error (described change ++ " was refused") why ]

        row one =
            let
                ( tag, actions ) =
                    case one.status of
                        Unresolved ->
                            ( Widget.tag Widget.Red (one.substatus |> Maybe.withDefault "unresolved"), [ Widget.button "Resolve" (Run (Resolve one.id)), Widget.button "Ignore" (Run (Ignore one.id)) ] )

                        Resolved ->
                            ( Widget.tag Widget.Green "resolved", [ Widget.button "Reopen" (Run (Reopen one.id)) ] )

                        Ignored ->
                            ( Widget.tag Widget.Gray "ignored", [ Widget.button "Reopen" (Run (Reopen one.id)) ] )

                        Elsewhere other ->
                            ( Widget.tag Widget.CoolGray other, [] )
            in
            [ Widget.toned Widget.Accent one.id
            , Widget.column [ Widget.text one.title, Widget.muted one.culprit ]
            , tag
            , Widget.text (String.fromInt one.events)
            , Widget.text (String.fromInt one.users)
            , Widget.muted (one.assignee |> Maybe.withDefault "Unassigned")
            , Widget.line actions
            ]
        open =
            case model.issues of
                Feed.Ready found ->
                    List.filter (\one -> one.status == Unresolved) found

                _ ->
                    []

        events =
            List.foldl (\one sum -> sum + one.events) 0 open

        figures =
            Widget.column [ Widget.tonedStat Widget.Danger "unresolved" (String.fromInt (List.length open)), Widget.muted (String.fromInt events ++ " events") ]

        issueFrames per =
            List.filter (not << List.isEmpty) (List.map (\at -> List.take per (List.drop (per * at) open)) [ 0, 1, 2 ])
                |> List.map (\chunk -> Widget.column (List.map (\one -> Widget.column [ Widget.label one.title, Widget.muted (one.culprit ++ " · " ++ String.fromInt one.events ++ " events") ]) chunk))
    in
    Widget.liveTile
        { badge =
            if List.isEmpty open then
                Nothing

            else
                Just (List.length open)
        , faces =
            [ ( Widget.Small, [ figures ] )
            , ( Widget.Medium, [ figures ] )
            , ( Widget.Wide, figures :: issueFrames 1 )
            , ( Widget.Large, figures :: issueFrames 3 )
            ]
        }
    <|
    Widget.panel "Sentry issues"
        (Widget.column banner
            :: [ Widget.toolbar
                    [ Widget.search "Search issues, e.g. level:error posts" Search
                    , Widget.dropdown "Status" (List.map Tuple.first states) model.state State
                    , Widget.dropdown "Sort by" (List.map Tuple.first orders) model.order Order
                    ]
               , shown (Widget.chart Widget.BarChart "events per hour") model.volume
               , shown
                    (\found ->
                        if List.isEmpty found then
                            Widget.emptyState Widget.NotFound "No issues match" "Try another status or search." []

                        else
                            Widget.table [ "Issue", "Title", "Status", "Events", "Users", "Assignee", "" ] (List.map row found)
                    )
                    model.issues
               ]
        )
