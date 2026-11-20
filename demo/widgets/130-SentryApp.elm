module SentryApp exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Sentry
import Teaide
import Widget


{-| The organization every Sentry call names.
-}
type alias Org =
    { slug : String, region : String }


{-| Whether a frame is the project's own code or a library's.
-}
type Origin
    = App
    | Library


type alias Frame =
    { file : String, function : String, line : Int, column : Int, origin : Origin, code : String, before : List String, after : List String }


{-| Where an issue stands.
-}
type Status
    = Unresolved
    | Resolved
    | Ignored
    | Elsewhere String


type alias Commit =
    { id : String, message : String, author : String }


type alias Ticket =
    { name : String, url : String }


type alias Detail =
    { id : String
    , title : String
    , culprit : String
    , status : Status
    , substatus : Maybe String
    , assignee : Maybe String
    , events : Int
    , users : Int
    , firstSeen : String
    , lastSeen : String
    , url : String
    , kind : String
    , value : String
    , frames : List Frame
    , request : String
    , tags : List ( String, String )
    , user : String
    , cause : Maybe String
    , suspect : Maybe Commit
    , tickets : List Ticket
    , related : List String
    }


type alias Event =
    { id : String, time : String, user : String, tags : List ( String, String ) }


type alias Count =
    { value : String, count : Int }


type alias Tag =
    { key : String, total : Int, values : List Count }


type alias Activity =
    { kind : String, author : String, time : String, text : Maybe String }


type alias Summary =
    { id : String, title : String, status : Status, substatus : Maybe String, events : Int, users : Int, assignee : Maybe String, lastSeen : String, culprit : String }


{-| What the Issues tab shows: the stream, or one issue picked from it.
-}
type Place
    = Stream
    | Inside String


{-| What the person asked Sentry to do with the issue.
-}
type Change
    = Resolve
    | ResolveNext
    | Ignore String
    | Reopen
    | Assign String
    | Prioritize String
    | Comment String


{-| The last change and how it ended.
-}
type Outcome
    = Quiet
    | Asking Change
    | Did Change
    | Refused Change String


{-| Which part of the issue page is shown.
-}
type Section
    = DetailsTab
    | EventsTab
    | TagsTab
    | ActivityTab


{-| Whether the last file the person opened from a frame reached the Code screen.
-}
type Jump
    = Steady
    | Unopened String String


type alias Model =
    { org : Feed.Feed Org
    , me : Feed.Feed String
    , teams : Feed.Feed (List String)
    , place : Place
    , issues : Feed.Feed (List Summary)
    , volume : Feed.Feed (List Widget.Point)
    , search : String
    , state : String
    , order : String
    , detail : Feed.Feed Detail
    , events : Feed.Feed (List Event)
    , series : Feed.Feed (List Widget.Point)
    , tags : List ( String, Feed.Feed Tag )
    , activity : Feed.Feed (List Activity)
    , query : String
    , outcome : Outcome
    , jumped : Jump
    , section : Section
    }


type Msg
    = GotOrg Json.Decode.Value
    | GotMe Json.Decode.Value
    | GotTeams Json.Decode.Value
    | GotIssues Json.Decode.Value
    | GotVolume Json.Decode.Value
    | Search String
    | State String
    | Order String
    | Pick String
    | Back
    | GotDetail Json.Decode.Value
    | GotEvents Json.Decode.Value
    | GotSeries Json.Decode.Value
    | GotTag String Json.Decode.Value
    | GotActivity Json.Decode.Value
    | Filter String
    | Run Change
    | Ran Change (Result String Json.Decode.Value)
    | Open String Int Int
    | Opened String (Result String Json.Decode.Value)
    | Show String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { org = Feed.Waiting
              , me = Feed.Waiting
              , teams = Feed.Waiting
              , place = Stream
              , issues = Feed.Waiting
              , volume = Feed.Waiting
              , search = ""
              , state = "Unresolved"
              , order = "Last seen"
              , detail = Feed.Waiting
              , events = Feed.Waiting
              , series = Feed.Waiting
              , tags = []
              , activity = Feed.Waiting
              , query = ""
              , outcome = Quiet
              , jumped = Steady
              , section = DetailsTab
              }
            , Cmd.none
            )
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


