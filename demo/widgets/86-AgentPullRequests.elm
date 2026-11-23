module AgentPullRequests exposing (main)

{-| The GitHub face of the review queue: the pull requests that landed from GitHub, whichever agent or person wrote them, with the signal that told who it was, who asked, the task, the checks and where each stands. Refresh reads GitHub now; a row opens its review.
-}

import Action exposing (Action(..), Ref(..))
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Queue
import Widget


type alias Pull =
    { pull : String
    , number : Int
    , title : String
    , vendor : String
    , agent : String
    , signal : String
    , askedBy : String
    , task : String
    , standing : String
    , checks : { passed : Int, failed : Int, pending : Int }
    , lines : ( Int, Int )
    }


{-| The last refresh the person asked for.
-}
type Refresh
    = Untouched
    | Reading
    | Read String
    | Unread String


type alias Model =
    { pulls : Feed (List Pull), agent : String, standing : String, refresh : Refresh }


type Msg
    = GotPulls Decode.Value
    | PickedAgent String
    | PickedStanding String
    | Refresh
    | Refreshed (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { pulls = Feed.Waiting, agent = "All agents", standing = "Waiting", refresh = Untouched }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Queue.pullsFeed (Encode.object [ ( "standing", Encode.string "all" ) ]) GotPulls
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotPulls value ->
            let
                text key =
                    Decode.map (Maybe.withDefault "") (Decode.field key (Decode.nullable Decode.string))

                pull =
                    Decode.map8
                        (\id number title vendor agent signal askedBy task -> \standing checks lines -> { pull = id, number = number, title = title, vendor = vendor, agent = agent, signal = signal, askedBy = askedBy, task = task, standing = standing, checks = checks, lines = lines })
                        (Decode.field "pull" Decode.string)
                        (Decode.field "number" Decode.int)
                        (Decode.field "title" Decode.string)
                        (Decode.field "vendor" Decode.string)
                        (Decode.field "agent" Decode.string)
                        (Decode.field "signal" Decode.string)
                        (text "asked_by")
                        (text "task")
                        |> Decode.andThen
                            (\partial ->
                                Decode.map3 partial
                                    (Decode.field "standing" Decode.string)
                                    (Decode.field "checks" (Decode.map3 (\passed failed pending -> { passed = passed, failed = failed, pending = pending }) (Decode.field "passed" Decode.int) (Decode.field "failed" Decode.int) (Decode.field "pending" Decode.int)))
                                    (Decode.map2 Tuple.pair (Decode.field "additions" Decode.int) (Decode.field "deletions" Decode.int))
                            )
            in
            ( { model | pulls = Feed.decode (Decode.field "pulls" (Decode.list pull)) value }, Cmd.none )

        PickedAgent agent ->
            ( { model | agent = agent }, Cmd.none )

        PickedStanding standing ->
            ( { model | standing = standing }, Cmd.none )

        Refresh ->
            ( { model | refresh = Reading }, Live.attempt Refreshed (Queue.refresh (Encode.object [])) )

        Refreshed (Ok answer) ->
            ( { model
                | refresh =
                    Read
                        (Result.withDefault "GitHub answered."
                            (Decode.decodeValue
                                (Decode.map2 (\repository landed -> "Read " ++ repository ++ ": " ++ String.fromInt landed ++ " new or changed.")
                                    (Decode.field "repository" Decode.string)
                                    (Decode.field "landed" (Decode.map List.length (Decode.list Decode.string)))
                                )
                                answer
                            )
                        )
              }
            , Cmd.none
            )

        Refreshed (Err problem) ->
            ( { model | refresh = Unread problem }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        standingWord pull =
            case pull.standing of
                "waiting" ->
                    "Waiting"

                "approved" ->
                    "Approved"

                "changes_requested" ->
                    "Changes requested"

                "merged" ->
                    "Merged"

                _ ->
                    "Closed"

        color vendor =
            case vendor of
                "claude_code" ->
                    Widget.Purple

                "codex" ->
                    Widget.Teal

                "cursor" ->
                    Widget.Cyan

                "copilot" ->
                    Widget.Blue

                "devin" ->
                    Widget.Magenta

                "other_bot" ->
                    Widget.CoolGray

                _ ->
                    Widget.Gray

        checked pull =
            if pull.checks.failed > 0 then
                Widget.tag Widget.Red (String.fromInt pull.checks.failed ++ " failed")

            else if pull.checks.pending > 0 then
                Widget.tag Widget.Gray (String.fromInt pull.checks.pending ++ " pending")

            else
                Widget.tag Widget.Green (String.fromInt pull.checks.passed ++ " passed")

        row pull =
            [ Widget.text ("#" ++ String.fromInt pull.number ++ " " ++ pull.title)
            , Widget.tag (color pull.vendor) pull.agent
            , Widget.muted pull.signal
            , Widget.text
                (if String.isEmpty pull.askedBy then
                    "—"

                 else
                    pull.askedBy
                )
            , Widget.muted
                (if String.isEmpty pull.task then
                    "—"

                 else
                    pull.task
                )
            , checked pull
            , Widget.code ("+" ++ String.fromInt (Tuple.first pull.lines) ++ " −" ++ String.fromInt (Tuple.second pull.lines))
            , Widget.text (standingWord pull)
            , Widget.act (Open (Review pull.pull)) "Review"
            ]

        said =
            case model.refresh of
                Untouched ->
                    Widget.muted "The queue reads GitHub on its own every few minutes."

                Reading ->
                    Widget.loading Widget.Active "Reading GitHub"

                Read words ->
                    Widget.muted words

                Unread problem ->
                    Widget.notification Widget.Error "GitHub was not read" problem
    in
    Widget.page
        { title = "Agent pull requests"
        , subtitle = "Pull requests from GitHub in the review queue, by the agent that wrote them"
        , actions = [ Widget.button "Refresh from GitHub" Refresh ]
        , body =
            Widget.column
                [ said
                , case model.pulls of
                    Feed.Waiting ->
                        Widget.skeleton 4

                    Ready [] ->
                        Widget.emptyState Widget.NoData "No pull requests from GitHub yet" "The project needs a github.com remote and the GitHub integration; agents' pull requests and those that ask your review land here." []

                    Ready pulls ->
                        let
                            agents =
                                List.foldl
                                    (\pull found ->
                                        if List.member pull.agent found then
                                            found

                                        else
                                            found ++ [ pull.agent ]
                                    )
                                    []
                                    pulls

                            shown =
                                List.filter
                                    (\pull ->
                                        (model.agent == "All agents" || pull.agent == model.agent)
                                            && (model.standing == "All" || standingWord pull == model.standing)
                                    )
                                    pulls
                        in
                        Widget.column
                            [ Widget.line
                                [ Widget.select "Agent" ("All agents" :: agents) model.agent PickedAgent
                                , Widget.select "Standing" [ "Waiting", "Approved", "Changes requested", "Merged", "Closed", "All" ] model.standing PickedStanding
                                ]
                            , if List.isEmpty shown then
                                Widget.muted "Nothing matches the filter."

                              else
                                Widget.table [ "Pull request", "Agent", "Detected from", "Asked by", "Task", "Checks", "Lines", "Standing", "" ] (List.map row shown)
                            ]

                    Refused error ->
                        Widget.notification Widget.Error "The review queue refused" (Encode.encode 0 error)

                    Garbled report ->
                        Widget.notification Widget.Error "The review queue answered something else" report
                ]
        }
