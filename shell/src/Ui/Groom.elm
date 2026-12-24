module Ui.Groom exposing (Drawn, view)

{-| A task two models think through before any work (board `groom`): what each reads, what is the person's to decide, and the task they wrote.
-}

import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Html.Events exposing (onClick)
import Protocol exposing (GroomDraft(..), GroomSeat(..), GroomStage(..), GroomStep(..))
import Ui.Answer
import Ui.Os


{-| What the chat gives a groom: how a model's words and its paragraphs are drawn, a file's link, the options picked so far by question, and what pressing does.
-}
type alias Drawn msg =
    { phrase : String -> List (Html msg)
    , prose : String -> Html msg
    , place : Protocol.Citation -> Html msg
    , picked : Int -> Maybe Int
    , onPick : Int -> Int -> msg
    , onStep : GroomStep -> msg
    }


view : Drawn msg -> Protocol.Groom -> List (Html msg)
view drawn groom =
    let
        press kind words pressed =
            Html.button [ class kind, attribute "type" "button", onClick (drawn.onStep pressed) ] [ Html.text words ]

        side seat =
            case seat of
                FirstSeat ->
                    groom.first

                SecondSeat ->
                    groom.second

        mark seat =
            let
                found =
                    side seat
            in
            case found.brand of
                "" ->
                    Html.span [ class "gr-mark", attribute "role" "img", attribute "aria-label" found.name ] [ Ui.Os.glyph "bot" ]

                brand ->
                    Html.img [ class "gr-mark", attribute "src" ("/icons/models/" ++ brand ++ ".svg"), attribute "alt" found.name ] []

        block label head body =
            Html.section [ class "ra-block", attribute "aria-label" label ]
                (Maybe.withDefault [] (Maybe.map (\( words, end ) -> [ Html.div [ class "ra-head" ] [ Html.span [ class "ra-label" ] words, end ] ]) head) ++ body)

        said words =
            Ui.Answer.paragraph [ Html.text words ]

        spinner =
            Html.span [ class "ch-spin", attribute "aria-hidden" "true" ] []

        under step =
            Maybe.withDefault [] (Maybe.map (\words -> [ Html.small [] [ Html.text words ] ]) step)

        doing seat words step =
            Html.li [] [ mark seat, Html.span [] (Html.strong [] [ Html.text (side seat).name ] :: Html.text words :: under step), spinner ]

        done seat words =
            Html.li [] [ mark seat, Html.span [] [ Html.strong [] [ Html.text (side seat).name ], Html.text words ], Ui.Os.glyph "checkmark" ]

        next words =
            Html.li [ attribute "data-groom" "next" ] [ Html.span [] [], Html.span [] [ Html.text words ] ]

        drafting seat draft =
            case ( draft, seat ) of
                ( GroomDrafting { step }, FirstSeat ) ->
                    doing seat " drafts the task" step

                ( GroomDrafting { step }, SecondSeat ) ->
                    doing seat (" drafts its own, without seeing " ++ groom.first.name ++ "'s") step

                ( GroomDrafted _, _ ) ->
                    done seat " has its draft"

        working rows =
            Html.div [ attribute "role" "status" ]
                [ block "Grooming the task"
                    (Just ( [ Html.strong [] [ Html.text "Grooming" ], Html.text " · only reading, nothing changes" ], press "hs-ghost" "Stop" GroomStop ))
                    [ Html.ul [ class "gr-reads" ] rows ]
                ]

        question at asked =
            Html.fieldset [ class "gr-q" ]
                [ Html.legend [] (drawn.phrase asked.question)
                , Html.div [ class "gr-opts", attribute "role" "radiogroup", attribute "aria-label" asked.question ]
                    (List.indexedMap
                        (\index option ->
                            Html.button
                                [ class "gr-opt"
                                , attribute "type" "button"
                                , attribute "role" "radio"
                                , attribute "aria-checked"
                                    (if drawn.picked at == Just index then
                                        "true"

                                     else
                                        "false"
                                    )
                                , onClick (drawn.onPick at index)
                                ]
                                [ Html.span [ class "gr-dot", attribute "aria-hidden" "true" ] []
                                , Html.span []
                                    [ Html.strong [] (drawn.phrase option.title)
                                    , Html.span [ class "gr-why" ]
                                        ((if List.isEmpty option.by then
                                            []

                                          else
                                            [ Html.span [ class "gr-marks" ] (List.map mark option.by) ]
                                         )
                                            ++ [ Html.span [] (drawn.phrase option.reason) ]
                                        )
                                    ]
                                ]
                        )
                        asked.options
                    )
                ]

        settled talk =
            if List.isEmpty talk.settled then
                []

            else
                [ Html.node "details"
                    [ class "gr-talk" ]
                    [ Html.node "summary" [] [ Html.text ("What they settled themselves · " ++ String.fromInt (List.length talk.settled)) ]
                    , Html.ol []
                        (List.map
                            (\exchange ->
                                Html.li [] (List.map (\line -> Html.div [ class "gr-say" ] [ mark line.by, Html.span [] (drawn.phrase line.text) ]) exchange.lines)
                            )
                            talk.settled
                        )
                    ]
                ]

        asking talk =
            let
                answers =
                    List.filterMap identity (List.indexedMap (\at _ -> drawn.picked at) talk.questions)

                write =
                    if List.length answers == List.length talk.questions then
                        [ onClick (drawn.onStep (GroomAnswer { options = answers })) ]

                    else
                        [ attribute "aria-disabled" "true" ]
            in
            drawn.prose talk.said
                :: block "Questions for you"
                    Nothing
                    (List.indexedMap question talk.questions
                        ++ [ Html.div [ class "gr-foot" ]
                                [ Html.button ([ class "hs-primary", attribute "type" "button" ] ++ write) [ Html.text "Write the task" ]
                                , press "hs-ghost" "You decide" GroomDecide
                                ]
                           ]
                    )
                :: settled talk

        ready talk task =
            let
                copied =
                    let
                        listed title lines =
                            if List.isEmpty lines then
                                []

                            else
                                [ "## " ++ title, String.join "\n" lines ]

                        cited place =
                            ": `" ++ place.path ++ Maybe.withDefault "" (Maybe.map (\line -> ":" ++ String.fromInt line) place.line) ++ "`"
                    in
                    String.join "\n\n"
                        ([ "# " ++ task.title, task.goal ]
                            ++ listed "In this task" (List.map ((++) "- ") task.within)
                            ++ listed "Not in this task" (List.map ((++) "- ") task.without)
                            ++ listed "Steps" (List.indexedMap (\at step -> String.fromInt (at + 1) ++ ". " ++ step.text ++ Maybe.withDefault "" (Maybe.map cited step.place)) task.steps)
                            ++ listed "Done when" (List.map ((++) "- ") task.doneWhen)
                        )

                part title list lines =
                    if List.isEmpty lines then
                        []

                    else
                        [ Html.section [] [ Html.h4 [] [ Html.text title ], list [] (List.map (Html.li []) lines) ] ]

                bounds =
                    part "In this task" Html.ul (List.map drawn.phrase task.within) ++ part "Not in this task" Html.ul (List.map drawn.phrase task.without)
            in
            [ said "The task is ready. Nothing in the code has changed yet."
            , block "The groomed task"
                (Just
                    ( [ Html.strong [] [ Html.text "Task" ], Html.text (" · groomed by " ++ groom.first.name ++ " and " ++ groom.second.name) ]
                    , Html.button [ class "hs-ghost ra-copy", attribute "type" "button", attribute "data-copy" copied, attribute "aria-label" "Copy the task" ]
                        [ Html.span [ class "hs-copy-word" ] [ Html.text "Copy" ], Html.span [ class "hs-copied-word" ] [ Html.text "Copied" ] ]
                    )
                )
                [ Html.div [ class "gr-body" ]
                    ([ Html.div [ class "gr-lead" ] [ Html.h3 [] (drawn.phrase task.title), Html.p [] (drawn.phrase task.goal) ]
                     , Html.div [ class "gr-two" ] bounds
                     ]
                        ++ part "Steps"
                            Html.ol
                            (List.map (\step -> drawn.phrase step.text ++ Maybe.withDefault [] (Maybe.map (\place -> [ Html.text ": ", drawn.place place ]) step.place)) task.steps)
                        ++ part "Done when" Html.ul (List.map drawn.phrase task.doneWhen)
                    )
                , Html.div [ class "gr-foot" ]
                    (press "hs-primary" "Start" GroomStart
                        :: (if List.isEmpty talk.questions then
                                []

                            else
                                [ press "hs-ghost" "Change my answers" GroomChange ]
                           )
                    )
                ]
            ]
                ++ settled talk

        reading rows =
            [ said ("I'll groom it with " ++ groom.second.name ++ " before anyone writes code."), working rows ]
    in
    case groom.stage of
        GroomOffered ->
            [ Html.div [ class "gr-offer", attribute "role" "group", attribute "aria-label" "How to go on" ]
                [ press "hs-primary" ("Groom with " ++ groom.second.name) GroomBegin, press "hs-secondary" "Start now" GroomDecline ]
            ]

        GroomReading { first, second } ->
            reading [ drafting FirstSeat first, drafting SecondSeat second, next "Then they compare and settle what they can" ]

        GroomComparing { step } ->
            reading [ done FirstSeat " has its draft", done SecondSeat " has its draft", doing FirstSeat " compares the two and settles what it can" step ]

        GroomAsking { talk } ->
            asking talk

        GroomWriting { step } ->
            [ working [ doing FirstSeat " writes the task" step ] ]

        GroomReady { talk, task } ->
            ready talk task

        GroomStarted { task } ->
            [ said ("The task \"" ++ task.title ++ "\" is ready.") ]

        _ ->
            []