text : String -> Json.Decode.Decoder String
text key =
    optional key (Json.Decode.map (Maybe.withDefault "") (Json.Decode.nullable Json.Decode.string)) ""


pairs : Json.Decode.Decoder (List ( String, String ))
pairs =
    Json.Decode.list (Json.Decode.map2 Tuple.pair (Json.Decode.field "key" Json.Decode.string) (text "value"))


located : Org -> List ( String, Json.Encode.Value ) -> Json.Encode.Value
located org fields =
    Json.Encode.object ([ ( "organizationSlug", Json.Encode.string org.slug ), ( "regionUrl", Json.Encode.string org.region ) ] ++ fields)


focused : Model -> Maybe ( Org, String )
focused model =
    case ( model.org, model.place ) of
        ( Feed.Ready org, Inside id ) ->
            Just ( org, id )

        _ ->
            Nothing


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
    let
        orgs =
            Sentry.findOrganizationsFeed (Json.Encode.object []) GotOrg

        listed =
            case model.org of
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
                    , Sentry.whoamiFeed (Json.Encode.object []) GotMe
                    , Sentry.findTeamsFeed (located org []) GotTeams
                    ]

                _ ->
                    []

        issue =
            focused model
                |> Maybe.map
                    (\( org, id ) ->
                        [ Sentry.getIssueDetailsFeed (located org [ ( "issueId", Json.Encode.string id ) ]) GotDetail
                        , Sentry.searchIssueEventsFeed (located org [ ( "issueId", Json.Encode.string id ), ( "query", Json.Encode.string model.query ), ( "limit", Json.Encode.int 50 ) ]) GotEvents
                        , Sentry.searchErrorsFeed (located org [ ( "query", Json.Encode.string ("issue:" ++ id ++ " errors per hour") ), ( "period", Json.Encode.string "24h" ) ]) GotSeries
                        , Sentry.getIssueActivityFeed (located org [ ( "issueId", Json.Encode.string id ), ( "includeComments", Json.Encode.bool True ) ]) GotActivity
                        ]
                            ++ (case model.detail of
                                    Feed.Ready detail ->
                                        List.map
                                            (\( key, _ ) -> Sentry.getIssueTagValuesFeed (located org [ ( "issueId", Json.Encode.string id ), ( "tagKey", Json.Encode.string key ) ]) (GotTag key))
                                            detail.tags

                                    _ ->
                                        []
                               )
                    )
                |> Maybe.withDefault []
    in
    Sub.batch (orgs :: listed ++ issue)


