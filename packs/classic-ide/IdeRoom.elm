module IdeRoom exposing (main)

{-| The Classic IDE's review room (docs/design/DESIGN.md §13, The session): the session screen once a second person is present or a change reaches review. The room bar shows the faces of the people present, with their role and what each is doing, then the goal's agents; who is steering is the person who last sent words to the goal; the change under review is drawn file by file with what people said on its files; the evidence card holds what the journal proves (asked by, written by, approved by, roll back) with the decision to approve and sign through the person's own ruling and the record to open. Every part is a widget, so a person's layer can replace or hide any of it.
-}

import Action exposing (Action(..), Ref(..))
import Bus
import Live
import Widget


type alias Model =
    { goals : List Bus.Goal
    , agents : List Bus.Agent
    , decisions : List Bus.Decision
    , evidence : List Bus.Evidence
    , people : List Bus.Present
    }


type Msg
    = GotGoals (List Bus.Goal)
    | GotAgents (List Bus.Agent)
    | GotDecisions (List Bus.Decision)
    | GotEvidence (List Bus.Evidence)
    | GotPeople (List Bus.Present)
    | Pointed Widget.Side Int


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { goals = [], agents = [], decisions = [], evidence = [], people = [] }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Bus.on Bus.goals GotGoals
                    , Bus.on Bus.agents GotAgents
                    , Bus.on Bus.decisions GotDecisions
                    , Bus.on Bus.evidence GotEvidence
                    , Bus.on Bus.people GotPeople
                    ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotGoals goals ->
            ( { model | goals = goals }, Cmd.none )

        GotAgents agents ->
            ( { model | agents = agents }, Cmd.none )

        GotDecisions decisions ->
            ( { model | decisions = decisions }, Cmd.none )

        GotEvidence evidence ->
            ( { model | evidence = evidence }, Cmd.none )

        GotPeople people ->
            ( { model | people = people }, Cmd.none )

        Pointed _ _ ->
            ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        waiting =
            List.filter (\decision -> decision.waiting == Bus.Review) model.decisions

        change =
            List.head
                (List.reverse
                    (List.filter (\found -> List.any (\decision -> decision.id == found.change) waiting) model.evidence)
                    ++ List.reverse model.evidence
                )

        goal =
            List.head
                (List.filter (\found -> Just found.id == Maybe.map .goal change) model.goals
                    ++ List.reverse model.goals
                )

        mine =
            List.filter (\agent -> Just agent.goal == Maybe.map .id goal) model.agents

        agentFace lit agent =
            { name = agent.title
            , being = Widget.Agent
            , color =
                Maybe.withDefault Widget.Cyan
                    (List.head
                        (List.drop
                            (modBy 4 (Maybe.withDefault 0 (List.head (List.filterMap (\( at, other ) -> if other.id == agent.id then Just at else Nothing) (List.indexedMap Tuple.pair mine)))))
                            [ Widget.Cyan, Widget.Teal, Widget.Blue, Widget.Purple ]
                        )
                    )
            , state =
                Just
                    (case agent.state of
                        Bus.Running ->
                            Widget.RunningIcon

                        Bus.Queued ->
                            Widget.NotRunIcon

                        Bus.Done ->
                            Widget.SuccessIcon

                        Bus.NeedsYou ->
                            Widget.AttentionIcon

                        Bus.Failed ->
                            Widget.FailureIcon

                        Bus.Stopped ->
                            Widget.SkippedIcon

                        Bus.NotResponding _ ->
                            Widget.WarningIcon
                    )
            , detail =
                case agent.state of
                    Bus.Running ->
                        "Running"

                    Bus.Queued ->
                        "Queued"

                    Bus.Done ->
                        "Done"

                    Bus.NeedsYou ->
                        "Needs you"

                    Bus.Failed ->
                        "Failed"

                    Bus.Stopped ->
                        "Stopped"

                    Bus.NotResponding _ ->
                        "Not responding"
            , lit = lit
            }

        writerFace writer =
            Maybe.withDefault { name = writer.title, being = Widget.Agent, color = Widget.Cyan, state = Nothing, detail = "", lit = Widget.Unpicked }
                (Maybe.map (agentFace Widget.Unpicked) (List.head (List.filter (\agent -> agent.id == writer.agent) mine)))

        personFace name =
            { name = name
            , being = Widget.Person
            , color =
                Maybe.withDefault Widget.Magenta
                    (List.head
                        (List.drop
                            (modBy 3 (Maybe.withDefault 0 (List.head (List.filterMap (\( at, other ) -> if other.name == name then Just at else Nothing) (List.indexedMap Tuple.pair model.people)))))
                            [ Widget.Magenta, Widget.Red, Widget.WarmGray ]
                        )
                    )
            , state = Nothing
            , detail = ""
            , lit = Widget.Unpicked
            }

        present person =
            let
                face =
                    personFace person.name
            in
            { face
                | detail =
                    String.join " · "
                        (List.filter (not << String.isEmpty)
                            [ person.role
                            , if String.isEmpty person.item then
                                if String.isEmpty person.file then
                                    ""

                                else
                                    "in " ++ person.file

                              else if person.doing == "answering" then
                                "answering"

                              else
                                "reviewing"
                            ]
                        )
            }

        roomBar =
            Widget.faces
                (List.map present model.people
                    ++ List.map (\agent -> agentFace (if Just agent.id == Maybe.map (.writer >> .agent) change then Widget.Picked else Widget.Unpicked) agent) mine
                )

        steering =
            Maybe.withDefault Widget.none
                (Maybe.map2
                    (\asker agent -> Widget.byline (personFace asker.name) (asker.name ++ " steers " ++ agent.title))
                    (Maybe.andThen .asker change)
                    (List.head (List.filter (\agent -> agent.state == Bus.Running || agent.state == Bus.NeedsYou) mine))
                )

        said comment =
            Widget.column
                [ Widget.byline (personFace comment.author)
                    (comment.author
                        ++ (if String.isEmpty comment.quote then
                                ""

                            else
                                " on “" ++ comment.quote ++ "”"
                           )
                    )
                , Widget.text comment.text
                ]

        changed found =
            Widget.column
                (Widget.label found.claim
                    :: List.concatMap
                        (\hunk ->
                            let
                                olds =
                                    String.lines hunk.before

                                news =
                                    String.lines hunk.after

                                same xs ys count =
                                    case ( xs, ys ) of
                                        ( x :: moreXs, y :: moreYs ) ->
                                            if x == y then
                                                same moreXs moreYs (count + 1)

                                            else
                                                count

                                        _ ->
                                            count

                                lead =
                                    same olds news 0

                                trail =
                                    min (same (List.reverse olds) (List.reverse news) 0) (min (List.length olds) (List.length news) - lead)

                                from =
                                    max 0 (lead - 3)

                                after =
                                    min trail 3

                                removed =
                                    List.drop lead (List.take (List.length olds - trail) olds)

                                added =
                                    List.drop lead (List.take (List.length news - trail) news)

                                before =
                                    List.drop from (List.take lead olds)

                                behind =
                                    List.take after (List.drop (List.length olds - trail) olds)

                                patch =
                                    String.join "\n"
                                        (("@@ -" ++ String.fromInt (from + 1) ++ "," ++ String.fromInt (List.length before + List.length removed + List.length behind) ++ " +" ++ String.fromInt (from + 1) ++ "," ++ String.fromInt (List.length before + List.length added + List.length behind) ++ " @@")
                                            :: List.map (\line -> " " ++ line) before
                                            ++ List.map (\line -> "-" ++ line) removed
                                            ++ List.map (\line -> "+" ++ line) added
                                            ++ List.map (\line -> " " ++ line) behind
                                        )

                                onFile =
                                    List.filter (\comment -> comment.path == hunk.file) found.comments

                                lineOf comment =
                                    if String.isEmpty comment.quote then
                                        Nothing

                                    else
                                        List.head (List.filterMap (\( at, line ) -> if String.contains comment.quote line then Just (from + at + 1) else Nothing) (List.indexedMap Tuple.pair (List.drop from (List.take (lead + List.length added + after) news))))

                                placed =
                                    List.filterMap (\comment -> Maybe.map (\line -> { side = Widget.After, line = line, body = said comment }) (lineOf comment)) onFile
                            in
                            Widget.reviewDiff { path = hunk.file, patch = patch, threads = placed, onLine = Pointed }
                                :: List.map said (List.filter (\comment -> lineOf comment == Nothing) onFile)
                        )
                        found.hunks
                )

        card found =
            Widget.evidence
                { title = "Evidence"
                , standing =
                    case found.standing of
                        Bus.Draft ->
                            { color = Widget.Blue, label = "Draft" }

                        Bus.Signed ->
                            { color = Widget.Green, label = "Signed" }

                        Bus.SentBack ->
                            { color = Widget.WarmGray, label = "Changes asked" }

                        Bus.Landed _ ->
                            { color = Widget.Green, label = "Merged" }
                , rows =
                    [ Maybe.withDefault { label = "Asked", value = [ Widget.since "Asked" found.asked ] }
                        (Maybe.map (\asker -> { label = "Asked by", value = [ Widget.byline (personFace asker.name) asker.name, Widget.since "Asked" found.asked ] }) found.asker)
                    , { label = "Written by"
                      , value =
                            [ Widget.byline (writerFace found.writer)
                                (String.join " · " (found.writer.title :: Maybe.withDefault [] (Maybe.map List.singleton found.writer.model)))
                            ]
                      }
                    , { label = "Approved by"
                      , value =
                            case found.approvals of
                                [] ->
                                    [ Widget.muted "Nobody yet" ]

                                approvals ->
                                    List.map
                                        (\approval ->
                                            case approval of
                                                Bus.NotTheAuthor person ->
                                                    Widget.byline (personFace person.name) (person.name ++ ", not the author")

                                                Bus.ApprovedBy person ->
                                                    Widget.byline (personFace person.name) person.name
                                        )
                                        approvals
                      }
                    ]
                        ++ (case found.standing of
                                Bus.Landed commit ->
                                    [ { label = "Roll back", value = [ Widget.code ("git revert " ++ String.left 12 commit) ] } ]

                                Bus.Draft ->
                                    []

                                Bus.Signed ->
                                    []

                                Bus.SentBack ->
                                    []
                           )
                , actions = [ Widget.act (Open (Review found.change)) "Open the record", Widget.ruling (Widget.Sign found.change) ]
                }
    in
    Widget.column
        ([ Widget.heading (Maybe.withDefault "Review room" (Maybe.map .text goal))
         , roomBar
         , steering
         ]
            ++ Maybe.withDefault [ Widget.muted "Nothing waits for review. A change an agent stages for review shows here with its evidence." ]
                (Maybe.map (\found -> [ changed found, card found ]) change)
            ++ [ Widget.composer "Talk to the room…" ]
        )
