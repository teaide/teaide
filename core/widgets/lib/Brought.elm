module Brought exposing (Answer(..), GroomStep(..), Offer, Offered, OwnSkills(..), Problem(..), ProjectSkills(..), Requests(..), Room(..), Rules, Running(..), Runtime(..), Sight(..), Skills(..), State(..), Terms, answer, ask, bring, groom, offers, pause, remove, rule, undoWidget)

{-| Agents people bring into a room (board L), as the person running the widget, with that person's rights:
`Brought.rule` sets whether people may bring their own agent and the rules for those agents (the room's owner only),
`Brought.offers` tells the runtimes this device can bring and the room's rule, `Brought.bring` brings one on the
person's own terms, `Brought.pause` and `Brought.remove` pause, resume or take back an agent by its key, and
`Brought.answer` answers what the person's own agent asks them (`room.owner_asked`), as their terminal could, and
`Brought.ask` says something in the room's chat to one of its agents (`@Codex …`), as the person. Every
one of them asks the person first. A brought agent's rights are the narrowest of the room's rules, the person's role
and their terms. The room's events (`room.agents_set`, `room.agent_paused`, `room.agent_left`, `room.spent`) come
through `Room.listen`. `Brought.undoWidget` undoes a native turn's widget change as the person who pressed.
`Brought.groom` takes the next step of a task two models think through in a chat (`groom.changed`): its conversation,
the groom's id and the step, as the person who pressed.
It needs `"brought": "acts"` in app.json's rights.modules.

    update msg model =
        case msg of
            Bring ->
                ( model
                , Live.attempt Brought
                    (Brought.bring "c1" Brought.Codex { sight = Brought.ThisChat, requests = Brought.AskMe, skills = Brought.UsedNotShown, spend = 50000 })
                )

-}

import Agent exposing (Task)
import Feed
import Json.Decode as Decode
import Json.Encode as Encode


{-| Who answers running code for a brought agent: the room's owner, the agent's owner, or nobody inside its lane.
-}
type Running
    = AsksMe
    | AsksItsOwner
    | AllowedInItsLane


{-| Whether the project's skills and AGENTS.md apply to brought agents.
-}
type ProjectSkills
    = ProjectSkillsOn
    | ProjectSkillsOff


{-| Whether people's own skills travel with their agents.
-}
type OwnSkills
    = OwnSkillsAllowed
    | OwnSkillsNotHere


{-| The room owner's rules for brought agents; `cap` is tokens a day per person, `Nothing` for no cap.
-}
type alias Rules =
    { running : Running, projectSkills : ProjectSkills, ownSkills : OwnSkills, cap : Maybe Int }


{-| Who answers in a room: its own agent only, or also agents people bring on these rules.
-}
type Room
    = RoomAgentOnly
    | BringOwn Rules


{-| A runtime that thinks on the person's device.
-}
type Runtime
    = Codex
    | ClaudeCode


{-| What a brought agent sees.
-}
type Sight
    = ThisChat
    | EveryChat


{-| What happens when someone else asks a brought agent for work.
-}
type Requests
    = AskMe
    | Allowed
    | NotTaken


{-| What happens to the person's own skills.
-}
type Skills
    = UsedNotShown
    | Shared
    | SkillsOff


{-| The person's terms for their agent; `spend` is tokens a day on their account.
-}
type alias Terms =
    { sight : Sight, requests : Requests, skills : Skills, spend : Int }


{-| A runtime this device can bring, the login it uses when told, and its skills.
-}
type alias Offer =
    { runtime : Runtime, login : Maybe String, skills : List String }


{-| What this device offers for a room, and the room's rule.
-}
type alias Offered =
    { device : Maybe String, offers : List Offer, room : Room }


{-| Whether a brought agent works or waits.
-}
type State
    = Working
    | Paused


{-| Its owner's answer to what a brought agent asks: yes, no, or yes from now on.
-}
type Answer
    = Yes
    | No
    | Always


{-| Why a call did not happen.
-}
type Problem
    = NotAllowed
    | Refused String
    | NobodyPressed
    | Declined
    | NotGranted
    | Failed String


rule : String -> Room -> Task Problem ()
rule conversation room =
    let
        agents =
            case room of
                RoomAgentOnly ->
                    Encode.string "room_agent_only"

                BringOwn rules ->
                    Encode.list identity
                        [ Encode.string "bring_own"
                        , Encode.object
                            [ ( "rules"
                              , Encode.object
                                    [ ( "running"
                                      , Encode.string
                                            (case rules.running of
                                                AsksMe ->
                                                    "asks_me"

                                                AsksItsOwner ->
                                                    "asks_its_owner"

                                                AllowedInItsLane ->
                                                    "allowed_in_lane"
                                            )
                                      )
                                    , ( "project_skills"
                                      , Encode.string
                                            (case rules.projectSkills of
                                                ProjectSkillsOn ->
                                                    "on"

                                                ProjectSkillsOff ->
                                                    "off"
                                            )
                                      )
                                    , ( "own_skills"
                                      , Encode.string
                                            (case rules.ownSkills of
                                                OwnSkillsAllowed ->
                                                    "allowed"

                                                OwnSkillsNotHere ->
                                                    "not_here"
                                            )
                                      )
                                    , ( "cap", Maybe.withDefault Encode.null (Maybe.map Encode.int rules.cap) )
                                    ]
                              )
                            ]
                        ]
    in
    Elm.Kernel.Agent.call "brought.rule"
        (Encode.object [ ( "kind", Encode.string "room.agents_rule" ), ( "payload", Encode.object [ ( "conversation", Encode.string conversation ), ( "agents", agents ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


offers : String -> Task Problem Offered
offers conversation =
    let
        named cases =
            Feed.constructor
                |> Decode.andThen (\word -> Maybe.withDefault (Decode.fail word) (Maybe.map Decode.succeed (List.head (List.filterMap (\( name, value ) -> if name == word then Just value else Nothing) cases))))

        runtime =
            named [ ( "codex", Codex ), ( "claude_code", ClaudeCode ) ]

        rules =
            Decode.map4 (\running projectSkills ownSkills cap -> { running = running, projectSkills = projectSkills, ownSkills = ownSkills, cap = cap })
                (Decode.field "running" (named [ ( "asks_me", AsksMe ), ( "asks_its_owner", AsksItsOwner ), ( "allowed_in_lane", AllowedInItsLane ) ]))
                (Decode.field "project_skills" (named [ ( "on", ProjectSkillsOn ), ( "off", ProjectSkillsOff ) ]))
                (Decode.field "own_skills" (named [ ( "allowed", OwnSkillsAllowed ), ( "not_here", OwnSkillsNotHere ) ]))
                (Decode.oneOf [ Decode.field "cap" (Decode.nullable Decode.int), Decode.succeed Nothing ])

        room =
            Feed.constructor
                |> Decode.andThen
                    (\word ->
                        if word == "bring_own" then
                            Decode.index 1 (Decode.map BringOwn (Decode.field "rules" rules))

                        else
                            Decode.succeed RoomAgentOnly
                    )

        offer =
            Decode.map3 (\made login skills -> { runtime = made, login = login, skills = skills })
                (Decode.field "runtime" runtime)
                (Decode.oneOf [ Decode.field "login" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "skills" (Decode.list Decode.string), Decode.succeed [] ])

        offered =
            Decode.field "kind" Decode.string
                |> Decode.andThen
                    (\kind ->
                        if kind == "room.offered" then
                            Decode.field "payload"
                                (Decode.map3 (\device made shared -> { device = device, offers = made, room = shared })
                                    (Decode.oneOf [ Decode.field "device" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                                    (Decode.field "offers" (Decode.list offer))
                                    (Decode.field "rules" room)
                                )

                        else
                            Decode.fail kind
                    )
    in
    Elm.Kernel.Agent.call "brought.offers" (Encode.object [ ( "kind", Encode.string "room.offers" ), ( "payload", Encode.object [ ( "conversation", Encode.string conversation ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.andThen
            (\answer ->
                case Decode.decodeValue (Decode.index 0 offered) answer of
                    Ok told ->
                        Agent.succeed told

                    Err _ ->
                        Agent.fail (Failed "no offers came back")
            )


bring : String -> Runtime -> Terms -> Task Problem ()
bring conversation runtime terms =
    Elm.Kernel.Agent.call "brought.bring"
        (Encode.object
            [ ( "kind", Encode.string "room.bring" )
            , ( "payload"
              , Encode.object
                    [ ( "conversation", Encode.string conversation )
                    , ( "runtime"
                      , Encode.string
                            (case runtime of
                                Codex ->
                                    "codex"

                                ClaudeCode ->
                                    "claude_code"
                            )
                      )
                    , ( "terms"
                      , Encode.object
                            [ ( "sight"
                              , Encode.string
                                    (case terms.sight of
                                        ThisChat ->
                                            "this_chat"

                                        EveryChat ->
                                            "every_chat"
                                    )
                              )
                            , ( "requests"
                              , Encode.string
                                    (case terms.requests of
                                        AskMe ->
                                            "ask_me"

                                        Allowed ->
                                            "allowed"

                                        NotTaken ->
                                            "not_taken"
                                    )
                              )
                            , ( "skills"
                              , Encode.string
                                    (case terms.skills of
                                        UsedNotShown ->
                                            "used_not_shown"

                                        Shared ->
                                            "shared"

                                        SkillsOff ->
                                            "off"
                                    )
                              )
                            , ( "spend", Encode.int terms.spend )
                            ]
                      )
                    ]
              )
            ]
        )
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


pause : String -> String -> State -> Task Problem ()
pause conversation agent state =
    Elm.Kernel.Agent.call "brought.pause"
        (Encode.object
            [ ( "kind", Encode.string "room.agent_pause" )
            , ( "payload"
              , Encode.object
                    [ ( "conversation", Encode.string conversation )
                    , ( "agent", Encode.string agent )
                    , ( "state"
                      , Encode.string
                            (case state of
                                Working ->
                                    "working"

                                Paused ->
                                    "paused"
                            )
                      )
                    ]
              )
            ]
        )
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


remove : String -> String -> Task Problem ()
remove conversation agent =
    Elm.Kernel.Agent.call "brought.remove"
        (Encode.object [ ( "kind", Encode.string "room.agent_remove" ), ( "payload", Encode.object [ ( "conversation", Encode.string conversation ), ( "agent", Encode.string agent ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


{-| A step of a task two models think through: accept the offer or start without it, pick an option for each question by
its place, leave the questions to the models, go back to the questions, start the written task, or stop.
-}
type GroomStep
    = BeginGroom
    | DeclineGroom
    | AnswerGroom (List Int)
    | DecideForMe
    | ChangeAnswers
    | StartTask
    | StopGroom


groom : String -> String -> GroomStep -> Task Problem ()
groom conversation id step =
    Elm.Kernel.Agent.call "brought.groom"
        (Encode.object
            [ ( "kind", Encode.string "groom.step" )
            , ( "payload"
              , Encode.object
                    [ ( "conversation", Encode.string conversation )
                    , ( "groom", Encode.string id )
                    , ( "step"
                      , case step of
                            BeginGroom ->
                                Encode.string "begin"

                            DeclineGroom ->
                                Encode.string "decline"

                            AnswerGroom options ->
                                Encode.list identity [ Encode.string "answer", Encode.object [ ( "options", Encode.list Encode.int options ) ] ]

                            DecideForMe ->
                                Encode.string "decide"

                            ChangeAnswers ->
                                Encode.string "change"

                            StartTask ->
                                Encode.string "start"

                            StopGroom ->
                                Encode.string "stop"
                      )
                    ]
              )
            ]
        )
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


undoWidget : { question : String, widget : String } -> Task Problem ()
undoWidget change =
    Elm.Kernel.Agent.call "brought.undo_widget"
        (Encode.object
            [ ( "kind", Encode.string "widget.undo" )
            , ( "payload", Encode.object [ ( "question", Encode.string change.question ), ( "widget", Encode.string change.widget ) ] )
            ]
        )
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


problem : String -> Problem
problem said =
    case said of
        "not_permitted" ->
            NotAllowed

        "owner_only" ->
            NotAllowed

        "room_bring_refused" ->
            Refused said

        "unattended" ->
            NobodyPressed

        "declined" ->
            Declined

        _ ->
            if String.startsWith "the manifest does not grant" said then
                NotGranted

            else
                Failed said


ask : String -> String -> String -> Task Problem ()
ask conversation agent text =
    Elm.Kernel.Agent.call "brought.ask"
        (Encode.object
            [ ( "kind", Encode.string "chat.say" )
            , ( "payload"
              , Encode.object
                    [ ( "text", Encode.string text )
                    , ( "session", Encode.list identity [ Encode.string "thread", Encode.object [ ( "conversation", Encode.string conversation ) ] ] )
                    , ( "addressed", Encode.string agent )
                    ]
              )
            ]
        )
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


answer : String -> String -> Int -> Answer -> Task Problem ()
answer conversation agent ask given =
    Elm.Kernel.Agent.call "brought.answer"
        (Encode.object
            [ ( "kind", Encode.string "room.owner_answer" )
            , ( "payload"
              , Encode.object
                    [ ( "conversation", Encode.string conversation )
                    , ( "agent", Encode.string agent )
                    , ( "ask", Encode.int ask )
                    , ( "answer"
                      , Encode.string
                            (case given of
                                Yes ->
                                    "yes"

                                No ->
                                    "no"

                                Always ->
                                    "always"
                            )
                      )
                    ]
              )
            ]
        )
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())
