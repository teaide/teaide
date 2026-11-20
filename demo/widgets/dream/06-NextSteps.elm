module NextSteps exposing (main)

import Agents
import Feed exposing (Feed(..))
import HttpTools
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Ocaml
import Teaide
import Tests
import Widget
import Workspace


{-| Where a suggestion comes from, most urgent first.
-}
type Origin
    = BuildError
    | FailingTest
    | UntestedRoute
    | Marker


{-| A goal the project's own state suggests, with the place it is about.
-}
type alias Suggestion =
    { origin : Origin, goal : String, path : String, line : Int }


{-| What became of the goal the person handed over.
-}
type Handover
    = Quiet
    | Handing String
    | Started String String
    | Declined String String


type Model
    = Model { build : Feed (List Suggestion), tests : Feed (List Suggestion), routes : Feed (List Suggestion), markers : Feed (List Suggestion), handover : Handover }


type Msg
    = GotBuild Decode.Value
    | GotTests Decode.Value
    | GotRoutes Decode.Value
    | GotMarkers (Result String Decode.Value)
    | Hand Suggestion
    | Handed String (Result String Decode.Value)
    | Open String Int
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( Model { build = Waiting, tests = Waiting, routes = Waiting, markers = Waiting, handover = Quiet }
            , Live.attempt GotMarkers
                (Workspace.grep
                    (Encode.object
                        [ ( "pattern", Encode.string "\\b(FIXME|XXX)\\b" )
                        , ( "regex", Encode.bool True )
                        , ( "exclude", Encode.string "docs/**,*.md,*.html,*.js,*.css,Makefile" )
                        ]
                    )
                )
            )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Ocaml.ocamlProblemsFeed (Encode.object []) GotBuild
                    , Tests.testsResultsFeed (Encode.object [ ( "run", Encode.string "latest" ) ]) GotTests
                    , HttpTools.httpRouteTestsFeed (Encode.object []) GotRoutes
                    ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotBuild value ->
            let
                firstLine text =
                    Maybe.withDefault text (List.head (String.lines (String.trim text)))

                problem =
                    Decode.map4 (\path line severity message -> ( severity, Suggestion BuildError ("Fix the build error at " ++ path ++ ":" ++ String.fromInt line ++ ": " ++ firstLine message) path line ))
                        (Decode.field "path" Decode.string)
                        (Decode.field "line" Decode.int)
                        (Decode.field "severity" Decode.string)
                        (Decode.field "message" Decode.string)
            in
            ( Model { model | build = Feed.decode (Decode.field "problems" (Decode.map (List.filterMap (\( severity, found ) -> if severity == "error" then Just found else Nothing)) (Decode.list problem))) value }, Cmd.none )

        GotTests value ->
            let
                result =
                    Decode.map4 (\name status path line -> ( status, Suggestion FailingTest ("Make the failing test " ++ name ++ " pass") path line ))
                        (Decode.field "name" Decode.string)
                        (Decode.field "status" Decode.string)
                        (Decode.map (Maybe.withDefault "") (Decode.maybe (Decode.field "path" Decode.string)))
                        (Decode.map (Maybe.withDefault 1) (Decode.maybe (Decode.field "line" Decode.int)))

                failing =
                    Decode.field "results" (Decode.map (List.filterMap (\( status, found ) -> if status == "failed" then Just found else Nothing)) (Decode.list result))
            in
            ( Model { model | tests = Feed.decode (Decode.oneOf [ failing, Decode.succeed [] ]) value }, Cmd.none )

        GotRoutes value ->
            let
                route =
                    Decode.map5 (\method path file line tests -> ( tests, Suggestion UntestedRoute ("Add a test for " ++ method ++ " " ++ path ++ " in " ++ file) file line ))
                        (Decode.field "method" Decode.string)
                        (Decode.field "path" Decode.string)
                        (Decode.field "file" Decode.string)
                        (Decode.field "line" Decode.int)
                        (Decode.field "tests" (Decode.list Decode.value))

                untested =
                    Decode.map (List.filterMap (\( tests, found ) -> if List.isEmpty tests then Just found else Nothing)) (Decode.list route)
            in
            ( Model { model | routes = Feed.decode (Decode.field "routes" untested) value }, Cmd.none )

        GotMarkers (Ok value) ->
            let
                match path =
                    Decode.map3 (\line word after -> Suggestion Marker ("Resolve the " ++ word ++ " at " ++ path ++ ":" ++ String.fromInt line ++ ": " ++ String.trim after) path line)
                        (Decode.field "line" Decode.int)
                        (Decode.field "text" Decode.string)
                        (Decode.field "after" Decode.string)

                file =
                    Decode.field "path" Decode.string |> Decode.andThen (\path -> Decode.field "matches" (Decode.list (match path)))
            in
            ( Model { model | markers = Feed.decode (Decode.field "files" (Decode.map List.concat (Decode.list file))) value }, Cmd.none )

        GotMarkers (Err why) ->
            ( Model { model | markers = Refused (Encode.string why) }, Cmd.none )

        Hand suggestion ->
            ( Model { model | handover = Handing suggestion.goal }
            , Live.attempt (Handed suggestion.goal) (Agents.startGoal (Encode.object [ ( "text", Encode.string suggestion.goal ) ]))
            )

        Handed goal (Ok value) ->
            ( Model { model | handover = Started goal (Result.withDefault "" (Decode.decodeValue (Decode.field "goal" Decode.string) value)) }, Cmd.none )

        Handed goal (Err why) ->
            ( Model { model | handover = Declined goal why }, Cmd.none )

        Open path line ->
            ( Model model, Live.attempt Opened (Teaide.openFile (Encode.object [ ( "path", Encode.string path ), ( "line", Encode.int line ) ])) )

        Opened _ ->
            ( Model model, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        suggestions =
            List.concatMap (Feed.withDefault []) [ model.build, model.tests, model.markers, model.routes ]

        origin suggestion =
            case suggestion.origin of
                BuildError ->
                    Widget.tag Widget.Red "build error"

                FailingTest ->
                    Widget.tag Widget.Red "failing test"

                UntestedRoute ->
                    Widget.tag Widget.Magenta "untested route"

                Marker ->
                    Widget.tag Widget.WarmGray "FIXME"

        waiting =
            List.any
                (\feed ->
                    case feed of
                        Waiting ->
                            True

                        _ ->
                            False
                )
                [ model.build, model.routes, model.markers ]
    in
    Widget.panel "Next steps"
        [ Widget.muted "Goals the project suggests from its build, its tests, its untested routes and its FIXMEs. Give one to the agents: you confirm it first."
        , case model.handover of
            Quiet ->
                Widget.none

            Handing goal ->
                Widget.loading Widget.Active ("Waiting for you to allow: " ++ goal)

            Started goal id ->
                Widget.notification Widget.Success "The agents took the goal" (goal ++ " (" ++ id ++ "). Follow it on the Agents page.")

            Declined goal why ->
                Widget.notification Widget.Warning "The goal did not start" (goal ++ ": " ++ why)
        , case ( suggestions, waiting ) of
            ( [], True ) ->
                Widget.skeleton 5

            ( [], False ) ->
                Widget.emptyState Widget.NoData "Nothing to suggest" "The build passes, no test fails, every route has a test and there is no FIXME." []

            _ ->
                Widget.table [ "From", "Goal", "Where", "" ]
                    (List.map
                        (\suggestion ->
                            [ origin suggestion
                            , Widget.text suggestion.goal
                            , Widget.link (suggestion.path ++ ":" ++ String.fromInt suggestion.line) (Open suggestion.path suggestion.line)
                            , Widget.button "Give to agents" (Hand suggestion)
                            ]
                        )
                        suggestions
                    )
        ]