status : Json.Decode.Decoder Status
status =
    Json.Decode.map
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


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        detailDecoder =
            let
                frame =
                    Json.Decode.succeed Frame
                        |> with (text "filename")
                        |> with (text "function")
                        |> with (optional "lineNo" Json.Decode.int 0)
                        |> with (optional "colNo" Json.Decode.int 0)
                        |> with
                            (optional "inApp"
                                (Json.Decode.map
                                    (\inApp ->
                                        if inApp then
                                            App

                                        else
                                            Library
                                    )
                                    Json.Decode.bool
                                )
                                Library
                            )
                        |> with (text "contextLine")
                        |> with (optional "preContext" (Json.Decode.list Json.Decode.string) [])
                        |> with (optional "postContext" (Json.Decode.list Json.Decode.string) [])

                issue key decoder =
                    Json.Decode.at [ "issue", key ] decoder

                exception =
                    Json.Decode.at [ "event", "exceptions" ] (Json.Decode.nullable (Json.Decode.list (Json.Decode.map3 (\kind value frames -> { kind = kind, value = value, frames = frames }) (text "type") (text "value") (optional "stacktrace" (Json.Decode.nullable (Json.Decode.field "frames" (Json.Decode.list frame))) Nothing |> Json.Decode.map (Maybe.withDefault [])))))
                        |> Json.Decode.map (Maybe.andThen List.head)
            in
            Json.Decode.succeed Detail
                |> with (issue "shortId" Json.Decode.string)
                |> with (issue "title" Json.Decode.string)
                |> with (Json.Decode.field "issue" (text "culprit"))
                |> with (issue "status" (Json.Decode.oneOf [ status, Json.Decode.succeed (Elsewhere "unknown") ]))
                |> with (issue "substatus" (Json.Decode.nullable Json.Decode.string))
                |> with (issue "assignedTo" (Json.Decode.nullable Json.Decode.string))
                |> with (issue "occurrences" (Json.Decode.map (Maybe.withDefault 0) (Json.Decode.nullable Json.Decode.int)))
                |> with (issue "usersImpacted" (Json.Decode.map (Maybe.withDefault 0) (Json.Decode.nullable Json.Decode.int)))
                |> with (Json.Decode.field "issue" (text "firstSeen"))
                |> with (Json.Decode.field "issue" (text "lastSeen"))
                |> with (issue "url" Json.Decode.string)
                |> with (Json.Decode.map (Maybe.map .kind >> Maybe.withDefault "") exception)
                |> with (Json.Decode.map (Maybe.map .value >> Maybe.withDefault "") exception)
                |> with (Json.Decode.map (Maybe.map .frames >> Maybe.withDefault []) exception)
                |> with (Json.Decode.at [ "event", "request" ] (Json.Decode.nullable (Json.Decode.map2 (\method url -> method ++ " " ++ url) (text "method") (text "url"))) |> Json.Decode.map (Maybe.withDefault ""))
                |> with (Json.Decode.at [ "event", "tags" ] pairs)
                |> with (Json.Decode.at [ "event", "user" ] (Json.Decode.nullable (Json.Decode.map2 (\name mail -> String.trim (name ++ " " ++ mail)) (text "name") (text "email"))) |> Json.Decode.map (Maybe.withDefault ""))
                |> with (optional "seer" (Json.Decode.nullable (Json.Decode.field "rootCause" (Json.Decode.nullable Json.Decode.string)) |> Json.Decode.map (Maybe.andThen identity)) Nothing)
                |> with (optional "suspectCommit" (Json.Decode.nullable (Json.Decode.map3 Commit (Json.Decode.field "id" Json.Decode.string) (text "message") (text "author"))) Nothing)
                |> with (optional "externalIssues" (Json.Decode.nullable (Json.Decode.list (Json.Decode.map2 Ticket (Json.Decode.field "displayName" Json.Decode.string) (Json.Decode.field "webUrl" Json.Decode.string)))) Nothing |> Json.Decode.map (Maybe.withDefault []))
                |> with (optional "relatedIssues" (Json.Decode.field "issues" (Json.Decode.list (Json.Decode.field "shortId" Json.Decode.string))) [])
    in
        case msg of
            GotOrg value ->
                ( { model | org = Feed.decode (Json.Decode.field "organizations" (Json.Decode.index 0 (Json.Decode.map2 Org (Json.Decode.field "slug" Json.Decode.string) (text "regionUrl")))) value }, Cmd.none )

            GotMe value ->
                ( { model | me = Feed.decode (Json.Decode.at [ "user", "id" ] Json.Decode.string) value }, Cmd.none )

            GotTeams value ->
                ( { model | teams = Feed.decode (Json.Decode.field "teams" (Json.Decode.list (Json.Decode.field "slug" Json.Decode.string))) value }, Cmd.none )

            GotIssues value ->
                ( { model
                    | issues =
                        Feed.decode
                            (Json.Decode.field "issues"
                                (Json.Decode.list
                                    (Json.Decode.succeed Summary
                                        |> with (Json.Decode.field "shortId" Json.Decode.string)
                                        |> with (Json.Decode.field "title" Json.Decode.string)
                                        |> with (Json.Decode.field "status" status)
                                        |> with (optional "substatus" (Json.Decode.nullable Json.Decode.string) Nothing)
                                        |> with (Json.Decode.field "occurrences" Json.Decode.int)
                                        |> with (Json.Decode.field "usersImpacted" Json.Decode.int)
                                        |> with (optional "assignedTo" (Json.Decode.nullable Json.Decode.string) Nothing)
                                        |> with (text "lastSeen")
                                        |> with (text "culprit")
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

            Pick id ->
                ( { model | place = Inside id, detail = Feed.Waiting, events = Feed.Waiting, series = Feed.Waiting, tags = [], activity = Feed.Waiting, query = "", outcome = Quiet, jumped = Steady, section = DetailsTab }, Cmd.none )

            Back ->
                ( { model | place = Stream, outcome = Quiet }, Cmd.none )

            GotDetail value ->
                ( { model | detail = Feed.decode detailDecoder value }, Cmd.none )

            GotEvents value ->
                ( { model
                    | events =
                        Feed.decode
                            (Json.Decode.field "events"
                                (Json.Decode.list
                                    (Json.Decode.map4 Event
                                        (Json.Decode.field "id" Json.Decode.string)
                                        (text "dateCreated")
                                        (optional "user" (Json.Decode.nullable (Json.Decode.oneOf [ Json.Decode.field "email" Json.Decode.string, Json.Decode.field "name" Json.Decode.string ])) Nothing |> Json.Decode.map (Maybe.withDefault ""))
                                        (optional "tags" pairs [])
                                    )
                                )
                            )
                            value
                  }
                , Cmd.none
                )

            GotSeries value ->
                ( { model
                    | series =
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

            GotTag key value ->
                ( { model
                    | tags =
                        ( key
                        , Feed.decode
                            (Json.Decode.field "tag"
                                (Json.Decode.map3 Tag
                                    (Json.Decode.field "key" Json.Decode.string)
                                    (Json.Decode.field "totalValues" Json.Decode.int)
                                    (Json.Decode.field "topValues" (Json.Decode.list (Json.Decode.map2 Count (text "value") (Json.Decode.field "count" Json.Decode.int))))
                                )
                            )
                            value
                        )
                            :: List.filter (\( known, _ ) -> known /= key) model.tags
                  }
                , Cmd.none
                )

            GotActivity value ->
                ( { model
                    | activity =
                        Feed.decode
                            (Json.Decode.field "activity"
                                (Json.Decode.list
                                    (Json.Decode.map4 Activity
                                        (Json.Decode.field "type" Json.Decode.string)
                                        (text "author")
                                        (text "dateCreated")
                                        (optional "text" (Json.Decode.nullable Json.Decode.string) Nothing)
                                    )
                                )
                            )
                            value
                  }
                , Cmd.none
                )

            Filter query ->
                ( { model | query = query }, Cmd.none )

            Run change ->
                case focused model of
                    Just ( org, id ) ->
                        ( { model | outcome = Asking change }
                        , Live.attempt (Ran change)
                            (case change of
                                Comment said ->
                                    Sentry.addIssueNote (located org [ ( "issueId", Json.Encode.string id ), ( "text", Json.Encode.string said ) ])

                                _ ->
                                    Sentry.updateIssue
                                        (located org
                                            (( "issueId", Json.Encode.string id )
                                                :: (case change of
                                                        Resolve ->
                                                            [ ( "status", Json.Encode.string "resolved" ) ]

                                                        ResolveNext ->
                                                            [ ( "status", Json.Encode.string "resolvedInNextRelease" ) ]

                                                        Ignore "forDuration" ->
                                                            [ ( "status", Json.Encode.string "ignored" ), ( "ignoreMode", Json.Encode.string "forDuration" ), ( "ignoreDurationMinutes", Json.Encode.int 60 ) ]

                                                        Ignore mode ->
                                                            [ ( "status", Json.Encode.string "ignored" ), ( "ignoreMode", Json.Encode.string mode ) ]

                                                        Reopen ->
                                                            [ ( "status", Json.Encode.string "unresolved" ) ]

                                                        Assign "" ->
                                                            [ ( "assignedTo", Json.Encode.null ) ]

                                                        Assign who ->
                                                            [ ( "assignedTo", Json.Encode.string who ) ]

                                                        Prioritize level ->
                                                            [ ( "priority", Json.Encode.string level ) ]

                                                        Comment _ ->
                                                            []
                                                   )
                                            )
                                        )
                            )
                        )

                    Nothing ->
                        ( model, Cmd.none )

            Ran change (Ok _) ->
                ( { model | outcome = Did change }, Cmd.none )

            Ran change (Err why) ->
                ( { model | outcome = Refused change why }, Cmd.none )

            Open path line column ->
                ( model
                , Live.attempt (Opened path)
                    (Teaide.openFile (Json.Encode.object [ ( "path", Json.Encode.string path ), ( "line", Json.Encode.int line ), ( "column", Json.Encode.int column ) ]))
                )

            Opened _ (Ok _) ->
                ( { model | jumped = Steady }, Cmd.none )

            Opened path (Err why) ->
                ( { model | jumped = Unopened path why }, Cmd.none )

            Show label ->
                ( { model
                    | section =
                        case label of
                            "Events" ->
                                EventsTab

                            "Tags" ->
                                TagsTab

                            "Activity" ->
                                ActivityTab

                            _ ->
                                DetailsTab
                  }
                , Cmd.none
                )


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


when : String -> String
when iso =
    String.replace "T" " " (String.left 16 iso) ++ " UTC"


view : Model -> Widget.Widget Msg
view model =
    let
        stream =
            let
                statusTag one =
                    case one.status of
                        Unresolved ->
                            Widget.tag Widget.Red (one.substatus |> Maybe.withDefault "unresolved")

                        Resolved ->
                            Widget.tag Widget.Green "resolved"

                        Ignored ->
                            Widget.tag Widget.Gray "ignored"

                        Elsewhere other ->
                            Widget.tag Widget.CoolGray other

                listed =
                    Feed.withDefault [] model.issues
            in
            Widget.column
                [ Widget.toolbar
                    [ Widget.search "Search issues, e.g. level:error release:latest posts" Search
                    , Widget.dropdown "Status" (List.map Tuple.first states) model.state State
                    , Widget.dropdown "Sort by" (List.map Tuple.first orders) model.order Order
                    ]
                , Widget.dashboard
                    [ Widget.metric "Issues shown" (toFloat (List.length listed))
                    , Widget.metric "Events in these issues" (toFloat (List.sum (List.map .events listed)))
                    , Widget.metric "Users affected" (toFloat (List.sum (List.map .users listed)))
                    , Widget.metric "Events, last 24 h" (Feed.withDefault [] model.volume |> List.map .value |> List.sum)
                    ]
                , Widget.card "Events per hour, last 24 hours" (shown (Widget.chart Widget.BarChart "events") model.volume) []
                , shown
                    (\found ->
                        if List.isEmpty found then
                            Widget.emptyState Widget.NotFound "No issues match" "Try another status or search." []

                        else
                            Widget.table [ "Issue", "Title", "Status", "Events", "Users", "Assignee", "Last seen" ]
                                (List.map
                                    (\one ->
                                        [ Widget.link one.id (Pick one.id)
                                        , Widget.column [ Widget.text one.title, Widget.muted one.culprit ]
                                        , statusTag one
                                        , Widget.text (String.fromInt one.events)
                                        , Widget.text (String.fromInt one.users)
                                        , Widget.muted (one.assignee |> Maybe.withDefault "Unassigned")
                                        , Widget.muted (when one.lastSeen)
                                        ]
                                    )
                                    found
                                )
                    )
                    model.issues
                ]

        page detail =
            let
                described change =
                    case change of
                        Resolve ->
                            "Resolve " ++ detail.id

                        ResolveNext ->
                            "Resolve " ++ detail.id ++ " in the next release"

                        Ignore mode ->
                            "Ignore " ++ detail.id ++ " (" ++ mode ++ ")"

                        Reopen ->
                            "Reopen " ++ detail.id

                        Assign "" ->
                            "Unassign " ++ detail.id

                        Assign who ->
                            "Assign " ++ detail.id ++ " to " ++ who

                        Prioritize level ->
                            "Set " ++ detail.id ++ " to " ++ level ++ " priority"

                        Comment _ ->
                            "Comment on " ++ detail.id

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

                jump =
                    case model.jumped of
                        Steady ->
                            []

                        Unopened path why ->
                            [ Widget.notification Widget.Error ("Could not open " ++ path) why ]

                statusTag =
                    case detail.status of
                        Unresolved ->
                            Widget.tag Widget.Red ("Unresolved" ++ (detail.substatus |> Maybe.map (\sub -> " · " ++ sub) |> Maybe.withDefault ""))

                        Resolved ->
                            Widget.tag Widget.Green "Resolved"

                        Ignored ->
                            Widget.tag Widget.Gray "Ignored"

                        Elsewhere other ->
                            Widget.tag Widget.CoolGray other

                triage =
                    case detail.status of
                        Unresolved ->
                            [ Widget.button "Resolve" (Run Resolve)
                            , Widget.menuButton "More"
                                [ ( "Resolve in the next release", Run ResolveNext )
                                , ( "Ignore until escalating", Run (Ignore "untilEscalating") )
                                , ( "Ignore for an hour", Run (Ignore "forDuration") )
                                , ( "Ignore forever", Run (Ignore "forever") )
                                ]
                            ]

                        _ ->
                            [ Widget.button "Reopen" (Run Reopen) ]

                assignees =
                    ( "Unassigned", "" )
                        :: (case model.me of
                                Feed.Ready id ->
                                    [ ( "Me", "user:" ++ id ) ]

                                _ ->
                                    []
                           )
                        ++ List.map (\slug -> ( "#" ++ slug, "team:" ++ slug )) (Feed.withDefault [] model.teams)

                assignment =
                    Widget.dropdown "Assignee"
                        (List.map Tuple.first assignees ++ (detail.assignee |> Maybe.map List.singleton |> Maybe.withDefault [] |> List.filter (\name -> not (List.member name (List.map Tuple.first assignees)))))
                        (detail.assignee |> Maybe.withDefault "Unassigned")
                        (\picked -> Run (Assign (assignees |> List.filter (\( label, _ ) -> label == picked) |> List.head |> Maybe.map Tuple.second |> Maybe.withDefault "")))

                newest =
                    List.reverse detail.frames

                crashing =
                    newest |> List.filter (\one -> one.origin == App) |> List.head

                place one =
                    one.file ++ ":" ++ String.fromInt one.line

                context one =
                    let
                        numbered start lines =
                            List.indexedMap (\i line -> String.padLeft 4 ' ' (String.fromInt (start + i)) ++ "    " ++ line) lines
                    in
                    String.join "\n"
                        (numbered (one.line - List.length one.before) one.before
                            ++ [ String.padLeft 4 ' ' (String.fromInt one.line) ++ "  → " ++ one.code ]
                            ++ numbered (one.line + 1) one.after
                        )

                trace =
                    Widget.column
                        ([ Widget.notification Widget.Error detail.kind detail.value ]
                            ++ (crashing
                                    |> Maybe.map (\one -> [ Widget.line [ Widget.link (place one) (Open one.file one.line one.column), Widget.muted ("in " ++ one.function) ], Widget.code (context one) ])
                                    |> Maybe.withDefault []
                               )
                            ++ [ Widget.structuredList [ "Frame", "Function", "" ]
                                    (List.map
                                        (\one ->
                                            case one.origin of
                                                App ->
                                                    [ Widget.link (place one) (Open one.file one.line one.column), Widget.text one.function, Widget.tag Widget.Blue "In app" ]

                                                Library ->
                                                    [ Widget.muted (place one), Widget.muted one.function, Widget.tag Widget.Gray "Library" ]
                                        )
                                        newest
                                    )
                               ]
                        )

                details =
                    Widget.grid
                        [ ( 11, Widget.card "Stack trace" trace [ Widget.muted "Most recent call first" ] )
                        , ( 5
                          , Widget.column
                                ([ Widget.card "Issue"
                                    (Widget.keyValue
                                        [ ( "Events", String.fromInt detail.events )
                                        , ( "Users", String.fromInt detail.users )
                                        , ( "First seen", when detail.firstSeen )
                                        , ( "Last seen", when detail.lastSeen )
                                        , ( "Request", detail.request )
                                        , ( "Latest user", detail.user )
                                        ]
                                    )
                                    []
                                 ]
                                    ++ (detail.cause |> Maybe.map (\cause -> [ Widget.card "Seer root cause" (Widget.text cause) [] ]) |> Maybe.withDefault [])
                                    ++ (detail.suspect
                                            |> Maybe.map (\commit -> [ Widget.card "Suspect commit" (Widget.column [ Widget.text commit.message, Widget.line [ Widget.code (String.left 7 commit.id), Widget.muted commit.author ] ]) [] ])
                                            |> Maybe.withDefault []
                                       )
                                    ++ (if List.isEmpty detail.tickets && List.isEmpty detail.related then
                                            []

                                        else
                                            [ Widget.card "Linked"
                                                (Widget.column (List.map (\ticket -> Widget.externalLink ticket.name ticket.url) detail.tickets ++ List.map (\other -> Widget.line [ Widget.tag Widget.Purple "Similar", Widget.text other ]) detail.related))
                                                []
                                            ]
                                       )
                                )
                          )
                        ]

                events =
                    Widget.column
                        [ Widget.card "Events per hour, last 24 hours" (shown (Widget.chart Widget.BarChart "events") model.series) []
                        , Widget.search "Filter events, e.g. environment:production" Filter
                        , shown
                            (\list ->
                                Widget.table [ "Event", "Time", "User", "Environment", "Release", "Browser" ]
                                    (List.map
                                        (\one ->
                                            let
                                                tag key =
                                                    one.tags |> List.filter (\( name, _ ) -> name == key) |> List.head |> Maybe.map Tuple.second |> Maybe.withDefault ""
                                            in
                                            [ Widget.code (String.left 8 one.id), Widget.muted (when one.time), Widget.text one.user, Widget.text (tag "environment"), Widget.text (tag "release"), Widget.muted (tag "browser") ]
                                        )
                                        list
                                    )
                            )
                            model.events
                        ]

                tags =
                    Widget.grid
                        (List.map
                            (\( key, _ ) ->
                                ( 8
                                , Widget.card key
                                    (model.tags
                                        |> List.filter (\( known, _ ) -> known == key)
                                        |> List.head
                                        |> Maybe.map Tuple.second
                                        |> Maybe.withDefault Feed.Waiting
                                        |> shown (\tag -> Widget.column (List.map (\one -> Widget.progress (one.value ++ " · " ++ String.fromInt (one.count * 100 // max 1 tag.total) ++ "%") one.count tag.total) tag.values))
                                    )
                                    []
                                )
                            )
                            detail.tags
                        )

                activity =
                    Widget.column
                        [ Widget.textArea "Add a comment" (\said -> Run (Comment said))
                        , Widget.muted "⌘ Enter posts the comment"
                        , shown
                            (\entries ->
                                Widget.feed
                                    (List.map
                                        (\entry ->
                                            { title =
                                                entry.author
                                                    ++ (case entry.kind of
                                                            "note" ->
                                                                " commented"

                                                            "assigned" ->
                                                                " assigned it"

                                                            "unassigned" ->
                                                                " unassigned it"

                                                            "set_resolved" ->
                                                                " resolved it"

                                                            "set_resolved_in_release" ->
                                                                " resolved it in a release"

                                                            "set_unresolved" ->
                                                                " reopened it"

                                                            "set_ignored" ->
                                                                " ignored it"

                                                            "set_priority" ->
                                                                " changed the priority"

                                                            "first_seen" ->
                                                                ": first seen"

                                                            other ->
                                                                ": " ++ other
                                                       )
                                            , text = Maybe.withDefault "" entry.text
                                            , meta = when entry.time
                                            }
                                        )
                                        entries
                                    )
                            )
                            model.activity
                        ]
            in
            Widget.column
                (Widget.column (banner ++ jump)
                    :: [ Widget.heading detail.title
                       , Widget.line [ statusTag, Widget.muted detail.culprit ]
                       , Widget.toolbar (triage ++ [ assignment, Widget.dropdown "Priority" [ "high", "medium", "low" ] "" (\level -> Run (Prioritize level)) ])
                       , Widget.tabNav [ "Details", "Events", "Tags", "Activity" ]
                            (case model.section of
                                DetailsTab ->
                                    "Details"

                                EventsTab ->
                                    "Events"

                                TagsTab ->
                                    "Tags"

                                ActivityTab ->
                                    "Activity"
                            )
                            Show
                       , case model.section of
                            DetailsTab ->
                                details

                            EventsTab ->
                                events

                            TagsTab ->
                                tags

                            ActivityTab ->
                                activity
                       ]
                )


        issues =
            case model.place of
                Stream ->
                    stream

                Inside id ->
                    Widget.column
                        [ Widget.breadcrumb [ ( "Issues", Back ), ( id, Pick id ) ]
                        , shown page model.detail
                        ]
    in
    Widget.screen "Sentry"
        (Widget.page
            { title = "Sentry"
            , subtitle =
                case model.org of
                    Feed.Ready org ->
                        org.slug ++ " · " ++ org.region

                    _ ->
                        "Errors, releases and their triage"
            , actions = []
            , body = Widget.tabs [ ( "Issues", issues ), ( "Releases", Widget.embed "SentryReleases" ) ]
            }
        )