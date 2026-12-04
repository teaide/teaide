module IdeRoom exposing (main)

{-| The Classic IDE's review room (docs/design/DESIGN.md §13, The session): the session screen once a second person is present or a change reaches review. The room bar shows everyone in the change, each in a warm colour of their own: the people present and those who took part (asked for it, commented on it, approved it, steer it), with their role and what they are doing, then the goal's agents. The wheel says who steers the goal's agents, lets the person with the steer right take it or its holder hand it over to any member with that right, here or not (it then waits in their name until they arrive), and lists the words waiting for the holder in order, each to let in. The agent at the wheel is in the spotlight with its live thinking, folded once its turn is over. The change under review is drawn file by file with what people said on its lines; a comment can become an instruction to the agent that wrote the change, into the same queue, or, once the goal ended, a follow-up, and then reads as done with a link to it. The evidence card holds what the journal proves (asked by, written by, approved by, roll back) with the decision to approve and sign through the person's own ruling, the record to open, and its export for an auditor. Every part is a widget, so a person's layer can replace or hide any of it.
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
    , members : List Bus.Member
    , wheels : List Bus.Wheel
    , thinking : List Bus.Thinking
    , trails : List Bus.Trail
    }


type Msg
    = GotGoals (List Bus.Goal)
    | GotAgents (List Bus.Agent)
    | GotDecisions (List Bus.Decision)
    | GotEvidence (List Bus.Evidence)
    | GotPeople (List Bus.Present)
    | GotMembers (List Bus.Member)
    | GotWheels (List Bus.Wheel)
    | GotThinking (List Bus.Thinking)
    | GotTrails (List Bus.Trail)
    | Pointed Widget.Side Int


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { goals = [], agents = [], decisions = [], evidence = [], people = [], members = [], wheels = [], thinking = [], trails = [] }, Cmd.none )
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
                    , Bus.on Bus.members GotMembers
                    , Bus.on Bus.wheel GotWheels
                    , Bus.on Bus.thinking GotThinking
                    , Bus.on Bus.trails GotTrails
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

        GotMembers members ->
            ( { model | members = members }, Cmd.none )

        GotWheels wheels ->
            ( { model | wheels = wheels }, Cmd.none )

        GotThinking thinking ->
            ( { model | thinking = thinking }, Cmd.none )

        GotTrails trails ->
            ( { model | trails = trails }, Cmd.none )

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

        wheel =
            List.head (List.filter (\found -> Just found.goal == Maybe.map .id goal) model.wheels)

        holder =
            Maybe.andThen .holder wheel

        said =
            Maybe.withDefault [] (Maybe.map .interjections wheel)

        queued =
            List.filter (\interjection -> interjection.entry == Bus.Held) said

        keyOf name =
            String.join "-" (String.words (String.toLower name))

        known handle name =
            { key =
                if String.isEmpty handle then
                    keyOf name

                else
                    handle
            , name = name
            }

        same first second =
            first.key == second.key || first.name == second.name

        approver approval =
            case approval of
                Bus.NotTheAuthor person ->
                    known person.handle person.name

                Bus.ApprovedBy person ->
                    known person.handle person.name

        everyone =
            List.foldl
                (\person kept ->
                    if List.any (same person) kept then
                        kept

                    else
                        kept ++ [ person ]
                )
                []
                (List.map (\person -> known person.handle person.name) model.people
                    ++ List.filterMap (Maybe.map (\person -> known person.handle person.name)) [ holder, Maybe.andThen .asker change ]
                    ++ List.concatMap
                        (\found ->
                            List.map approver found.approvals
                                ++ List.map (\comment -> known "" comment.author) found.comments
                        )
                        (Maybe.withDefault [] (Maybe.map List.singleton change))
                    ++ List.map (\interjection -> known interjection.by.handle interjection.by.name) said
                )

        personFace person =
            let
                placed =
                    Maybe.withDefault person (List.head (List.filter (same person) everyone))
            in
            { name = person.name, being = Widget.Person (Widget.warmth (List.map .key everyone) placed.key), state = Nothing, detail = "", lit = Widget.Unpicked }

        hue agent =
            Maybe.withDefault Widget.Cyan
                (List.head
                    (List.drop
                        (modBy 4 (Maybe.withDefault 0 (List.head (List.filterMap (\( at, other ) -> if other.id == agent.id then Just at else Nothing) (List.indexedMap Tuple.pair mine)))))
                        [ Widget.Cyan, Widget.Teal, Widget.Blue, Widget.Purple ]
                    )
                )

        agentFace lit agent =
            { name = agent.title
            , being = Widget.Agent (hue agent)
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
            Maybe.withDefault { name = writer.title, being = Widget.Agent Widget.Cyan, state = Nothing, detail = "", lit = Widget.Unpicked }
                (Maybe.map (agentFace Widget.Unpicked) (List.head (List.filter (\agent -> agent.id == writer.agent) mine)))

        steered =
            List.head
                (List.filter (\agent -> List.any (\turn -> turn.agent == agent.id) model.thinking) mine
                    ++ List.filter (\agent -> agent.state == Bus.Running || agent.state == Bus.NeedsYou) mine
                    ++ List.filter (\agent -> Just agent.id == Maybe.map (.writer >> .agent) change) mine
                )

        titleOf agent =
            Maybe.withDefault (Maybe.withDefault "the agent" (Maybe.map .title steered)) (Maybe.map .title (List.head (List.filter (\known -> Just known.id == agent) mine)))

        doing person =
            let
                here =
                    List.head (List.filter (\present -> same person (known present.handle present.name)) model.people)

                activity =
                    Maybe.withDefault ""
                        (List.head
                            (List.filter (not << String.isEmpty)
                                [ if Maybe.map (\found -> same person (known found.handle found.name)) holder == Just True then
                                    case here of
                                        Just _ ->
                                            "has the wheel"

                                        Nothing ->
                                            "the wheel waits for them"

                                  else
                                    ""
                                , Maybe.withDefault ""
                                    (Maybe.map
                                        (\present ->
                                            if String.isEmpty present.item then
                                                if String.isEmpty present.file then
                                                    ""

                                                else
                                                    "in " ++ present.file

                                            else if present.doing == "answering" then
                                                "answering"

                                            else
                                                "reviewing"
                                        )
                                        here
                                    )
                                , if List.any (\interjection -> interjection.entry == Bus.Held && same person (known interjection.by.handle interjection.by.name)) said then
                                    "waiting to steer"

                                  else
                                    ""
                                , if List.any (\found -> List.any (\approval -> same person (approver approval)) found.approvals) (Maybe.withDefault [] (Maybe.map List.singleton change)) then
                                    "approved"

                                  else
                                    ""
                                , if List.any (\found -> List.any (\comment -> same person (known "" comment.author)) found.comments) (Maybe.withDefault [] (Maybe.map List.singleton change)) then
                                    "commented"

                                  else
                                    ""
                                , if Maybe.map (\asker -> same person (known asker.handle asker.name)) (Maybe.andThen .asker change) == Just True then
                                    "asked"

                                  else
                                    ""
                                ]
                            )
                        )
            in
            String.join " · "
                (List.filter (not << String.isEmpty)
                    (case here of
                        Just present ->
                            [ present.role, activity ]

                        Nothing ->
                            [ activity ]
                    )
                )

        steering person =
            Maybe.withDefault Widget.Unpicked
                (Maybe.map
                    (\found ->
                        if same person (known found.handle found.name) then
                            Widget.Picked

                        else
                            Widget.Unpicked
                    )
                    holder
                )

        roomBar =
            Widget.faces
                (List.map (\person -> (\face -> { face | detail = doing person, lit = steering person }) (personFace person)) everyone
                    ++ List.map (\agent -> agentFace (if Just agent.id == Maybe.map (.writer >> .agent) change then Widget.Picked else Widget.Unpicked) agent) mine
                )

        ordinal place =
            String.fromInt place
                ++ (if modBy 100 place >= 11 && modBy 100 place <= 13 then
                        "th"

                    else
                        case modBy 10 place of
                            1 ->
                                "st"

                            2 ->
                                "nd"

                            3 ->
                                "rd"

                            _ ->
                                "th"
                   )

        holderHere =
            Maybe.andThen (\person -> List.head (List.filter (\present -> same (known person.handle person.name) (known present.handle present.name)) model.people)) holder

        spotlit =
            Maybe.andThen
                (\agent ->
                    let
                        live =
                            List.filterMap
                                (\turn ->
                                    if turn.agent == agent.id then
                                        Just (Widget.thinking { thinking = turn.thinking, said = turn.said, since = turn.since })

                                    else
                                        Nothing
                                )
                                model.thinking

                        folded =
                            List.map Widget.thought
                                (List.take 1
                                    (List.reverse
                                        (List.filter (\thought -> not (String.isEmpty thought.thinking))
                                            (List.concatMap .thoughts (List.filter (\trail -> trail.agent == agent.id) model.trails))
                                        )
                                    )
                                )

                        body =
                            if List.isEmpty live then
                                folded

                            else
                                live
                    in
                    if List.isEmpty body && agent.state /= Bus.Running then
                        Nothing

                    else
                        Just
                            (Widget.spotlight
                                { face = agentFace Widget.Picked agent
                                , label =
                                    if not (List.isEmpty live) then
                                        "is thinking"

                                    else if agent.state == Bus.Running then
                                        "is at work"

                                    else
                                        "thought last"
                                , words =
                                    if String.isEmpty agent.doing then
                                        agent.task

                                    else
                                        agent.doing
                                , body = body
                                }
                            )
                )
                steered

        wheelPanel found =
            Widget.wheel
                { title = "The wheel"
                , about =
                    String.join " · "
                        [ titleOf Nothing
                        , case List.length queued of
                            0 ->
                                "nothing waiting"

                            count ->
                                String.fromInt count ++ " waiting"
                        ]
                , holder =
                    Maybe.map
                        (\person ->
                            (\face ->
                                { face
                                    | detail =
                                        case holderHere of
                                            Just _ ->
                                                ""

                                            Nothing ->
                                                "not here yet"
                                }
                            )
                                (personFace (known person.handle person.name))
                        )
                        holder
                , steers =
                    Maybe.withDefault "Nobody has the wheel: everyone's words go straight in."
                        (Maybe.map
                            (\person ->
                                case holderHere of
                                    Just _ ->
                                        person.name ++ " has the wheel; others' words wait for them here."

                                    Nothing ->
                                        "The wheel waits for " ++ person.name ++ ", who is not here yet; words wait for them here until they arrive."
                            )
                            holder
                        )
                , actions =
                    Widget.ruling (Widget.TakeWheel found.id)
                        :: List.map (\member -> Widget.ruling (Widget.HandWheel found.id member.handle member.name))
                            (List.filter (\member -> List.member "steer" member.rights && Maybe.map .handle holder /= Just member.handle) model.members)
                , queue =
                    List.map
                        (\interjection ->
                            { face = personFace (known interjection.by.handle interjection.by.name)
                            , who =
                                interjection.by.name
                                    ++ (case interjection.comment of
                                            Just id ->
                                                Maybe.withDefault " · from a line comment"
                                                    (Maybe.map (\comment -> " · from " ++ comment.author ++ "'s line comment")
                                                        (List.head (List.filter (\comment -> comment.id == id) (Maybe.withDefault [] (Maybe.map .comments change))))
                                                    )

                                            Nothing ->
                                                ""
                                       )
                            , at = interjection.at
                            , text = interjection.text
                            , actions = [ Widget.ruling (Widget.LetIn interjection.id) ]
                            }
                        )
                        queued
                }

        instructed comment =
            case comment.followed of
                Just turn ->
                    Widget.row
                        { icon = Just Widget.CheckIcon
                        , title = "Done: became follow-up " ++ String.fromInt turn ++ " to " ++ titleOf (Maybe.map (.writer >> .agent) change)
                        , detail = "Open the follow-up"
                        , meta = ""
                        , pick = Widget.Unpicked
                        , run = Maybe.map (\found -> Choose "IdeAgents/goal" found.goal) change
                        }

                Nothing ->
                    Maybe.withDefault (Widget.ruling (Widget.Instruct comment.id))
                        (Maybe.map
                            (\interjection ->
                                Widget.muted
                                    ("Became an instruction to "
                                        ++ titleOf interjection.agent
                                        ++ " · "
                                        ++ (case interjection.entry of
                                                Bus.Held ->
                                                    ordinal (1 + List.length (List.filter (\earlier -> earlier.at < interjection.at) queued)) ++ " in the queue"

                                                Bus.Entered ->
                                                    "let in"

                                                Bus.Reached agent ->
                                                    "it reached " ++ titleOf (Just agent)
                                           )
                                    )
                            )
                            (List.head (List.filter (\interjection -> interjection.comment == Just comment.id) said))
                        )

        saidOn comment =
            Widget.column
                [ Widget.byline (personFace (known "" comment.author))
                    (comment.author
                        ++ (if String.isEmpty comment.quote then
                                ""

                            else
                                " on “" ++ comment.quote ++ "”"
                           )
                    )
                , Widget.text comment.text
                , instructed comment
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

                                alike xs ys count =
                                    case ( xs, ys ) of
                                        ( x :: moreXs, y :: moreYs ) ->
                                            if x == y then
                                                alike moreXs moreYs (count + 1)

                                            else
                                                count

                                        _ ->
                                            count

                                lead =
                                    alike olds news 0

                                trail =
                                    min (alike (List.reverse olds) (List.reverse news) 0) (min (List.length olds) (List.length news) - lead)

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
                                    List.filterMap (\comment -> Maybe.map (\line -> { side = Widget.After, line = line, body = saidOn comment }) (lineOf comment)) onFile
                            in
                            Widget.reviewDiff { path = hunk.file, patch = patch, threads = placed, onLine = Pointed }
                                :: List.map saidOn (List.filter (\comment -> lineOf comment == Nothing) onFile)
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
                    [ Maybe.withDefault { label = "Asked", value = [ Widget.ago "Asked" found.asked ] }
                        (Maybe.map (\asker -> { label = "Asked by", value = [ Widget.byline (personFace (known asker.handle asker.name)) asker.name, Widget.ago "Asked" found.asked ] }) found.asker)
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
                                                    Widget.byline (personFace (known person.handle person.name)) (person.name ++ ", not the author")

                                                Bus.ApprovedBy person ->
                                                    Widget.byline (personFace (known person.handle person.name)) person.name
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
                , actions = [ Widget.act (Open (Review found.change)) "Open the record", Widget.ruling (Widget.ExportEvidence found.change), Widget.ruling (Widget.Sign found.change) ]
                }
        compact count =
            if count >= 1000000 then
                String.fromInt (count // 1000000) ++ "." ++ String.fromInt (modBy 10 (count // 100000)) ++ "M"

            else if count >= 100000 then
                String.fromInt (count // 1000) ++ "k"

            else if count >= 1000 then
                String.fromInt (count // 1000) ++ "." ++ String.fromInt (modBy 10 (count // 100)) ++ "k"

            else
                String.fromInt count

        standing found =
            Widget.status
                (case ( found.ended, List.any (\agent -> agent.state == Bus.NeedsYou) mine ) of
                    ( "", True ) ->
                        Bus.NeedsYou

                    ( "", False ) ->
                        Bus.Running

                    ( "done", _ ) ->
                        Bus.Done

                    ( "failed", _ ) ->
                        Bus.Failed

                    ( "no-toolchain", _ ) ->
                        Bus.Failed

                    _ ->
                        Bus.Stopped
                )
                (String.join " · "
                    (List.filter (not << String.isEmpty)
                        [ found.branch
                        , if found.budget > 0 then
                            compact found.tokens ++ " of " ++ compact found.budget ++ " tokens"

                          else
                            ""
                        ]
                    )
                )
    in
    Widget.column
        ([ Widget.heading (Maybe.withDefault "Review room" (Maybe.map .text goal)) ]
            ++ Maybe.withDefault [] (Maybe.map (\found -> [ standing found ]) goal)
            ++ [ roomBar ]
            ++ Maybe.withDefault [] (Maybe.map (\found -> [ wheelPanel found ]) goal)
            ++ Maybe.withDefault [] (Maybe.map List.singleton spotlit)
            ++ Maybe.withDefault [ Widget.muted "Nothing waits for review. A change an agent stages for review shows here with its evidence." ]
                (Maybe.map (\found -> [ changed found, card found ]) change)
            ++ [ Widget.composer "Talk to the room…" ]
        )
