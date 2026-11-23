module Welcome exposing (main)

{-| A newcomer's Welcome screen: who they are in the organization, their way in as the journal tells it (joined, toured the codebase, asked the mentor, got access, started a goal, accepted a change, saw it merged), the toolchain the project runs in, the access they can ask for, and the time from joining to their first merged change next to the team's.
-}

import Action exposing (Action(..), Ref(..))
import Bus
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Ocaml
import Onboarding
import Widget


{-| One step of the way in, and when it was reached, if it was.
-}
type alias Reached =
    { step : String, at : Maybe Float }


{-| A hire's time to their first merged change.
-}
type alias Hire =
    { name : String, seconds : Float }


type alias Progress =
    { name : String, role : String, team : String, steps : List Reached, merged : Maybe { seconds : Float, commit : String }, hires : List Hire, median : Maybe Float }


{-| A capability the person may ask for, who approves it, and who granted it if anyone did.
-}
type alias Capability =
    { capability : String, title : String, approvers : List String, granted : Maybe String }


{-| Where one of the person's access requests stands.
-}
type Standing
    = Waiting
    | Granted String
    | Denied String String


type alias Request =
    { capability : String, standing : Standing }


{-| Whether the project's toolchain is there: its source and the tools found, or the tools missing.
-}
type Toolchain
    = Ready String (List String)
    | Missing (List String)


{-| What became of the last request the person sent.
-}
type Sent
    = Quiet
    | Sending String
    | Refused String


type Model
    = Model { progress : Feed Progress, capabilities : Feed (List Capability), requests : Feed (List Request), toolchain : Feed Toolchain, sent : Sent }


