module IdeBranches exposing (main)

{-| The branches of the checkout, the person's apart from the agents': the person's branches with the current one picked and a switch to each other; the agents' branches under their goals, each labelled by the goal's words (never a bare id) with the worktree its agents write in, and the agents' own branches under them. A goal's branch opens Diff, where its accepted work waits to come into the person's branch.
-}

import Action exposing (Action(..))
import Bus
import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget


{-| The checkout's local branches and the one it is on, as git_branches last said.
-}
type Checkout
    = Unread
    | Read { current : String, local : List String }


{-| How the last switch went.
-}
type Switching
    = Quiet
    | Switching String
    | Refused String String


type alias Model =
    { checkout : Checkout, labels : List Bus.Branch, switching : Switching }


type Msg
    = GotBranches Decode.Value
    | GotLabels (List Bus.Branch)
    | SwitchTo String
    | SwitchedTo String (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { checkout = Unread, labels = [], switching = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.batch [ Git.gitBranchesFeed (Encode.object []) GotBranches, Bus.on Bus.branches GotLabels ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotBranches value ->
            ( { model
                | checkout =
                    Result.withDefault model.checkout
                        (Decode.decodeValue (Decode.map2 (\current local -> Read { current = current, local = local }) (Decode.field "current" Decode.string) (Decode.field "branches" (Decode.list Decode.string))) value)
              }
            , Cmd.none
            )

        GotLabels labels ->
            ( { model | labels = labels }, Cmd.none )

        SwitchTo name ->
            ( { model | switching = Switching name }, Live.attempt (SwitchedTo name) (Git.gitCheckout (Encode.object [ ( "branch", Encode.string name ) ])) )

        SwitchedTo name outcome ->
            ( { model
                | switching =
                    case outcome of
                        Ok _ ->
                            Quiet

                        Err reason ->
                            Refused name reason
              }
            , Cmd.none
            )


view : Model -> Widget.Widget Msg
view model =
    case model.checkout of
        Unread ->
            Widget.column [ Widget.label "Branches", Widget.skeleton 4 ]

        Read checkout ->
            let
                agents name =
                    String.startsWith "teaide/" name

                yours =
                    List.filter (\name -> not (agents name)) checkout.local

                goals =
                    List.filter (\label -> String.isEmpty label.agent && List.member label.branch checkout.local) model.labels

                workers goal =
                    List.filter (\label -> label.goal == goal.goal && not (String.isEmpty label.agent) && List.member label.branch checkout.local) model.labels

                unknown =
                    List.filter (\name -> agents name && not (List.any (\label -> label.branch == name) model.labels)) checkout.local

                mine name =
                    Widget.row
                        { icon = Just Widget.BranchIcon
                        , title = name
                        , detail =
                            if name == checkout.current then
                                "Your checkout is on it"

                            else
                                ""
                        , meta =
                            case model.switching of
                                Switching target ->
                                    if target == name then
                                        "switching…"

                                    else
                                        ""

                                _ ->
                                    ""
                        , pick =
                            if name == checkout.current then
                                Widget.Picked

                            else
                                Widget.Unpicked
                        , run =
                            if name == checkout.current then
                                Nothing

                            else
                                Just (Tell (SwitchTo name))
                        }

                goalRow goal =
                    Widget.row
                        { icon = Just Widget.BotIcon
                        , title = goal.title
                        , detail = goal.branch ++ " · accepted changes merge here"
                        , meta = ""
                        , pick = Widget.Unpicked
                        , run = Just (Action.Switch "Diff")
                        }

                workerRow worker =
                    Widget.row
                        { icon = Just Widget.BranchIcon
                        , title = worker.agentTitle
                        , detail = worker.branch ++ " · writes in " ++ worker.worktree
                        , meta = ""
                        , pick = Widget.Unpicked
                        , run = Nothing
                        }
            in
            Widget.column
                ([ Widget.label "Branches"
                 , Widget.muted
                    ("Agents never write on "
                        ++ checkout.current
                        ++ ": each writes in a worktree and on a branch of its own. A change you accept merges into its goal's branch; Bring into "
                        ++ checkout.current
                        ++ ", on Diff, merges that into yours after showing what it brings."
                    )
                 ]
                    ++ (case model.switching of
                            Refused name reason ->
                                [ Widget.notification Widget.Error ("Could not switch to " ++ name) reason ]

                            _ ->
                                []
                       )
                    ++ [ Widget.label ("Your branches · " ++ String.fromInt (List.length yours))
                       , Widget.column (List.map mine yours)
                       , Widget.label ("Agents' branches · " ++ String.fromInt (List.length goals + List.length unknown))
                       ]
                    ++ (case ( goals, unknown ) of
                            ( [], [] ) ->
                                [ Widget.muted "None yet: a goal the agents work on gets its branch here." ]

                            _ ->
                                List.concatMap (\goal -> goalRow goal :: List.map workerRow (workers goal)) goals
                                    ++ List.map
                                        (\name ->
                                            Widget.row { icon = Just Widget.BotIcon, title = name, detail = "A goal no longer in this project's log", meta = "", pick = Widget.Unpicked, run = Nothing }
                                        )
                                        unknown
                       )
                )
