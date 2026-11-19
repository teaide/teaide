module SentryReleases exposing (main)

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


{-| Where a release got to: deployed to an environment, or only built.
-}
type Reach
    = Deployed String String
    | Built


type alias Release =
    { version : String, created : String, released : Maybe String, newIssues : Int, commit : String, reach : Reach }


type alias Deploy =
    { environment : String, started : String, finished : String }


type alias Commit =
    { id : String, message : String, author : String }


type alias Detail =
    { version : String, url : String, deploys : List Deploy, commits : List Commit }


type alias Issue =
    { id : String, title : String, status : String, events : Int }


{-| Which release the detail shows: the newest, or one the person picked.
-}
type Focus
    = Newest
    | Picked String


type alias Model =
    { org : Feed.Feed Org
    , releases : Feed.Feed (List Release)
    , focus : Focus
    , detail : Feed.Feed Detail
    , issues : Feed.Feed (List Issue)
    }


type Msg
    = GotOrg Json.Decode.Value
    | GotReleases Json.Decode.Value
    | GotDetail Json.Decode.Value
    | GotIssues Json.Decode.Value
    | Pick String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { org = Feed.Waiting, releases = Feed.Waiting, focus = Newest, detail = Feed.Waiting, issues = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


text : String -> Json.Decode.Decoder String
text key =
    Json.Decode.oneOf [ Json.Decode.field key (Json.Decode.map (Maybe.withDefault "") (Json.Decode.nullable Json.Decode.string)), Json.Decode.succeed "" ]


located : Org -> List ( String, Json.Encode.Value ) -> Json.Encode.Value
located org fields =
    Json.Encode.object ([ ( "organizationSlug", Json.Encode.string org.slug ), ( "regionUrl", Json.Encode.string org.region ) ] ++ fields)


focused : Model -> Maybe String
focused model =
    case model.focus of
        Picked version ->
            Just version

        Newest ->
            Feed.withDefault [] model.releases |> List.head |> Maybe.map .version


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Sentry.findOrganizationsFeed (Json.Encode.object []) GotOrg
            :: (case model.org of
                    Feed.Ready org ->
                        Sentry.findReleasesFeed (located org []) GotReleases
                            :: (focused model
                                    |> Maybe.map
                                        (\version ->
                                            [ Sentry.getReleaseDetailsFeed
                                                (located org [ ( "releaseVersion", Json.Encode.string version ), ( "includeDeploys", Json.Encode.bool True ), ( "includeCommits", Json.Encode.bool True ) ])
                                                GotDetail
                                            , Sentry.searchIssuesFeed (located org [ ( "query", Json.Encode.string ("release:" ++ version) ), ( "sort", Json.Encode.string "freq" ), ( "limit", Json.Encode.int 25 ) ]) GotIssues
                                            ]
                                        )
                                    |> Maybe.withDefault []
                               )

                    _ ->
                        []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotOrg value ->
            ( { model | org = Feed.decode (Json.Decode.field "organizations" (Json.Decode.index 0 (Json.Decode.map2 Org (Json.Decode.field "slug" Json.Decode.string) (text "regionUrl")))) value }, Cmd.none )

        GotReleases value ->
            ( { model
                | releases =
                    Feed.decode
                        (Json.Decode.field "releases"
                            (Json.Decode.list
                                (Json.Decode.map6 Release
                                    (Json.Decode.field "version" Json.Decode.string)
                                    (text "dateCreated")
                                    (Json.Decode.oneOf [ Json.Decode.field "dateReleased" (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ])
                                    (Json.Decode.field "newIssues" Json.Decode.int)
                                    (Json.Decode.oneOf [ Json.Decode.field "lastCommit" (Json.Decode.nullable (text "message")) |> Json.Decode.map (Maybe.withDefault ""), Json.Decode.succeed "" ])
                                    (Json.Decode.oneOf
                                        [ Json.Decode.field "lastDeploy" (Json.Decode.nullable (Json.Decode.map2 Deployed (text "environment") (text "dateFinished")))
                                            |> Json.Decode.map (Maybe.withDefault Built)
                                        , Json.Decode.succeed Built
                                        ]
                                    )
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotDetail value ->
            ( { model
                | detail =
                    Feed.decode
                        (Json.Decode.map4 Detail
                            (Json.Decode.at [ "release", "version" ] Json.Decode.string)
                            (Json.Decode.at [ "release", "url" ] Json.Decode.string)
                            (Json.Decode.field "deploys" (Json.Decode.nullable (Json.Decode.list (Json.Decode.map3 Deploy (text "environment") (text "dateStarted") (text "dateFinished")))) |> Json.Decode.map (Maybe.withDefault []))
                            (Json.Decode.field "commits" (Json.Decode.nullable (Json.Decode.list (Json.Decode.map3 Commit (Json.Decode.field "id" Json.Decode.string) (text "message") (text "author")))) |> Json.Decode.map (Maybe.withDefault []))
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
                            (Json.Decode.list (Json.Decode.map4 Issue (Json.Decode.field "shortId" Json.Decode.string) (Json.Decode.field "title" Json.Decode.string) (Json.Decode.field "status" Json.Decode.string) (Json.Decode.field "occurrences" Json.Decode.int)))
                        )
                        value
              }
            , Cmd.none
            )

        Pick version ->
            ( { model | focus = Picked version, detail = Feed.Waiting, issues = Feed.Waiting }, Cmd.none )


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
    String.replace "T" " " (String.left 16 iso)


view : Model -> Widget.Widget Msg
view model =
    let
        list releases =
            Widget.column
                [ Widget.chart Widget.BarChart "new issues" (List.reverse (List.map (\one -> { group = "new issues", key = one.version, value = toFloat one.newIssues }) releases))
                , Widget.structuredList [ "Release", "Created", "New issues", "Reached" ]
                    (List.map
                        (\one ->
                            [ Widget.link one.version (Pick one.version)
                            , Widget.muted (when one.created)
                            , Widget.text (String.fromInt one.newIssues)
                            , case one.reach of
                                Deployed environment _ ->
                                    Widget.tag
                                        (if environment == "production" then
                                            Widget.Green

                                         else
                                            Widget.Blue
                                        )
                                        environment

                                Built ->
                                    Widget.tag Widget.Gray "not deployed"
                            ]
                        )
                        releases
                    )
                ]

        chosen =
            Feed.withDefault [] model.releases |> List.filter (\one -> Just one.version == focused model) |> List.head

        detail found =
            Widget.column
                [ Widget.heading found.version
                , chosen
                    |> Maybe.map
                        (\one ->
                            Widget.keyValue
                                [ ( "Created", when one.created )
                                , ( "Released", one.released |> Maybe.map when |> Maybe.withDefault "not in production" )
                                , ( "New issues", String.fromInt one.newIssues )
                                ]
                        )
                    |> Maybe.withDefault Widget.none
                , Widget.externalLink "Open in Sentry" found.url
                , Widget.tabs
                    [ ( "Issues"
                      , shown
                            (\issues ->
                                if List.isEmpty issues then
                                    Widget.emptyState Widget.NoData "No issues" "No events from this release." []

                                else
                                    Widget.table [ "Issue", "Title", "Status", "Events" ] (List.map (\one -> [ Widget.toned Widget.Accent one.id, Widget.text one.title, Widget.tag Widget.Gray one.status, Widget.text (String.fromInt one.events) ]) issues)
                            )
                            model.issues
                      )
                    , ( "Deploys"
                      , if List.isEmpty found.deploys then
                            Widget.muted "Never deployed"

                        else
                            Widget.timeline (List.map (\one -> { label = one.environment, note = when one.started ++ " → " ++ when one.finished, step = Widget.Complete }) found.deploys)
                      )
                    , ( "Commits", Widget.structuredList [ "Commit", "Message", "Author" ] (List.map (\one -> [ Widget.code (String.left 7 one.id), Widget.text one.message, Widget.muted one.author ]) found.commits) )
                    ]
                ]
    in
    Widget.panel "Sentry releases"
        [ shown
            (\releases ->
                if List.isEmpty releases then
                    Widget.emptyState Widget.NoData "No releases" "Sentry has no releases for this organization." []

                else
                    Widget.masterDetail (list releases) (shown detail model.detail)
            )
            model.releases
        ]