type Msg
    = GotProgress Decode.Value
    | GotPeople Decode.Value
    | GotAccess Decode.Value
    | GotToolchain (Result String Decode.Value)
    | Ask String String
    | Asked String (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { progress = Feed.Waiting, capabilities = Feed.Waiting, requests = Feed.Waiting, toolchain = Feed.Waiting, sent = Quiet }, Live.attempt GotToolchain (Ocaml.ocamlToolchain (Encode.object [])) )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Onboarding.progressFeed (Encode.object []) GotProgress
                    , Onboarding.peopleFeed (Encode.object []) GotPeople
                    , Onboarding.accessFeed (Encode.object []) GotAccess
                    ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotProgress value ->
            let
                reached =
                    Decode.map2 Reached (Decode.field "step" Decode.string) (Decode.field "at" (Decode.nullable Decode.float))

                merged =
                    Decode.nullable (Decode.map2 (\seconds commit -> { seconds = seconds, commit = commit }) (Decode.field "seconds" Decode.float) (Decode.field "commit" Decode.string))

                hire =
                    Decode.map2 Hire (Decode.field "name" Decode.string) (Decode.field "seconds" Decode.float)

                progress =
                    Decode.map7 Progress
                        (Decode.field "name" Decode.string)
                        (Decode.field "role" Decode.string)
                        (Decode.field "team" Decode.string)
                        (Decode.field "steps" (Decode.list reached))
                        (Decode.field "first_merge" merged)
                        (Decode.field "hires" (Decode.list hire))
                        (Decode.field "median_seconds" (Decode.nullable Decode.float))
            in
            ( Model { model | progress = Feed.decode progress value }, Cmd.none )

        GotPeople value ->
            let
                capability =
                    Decode.map4 Capability
                        (Decode.field "capability" Decode.string)
                        (Decode.field "title" Decode.string)
                        (Decode.field "approvers" (Decode.list Decode.string))
                        (Decode.field "granted" (Decode.nullable Decode.string))
            in
            ( Model { model | capabilities = Feed.decode (Decode.field "capabilities" (Decode.list capability)) value }, Cmd.none )

        GotAccess value ->
            let
                standing =
                    Decode.field "state" Decode.string
                        |> Decode.andThen
                            (\state ->
                                case state of
                                    "granted" ->
                                        Decode.map Granted (Decode.field "by" Decode.string)

                                    "denied" ->
                                        Decode.map2 Denied (Decode.field "by" Decode.string) (Decode.field "note" Decode.string)

                                    _ ->
                                        Decode.succeed Waiting
                            )

                request =
                    Decode.map2 Request (Decode.field "capability" Decode.string) standing
            in
            ( Model { model | requests = Feed.decode (Decode.field "requests" (Decode.list request)) value }, Cmd.none )

        GotToolchain (Ok value) ->
            let
                tool =
                    Decode.map2 Tuple.pair (Decode.field "name" Decode.string) (Decode.field "state" Decode.string)

                chain =
                    Decode.map2
                        (\source tools ->
                            case List.filter (\( _, state ) -> state /= "found") tools of
                                [] ->
                                    Ready source (List.map Tuple.first tools)

                                missing ->
                                    Missing (List.map Tuple.first missing)
                        )
                        (Decode.oneOf [ Decode.at [ "source", "switch" ] Decode.string, Decode.succeed "the environment TeaIDE started in" ])
                        (Decode.field "tools" (Decode.list tool))
            in
            ( Model { model | toolchain = Feed.decode chain value }, Cmd.none )

        GotToolchain (Err why) ->
            ( Model { model | toolchain = Feed.Refused (Encode.string why) }, Cmd.none )

        Ask capability reason ->
            ( Model { model | sent = Sending capability }
            , Live.attempt (Asked capability) (Onboarding.requestAccess (Encode.object [ ( "capability", Encode.string capability ), ( "reason", Encode.string reason ) ]))
            )

        Asked _ (Ok _) ->
            ( Model { model | sent = Quiet }, Cmd.none )

        Asked capability (Err why) ->
            ( Model { model | sent = Refused (capability ++ ": " ++ why) }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        duration seconds =
            if seconds < 60 then
                String.fromInt (round seconds) ++ " s"

            else if seconds < 3600 then
                String.fromInt (floor (seconds / 60)) ++ " min " ++ String.fromInt (modBy 60 (round seconds)) ++ " s"

            else if seconds < 172800 then
                String.fromInt (floor (seconds / 3600)) ++ " h " ++ String.fromInt (modBy 60 (floor (seconds / 60))) ++ " min"

            else
                String.fromInt (floor (seconds / 86400)) ++ " days"

        titles =
            [ ( "joined", "Joined the team" )
            , ( "toured", "Toured the codebase" )
            , ( "asked", "Asked the mentor" )
            , ( "allowed", "Got access to what the work needs" )
            , ( "started", "Started a first goal" )
            , ( "accepted", "Accepted a change" )
            , ( "merged", "Saw it merged" )
            ]

        since progress at =
            case List.head (List.filterMap .at (List.filter (\reached -> reached.step == "joined") progress.steps)) of
                Just joined ->
                    "after " ++ duration (at - joined)

                Nothing ->
                    ""

        checklist progress =
            let
                next =
                    List.head (List.filter (\reached -> reached.at == Nothing) progress.steps)
            in
            Widget.statusList
                (List.map
                    (\reached ->
                        { label = Maybe.withDefault reached.step (List.head (List.filterMap (\( step, title ) -> if step == reached.step then Just title else Nothing) titles))
                        , state =
                            case reached.at of
                                Just _ ->
                                    Bus.Done

                                Nothing ->
                                    if Maybe.map .step next == Just reached.step then
                                        Bus.NeedsYou

                                    else
                                        Bus.Queued
                        , note = Maybe.withDefault "" (Maybe.map (since progress) reached.at)
                        }
                    )
                    progress.steps
                )

        metric progress =
            Widget.column
                [ case progress.merged of
                    Just merged ->
                        Widget.tonedStat Widget.Good "Your time to a first merged change" (duration merged.seconds)

                    Nothing ->
                        Widget.stat "Your time to a first merged change" "not merged yet"
                , case progress.median of
                    Just median ->
                        Widget.stat "The team's median" (duration median ++ " over " ++ String.fromInt (List.length progress.hires) ++ " hires")

                    Nothing ->
                        Widget.muted "No hire of the team has a time yet."
                , Widget.muted (Maybe.withDefault "From the journal: from joining the team to the first change merged into a goal branch." (Maybe.map (\merged -> "Merged as " ++ String.left 8 merged.commit ++ ", from the journal.") progress.merged))
                ]

        failed title feed =
            case feed of
                Feed.Refused error ->
                    Widget.notification Widget.Error title (Result.withDefault (Encode.encode 0 error) (Decode.decodeValue Decode.string error))

                Feed.Garbled report ->
                    Widget.notification Widget.Error title report

                Feed.Waiting ->
                    Widget.skeleton 3

                Feed.Ready _ ->
                    Widget.none

        toolchain =
            case model.toolchain of
                Feed.Ready (Ready source tools) ->
                    Widget.column [ Widget.status Bus.Done ("Ready: " ++ source), Widget.muted (String.join ", " tools ++ " found; nothing to install.") ]

                Feed.Ready (Missing tools) ->
                    Widget.column [ Widget.status Bus.Failed ("Missing: " ++ String.join ", " tools), Widget.muted "Run demo/projects/dream-setup.sh once, or open a terminal and install them into the project's switch." ]

                other ->
                    failed "The toolchain was not read" other

        requested capability =
            List.head (List.filter (\request -> request.capability == capability) (Feed.withDefault [] model.requests))

        access =
            case model.capabilities of
                Feed.Ready capabilities ->
                    Widget.column
                        (List.map
                            (\capability ->
                                case ( capability.granted, Maybe.map .standing (requested capability.capability) ) of
                                    ( Just by, _ ) ->
                                        Widget.status Bus.Done (capability.title ++ ": granted by " ++ by)

                                    ( Nothing, Just Waiting ) ->
                                        Widget.status Bus.Queued (capability.title ++ ": waiting for " ++ String.join " or " capability.approvers)

                                    ( Nothing, Just (Granted by) ) ->
                                        Widget.status Bus.Done (capability.title ++ ": granted by " ++ by)

                                    ( Nothing, Just (Denied by note) ) ->
                                        Widget.column [ Widget.status Bus.Failed (capability.title ++ ": " ++ by ++ " said no"), Widget.muted note ]

                                    ( Nothing, Nothing ) ->
                                        Widget.line
                                            [ Widget.text (capability.title ++ " · approved by " ++ String.join " or " capability.approvers)
                                            , Widget.button ("Request access to " ++ capability.title) (Ask capability.capability ("To see the production errors of the code I work on (" ++ capability.title ++ ")."))
                                            ]
                            )
                            capabilities
                            ++ (case model.sent of
                                    Quiet ->
                                        []

                                    Sending capability ->
                                        [ Widget.loading Widget.Active ("Asking for " ++ capability) ]

                                    Refused why ->
                                        [ Widget.notification Widget.Error "The request was not filed" why ]
                               )
                        )

                other ->
                    failed "The organization's capabilities were not read" other
    in
    Widget.screen "Welcome"
        (case model.progress of
            Feed.Ready progress ->
                Widget.page
                    { title = "Welcome to the team, " ++ progress.name
                    , subtitle = progress.role ++ " · team " ++ progress.team ++ ". Your workspace is the team's, tailored to your role: take the tour, ask the mentor, pick a first task."
                    , actions = [ Widget.act (Switch "Tour") "Take the tour", Widget.act (Open (Hosted "Handbook")) "Read the handbook", Widget.act (Show "first-tasks") "Pick a first task" ]
                    , body =
                        Widget.grid
                            [ ( 8, Widget.card "Your way in" (checklist progress) [] )
                            , ( 8, Widget.card "Time to a first merged change" (metric progress) [] )
                            , ( 8, Widget.card "Toolchain" toolchain [] )
                            , ( 8, Widget.card "Access" access [] )
                            ]
                    }

            other ->
                Widget.page { title = "Welcome", subtitle = "", actions = [], body = failed "Your progress was not read" other }
        )
