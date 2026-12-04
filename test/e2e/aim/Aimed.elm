port module Aimed exposing (main)

{-| The phone's composer on its own, for aim.mjs: the person's taps (Start a goal, Follow up on a goal, the composer's Sends to, the context picker and back, a reload) and goals that come and end, folded through Mobile one at a time; it draws the composer, and on a submit it tells the page where the words go, as Main sends them.
-}

import Aim
import Board
import Browser
import Composer
import Dict
import Html exposing (Html)
import Json.Decode as Decode
import Json.Encode as Encode
import Mobile
import Protocol


port steps : (Decode.Value -> msg) -> Sub msg


port told : Encode.Value -> Cmd msg


{-| A step of a run: a goal comes, a goal ends, or the person taps.
-}
type Step
    = Came String
    | Ended String
    | Started
    | Followed String
    | Picked
    | Reloaded
    | Submitted
    | Reset


type Msg
    = Stepped Decode.Value
    | Ignored


type alias Model =
    { mobile : Mobile.Model, board : Board.Board }


main : Program Decode.Value Model Msg
main =
    Browser.element
        { init = \_ -> ( fresh, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> steps Stepped
        }


fresh : Model
fresh =
    { mobile = Mobile.init "#/inbox", board = Board.empty }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Ignored ->
            ( model, Cmd.none )

        Stepped value ->
            let
                step =
                    Decode.field "kind" Decode.string
                        |> Decode.andThen
                            (\kind ->
                                case kind of
                                    "came" ->
                                        Decode.map Came (Decode.field "goal" Decode.string)

                                    "ended" ->
                                        Decode.map Ended (Decode.field "goal" Decode.string)

                                    "start" ->
                                        Decode.succeed Started

                                    "follow" ->
                                        Decode.map Followed (Decode.field "goal" Decode.string)

                                    "context" ->
                                        Decode.succeed Picked

                                    "reload" ->
                                        Decode.succeed Reloaded

                                    "submit" ->
                                        Decode.succeed Submitted

                                    _ ->
                                        Decode.succeed Reset
                            )

                went screen =
                    Tuple.first (Mobile.update (Mobile.Went screen) model.mobile)

                board =
                    model.board
            in
            case Result.withDefault Reset (Decode.decodeValue step value) of
                Came goal ->
                    ( { model | board = { board | goals = board.goals ++ [ { id = Protocol.GoalId goal, text = "Goal " ++ goal, agents = [], course = Board.Launched { budget = 1, branch = "teaide/" ++ goal, model = "" }, merged = 0, context = [], target = Nothing, follows = [], arranged = Board.Untouched } ] } }, told Encode.null )

                Ended goal ->
                    ( { model
                        | board =
                            { board
                                | goals =
                                    List.map
                                        (\found ->
                                            if found.id == Protocol.GoalId goal then
                                                { found | course = Board.Ended { budget = 1, branch = "teaide/" ++ goal, model = "" } (Protocol.Completed { merged = 0 }) }

                                            else
                                                found
                                        )
                                        board.goals
                            }
                      }
                    , told Encode.null
                    )

                Started ->
                    ( { model | mobile = went (Mobile.Compose Aim.Fresh) }, told Encode.null )

                Followed goal ->
                    ( { model | mobile = went (Mobile.Compose (Aim.Following (Protocol.GoalId goal))) }, told Encode.null )

                Picked ->
                    let
                        picking =
                            Tuple.first (Mobile.update (Mobile.Went (Mobile.Picking (Mobile.aim model.mobile))) model.mobile)
                    in
                    ( { model | mobile = Tuple.first (Mobile.update (Mobile.Went (Mobile.Compose (Mobile.aim picking))) picking) }, told Encode.null )

                Reloaded ->
                    ( { model | mobile = Mobile.init (Mobile.path model.mobile.screen) }, told Encode.null )

                Submitted ->
                    ( model
                    , told
                        (case Aim.next (Mobile.aim model.mobile) board.goals of
                            Aim.FreshGoal ->
                                Encode.object [ ( "sent", Encode.null ) ]

                            Aim.FollowUp follow ->
                                Encode.object [ ( "sent", Encode.string (Protocol.goalIdToString follow.goal) ) ]
                        )
                    )

                Reset ->
                    ( fresh, told Encode.null )


view : Model -> Html Msg
view model =
    case model.mobile.screen of
        Mobile.Compose chosen ->
            Html.div [] (Mobile.compose (context model) chosen)

        _ ->
            Html.text ""


context : Model -> Mobile.Context Msg
context model =
    { board = model.board
    , threads = []
    , notices = []
    , seen = 0
    , muted = []
    , composer = Composer.empty
    , draft = "words"
    , diagnoses = []
    , arguments = Dict.empty
    , device = Nothing
    , pages = []
    , drawn = Html.text ""
    , waits = []
    , start = Html.text ""
    , actions =
        { wrap = \_ -> Ignored
        , accept = \_ -> Ignored
        , returnWith = \_ _ -> Ignored
        , answer = \_ _ -> Ignored
        , consent = \_ _ -> Ignored
        , resolve = \_ _ -> Ignored
        , acceptLayer = \_ -> Ignored
        , declineLayer = \_ -> Ignored
        , answerAccess = \_ _ -> Ignored
        , rulePull = \_ _ -> Ignored
        , drafted = \_ -> Ignored
        , submitted = Ignored
        , composed = \_ -> Ignored
        , sought = \_ -> Ignored
        , picked = \_ -> Ignored
        , ask = \_ -> Ignored
        , searched = \_ -> Ignored
        , read = \_ -> Ignored
        , opened = \_ -> Ignored
        , prefer = \_ _ -> Ignored
        , stop = \_ -> Ignored
        , pushOn = Ignored
        , pushOff = Ignored
        , pushTest = Ignored
        , unpair = Ignored
        , ignored = Ignored
        }
    }
