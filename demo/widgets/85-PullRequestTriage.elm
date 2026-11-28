module PullRequestTriage exposing (main)

{-| One pull request across three integrations: GitHub (the pull request, its files and checks), Sentry (the errors it names, and whether it touches their stack frames) and the project's tests (the suites that cover its files, with a run).
-}

import Bus
import Feed exposing (Feed(..))
import Git
import Github
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Sentry
import Tests
import Widget


type alias Pull =
    { number : Int, title : String, body : String, head : String }


type alias Crash =
    { id : String, title : String, events : Int, users : Int, frames : List ( String, Int ) }


type alias Suite =
    { id : String, path : String, tests : Int }


type alias Model =
    { repo : Maybe ( String, String )
    , pulls : Feed (List Pull)
    , chosen : Maybe Int
    , files : Feed (List String)
    , checks : Feed (List ( String, String ))
    , sentryOrg : Feed String
    , known : Feed (List String)
    , crashes : List Crash
    , suites : Feed (List Suite)
    , ran : String
    }


type Msg
    = GotRemotes Decode.Value
    | GotPulls Decode.Value
    | GotFiles Decode.Value
    | GotChecks Decode.Value
    | GotSentryOrg Decode.Value
    | GotKnown Decode.Value
    | GotCrash Decode.Value
    | GotSuites Decode.Value
    | Picked String
    | RunTests String
    | Ran (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { repo = Nothing, pulls = Waiting, chosen = Nothing, files = Waiting, checks = Waiting, sentryOrg = Waiting, known = Waiting, crashes = [], suites = Waiting, ran = "" }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


shown : Model -> Maybe Int
shown model =
    case ( model.chosen, model.pulls, model.known ) of
        ( Just n, _, _ ) ->
            Just n

        ( Nothing, Ready _, Waiting ) ->
            Nothing

        ( Nothing, Ready all, known ) ->
            Maybe.map .number (List.head (List.filter (\p -> List.any (\id -> String.contains id p.body) (Feed.withDefault [] known)) all ++ all))

        _ ->
            Nothing


mentioned : Model -> List String
mentioned model =
    case ( model.pulls, shown model ) of
        ( Ready pulls, Just n ) ->
            let
                body =
                    pulls |> List.filter (\p -> p.number == n) |> List.map (\p -> p.title ++ " " ++ p.body) |> String.join " "
            in
            List.filter (\id -> String.contains id body) (Feed.withDefault [] model.known)

        _ ->
            []


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        repoArgs ( owner, name ) fields =
            Encode.object ([ ( "owner", Encode.string owner ), ( "repo", Encode.string name ) ] ++ fields)
    in
    Sub.batch
        ([ Git.gitRemotesFeed (Encode.object []) GotRemotes
         , Sentry.findOrganizationsFeed (Encode.object []) GotSentryOrg
         , Tests.testsDiscoverFeed (Encode.object []) GotSuites
         ]
            ++ (case model.repo of
                    Just repo ->
                        Github.listPullRequestsFeed (repoArgs repo [ ( "state", Encode.string "open" ) ]) GotPulls
                            :: (case shown model of
                                    Just n ->
                                        [ Github.pullRequestReadFeed (repoArgs repo [ ( "method", Encode.string "get_files" ), ( "pullNumber", Encode.int n ) ]) GotFiles
                                        , Github.pullRequestReadFeed (repoArgs repo [ ( "method", Encode.string "get_check_runs" ), ( "pullNumber", Encode.int n ) ]) GotChecks
                                        ]

                                    Nothing ->
                                        []
                               )

                    Nothing ->
                        []
               )
            ++ (case model.sentryOrg of
                    Ready org ->
                        Sentry.searchIssuesFeed (Encode.object [ ( "organizationSlug", Encode.string org ), ( "query", Encode.string "is:unresolved" ), ( "limit", Encode.int 25 ) ]) GotKnown
                            :: List.map (\id -> Sentry.getIssueDetailsFeed (Encode.object [ ( "organizationSlug", Encode.string org ), ( "issueId", Encode.string id ) ]) GotCrash) (mentioned model)

                    _ ->
                        []
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotRemotes value ->
            let
                parsed url =
                    case String.split "/" (Maybe.withDefault "" (List.head (List.drop 1 (String.split "github.com" url)))) |> List.filter (\p -> p /= "" && p /= ":") of
                        owner :: name :: _ ->
                            Just ( String.replace ":" "" owner, String.replace ".git" "" name )

                        _ ->
                            Nothing
            in
            ( { model | repo = Decode.decodeValue (Decode.field "remotes" (Decode.list (Decode.field "url" Decode.string))) value |> Result.withDefault [] |> List.filterMap parsed |> List.head }, Cmd.none )

        GotPulls value ->
            let
                pulls =
                    Feed.decode (Decode.list (Decode.map4 Pull (Decode.field "number" Decode.int) (Decode.field "title" Decode.string) (Decode.oneOf [ Decode.field "body" Decode.string, Decode.succeed "" ]) (Decode.at [ "head", "ref" ] Decode.string))) value
            in
            ( { model | pulls = pulls }, Cmd.none )

        GotFiles value ->
            ( { model | files = Feed.decode (Decode.list (Decode.field "filename" Decode.string)) value }, Cmd.none )

        GotChecks value ->
            ( { model | checks = Feed.decode (Decode.oneOf [ Decode.field "check_runs" (Decode.list (Decode.map2 Tuple.pair (Decode.field "name" Decode.string) (Decode.oneOf [ Decode.field "conclusion" Decode.string, Decode.field "status" Decode.string ]))), Decode.succeed [] ]) value }, Cmd.none )

        GotSentryOrg value ->
            ( { model | sentryOrg = Feed.decode (Decode.field "organizations" (Decode.index 0 (Decode.field "slug" Decode.string))) value }, Cmd.none )

        GotKnown value ->
            ( { model | known = Feed.decode (Decode.field "issues" (Decode.list (Decode.field "shortId" Decode.string))) value }, Cmd.none )

        GotCrash value ->
            case
                Decode.decodeValue
                    (Decode.map5 Crash
                        (Decode.at [ "issue", "shortId" ] Decode.string)
                        (Decode.at [ "issue", "title" ] Decode.string)
                        (Decode.at [ "issue", "occurrences" ] Decode.int)
                        (Decode.at [ "issue", "usersImpacted" ] Decode.int)
                        (Decode.at [ "event", "exceptions" ]
                            (Decode.index 0
                                (Decode.at [ "stacktrace", "frames" ]
                                    (Decode.map List.reverse (Decode.list (Decode.map2 Tuple.pair (Decode.field "filename" Decode.string) (Decode.field "lineNo" Decode.int))))
                                )
                            )
                        )
                    )
                    value
            of
                Ok crash ->
                    ( { model | crashes = crash :: List.filter (\c -> c.id /= crash.id) model.crashes }, Cmd.none )

                Err _ ->
                    ( model, Cmd.none )

        GotSuites value ->
            ( { model | suites = Feed.decode (Decode.field "suites" (Decode.list (Decode.map3 Suite (Decode.field "id" Decode.string) (Decode.field "path" Decode.string) (Decode.map List.length (Decode.field "tests" (Decode.list Decode.value)))))) value }, Cmd.none )

        Picked label ->
            ( { model | chosen = String.toInt (String.dropLeft 1 (Maybe.withDefault "" (List.head (String.words label)))), files = Waiting, checks = Waiting, crashes = [] }, Cmd.none )

        RunTests path ->
            ( { model | ran = "Running tests in " ++ path }, Live.attempt Ran (Tests.testsRun (Encode.object [ ( "path", Encode.string path ) ])) )

        Ran result ->
            ( { model | ran = Result.withDefault "Could not start the tests" (Result.map (\_ -> "Tests started: see the Test Explorer") result) }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        files =
            Feed.withDefault [] model.files

        folders =
            files |> List.map (\path -> String.join "/" (List.reverse (List.drop 1 (List.reverse (String.split "/" path)))))

        pulls =
            Feed.withDefault [] model.pulls

        label p =
            "#" ++ String.fromInt p.number ++ " " ++ p.title

        picked =
            List.head (List.filter (\p -> Just p.number == shown model) pulls)

        crashes =
            List.filter (\c -> List.member c.id (mentioned model)) model.crashes

        touched crash =
            List.filter (\( file, _ ) -> List.member file files) crash.frames

        sentry =
            if List.isEmpty (mentioned model) then
                Widget.muted "The pull request names no Sentry issue."

            else
                Widget.table [ "Issue and its crash site in this PR", "Events", "Users" ]
                    (List.map
                        (\crash ->
                            [ Widget.column
                                [ Widget.line [ Widget.tag Widget.Red crash.id, Widget.text crash.title ]
                                , case touched crash of
                                    ( file, line ) :: _ ->
                                        Widget.line [ Widget.tag Widget.Green "Touched", Widget.muted ("line " ++ String.fromInt line ++ " of " ++ file) ]

                                    [] ->
                                        Widget.tag Widget.Gray "Not touched"
                                ]
                            , Widget.text (String.fromInt crash.events)
                            , Widget.text (String.fromInt crash.users)
                            ]
                        )
                        crashes
                    )

        covering =
            Feed.withDefault [] model.suites |> List.filter (\s -> List.any (\folder -> folder /= "" && String.startsWith folder s.path) folders || List.member s.path files)

        tests =
            Widget.column
                [ Widget.label "CI checks on GitHub"
                , case model.checks of
                    Ready [] ->
                        Widget.muted "No checks ran on the head commit."

                    Ready checks ->
                        Widget.statusList
                            (List.map
                                (\( name, state ) ->
                                    { label = name
                                    , state =
                                        case state of
                                            "success" ->
                                                Bus.Done

                                            "failure" ->
                                                Bus.Failed

                                            _ ->
                                                Bus.Running
                                    , note = state
                                    }
                                )
                                checks
                            )

                    _ ->
                        Widget.skeleton 2
                , Widget.label "Local suites covering the changed files"
                , if List.isEmpty covering then
                    Widget.muted "No local test suite sits next to these files."

                  else
                    Widget.table [ "Suite", "Tests", "" ] (List.map (\s -> [ Widget.code s.path, Widget.text (String.fromInt s.tests), Widget.button "Run" (RunTests s.path) ]) covering)
                , if model.ran == "" then
                    Widget.none

                  else
                    Widget.muted model.ran
                ]
        failingChecks =
            List.length (List.filter (\( _, state ) -> state == "failure") (Feed.withDefault [] model.checks))

        figures =
            Widget.column
                [ Widget.tonedStat Widget.Normal "open pull requests" (String.fromInt (List.length pulls))
                , Widget.muted (Maybe.withDefault "None open" (Maybe.map label picked))
                ]

        crashFrame =
            Widget.column
                (Widget.label "Sentry issues it names"
                    :: (if List.isEmpty crashes then
                            [ Widget.muted "None" ]

                        else
                            List.map (\crash -> Widget.muted (crash.title ++ " · " ++ String.fromInt crash.events ++ " events")) (List.take 2 crashes)
                       )
                )

        checksFrame =
            Widget.column
                [ Widget.tonedStat
                    (if failingChecks > 0 then
                        Widget.Danger

                     else
                        Widget.Good
                    )
                    "checks failing"
                    (String.fromInt failingChecks)
                , Widget.muted (String.fromInt (List.length (Feed.withDefault [] model.checks)) ++ " checks on the head commit")
                ]

        pullFrames =
            List.map (\pull -> Widget.column [ Widget.label (label pull), Widget.muted pull.head ]) (List.take 3 pulls)
    in
    Widget.liveTile
        { badge =
            if List.isEmpty pulls then
                Nothing

            else
                Just (List.length pulls)
        , faces =
            [ ( Widget.Small, [ figures ] )
            , ( Widget.Medium, [ figures, checksFrame ] )
            , ( Widget.Wide, figures :: crashFrame :: checksFrame :: pullFrames )
            , ( Widget.Large, [ Widget.column (figures :: crashFrame :: [ checksFrame ]) ] )
            ]
        }
    <|
    Widget.panel "PR × Sentry × tests"
        [ case model.pulls of
            Waiting ->
                Widget.skeleton 3

            Ready [] ->
                Widget.emptyState Widget.NoData "No open pull requests" "Nothing to triage." []

            Ready _ ->
                Widget.dropdown "Pull request" (List.map label pulls) (Maybe.withDefault "" (Maybe.map label picked)) Picked

            Refused error ->
                Widget.notification Widget.Error "GitHub refused" (Encode.encode 0 error)

            Garbled report ->
                Widget.notification Widget.Error "GitHub answered something else" report
        , Widget.line (Widget.muted "Changed files" :: List.map Widget.code files)
        , Widget.grid [ ( 8, Widget.card "Sentry" sentry [] ), ( 8, Widget.card "Tests" tests [] ) ]
        ]
