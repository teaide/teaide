module Trust exposing (Answered(..), Msg(..), Trust, asked, empty, settled, update, view)

{-| The project's trust as the shell knows it: the core says at the start that it holds the project's code back, and the
system sheet asks once something the person opened needs it, whichever surface that is.
-}

import Html exposing (Html)
import Protocol
import Ui.Os


{-| What the core would run once allowed, and where.
-}
type alias Held =
    { runs : List String, folder : String }


{-| Whether the sheet shows: nothing needs the project's code yet, something does, or the person's yes is on its way.
-}
type Asking
    = Quiet
    | Asking
    | Granting


type Trust
    = Settled
    | Waiting Held Asking


{-| Where the yes was given: on the system sheet, or elsewhere.
-}
type Answered
    = OnTheSheet
    | Elsewhere


type Msg
    = Wanted
    | Allowed
    | Later


empty : Trust
empty =
    Settled


asked : Held -> Trust -> Trust
asked held trust =
    case trust of
        Settled ->
            Waiting held Quiet

        Waiting _ Granting ->
            Waiting held Asking

        Waiting _ asking ->
            Waiting held asking


settled : Trust -> ( Trust, Answered )
settled trust =
    case trust of
        Waiting _ Granting ->
            ( Settled, OnTheSheet )

        _ ->
            ( Settled, Elsewhere )


update : Msg -> Trust -> ( Trust, Maybe Protocol.Command )
update msg trust =
    case ( msg, trust ) of
        ( _, Settled ) ->
            ( Settled, Nothing )

        ( Wanted, Waiting held _ ) ->
            ( Waiting held Asking, Nothing )

        ( Allowed, Waiting held _ ) ->
            ( Waiting held Granting, Just (Protocol.TrustGrant { runs = held.runs }) )

        ( Later, Waiting held _ ) ->
            ( Waiting held Quiet, Nothing )


view : (Msg -> msg) -> Trust -> List (Html msg)
view sent trust =
    case trust of
        Waiting held Asking ->
            let
                project =
                    Maybe.withDefault held.folder (List.head (List.reverse (List.filter ((/=) "") (String.split "/" held.folder))))
            in
            [ Ui.Os.sheet
                { label = "▲ Needs you"
                , heading = "Let TeaIDE run code from " ++ project ++ "?"
                , close = sent Later
                , body =
                    [ Ui.Os.lede "TeaIDE has not run anything from this project before."
                    , Ui.Os.paragraph
                        [ Ui.Os.Prose ("To go on, it wants to run " ++ String.join ", " held.runs ++ " in ")
                        , Ui.Os.Mono held.folder
                        , Ui.Os.Prose ". Reading and editing files does not need this."
                        ]
                    ]
                , presses =
                    [ { weight = Ui.Os.Plain, label = "Not now", onPress = sent Later }
                    , { weight = Ui.Os.Lead, label = "Allow running code in " ++ project, onPress = sent Allowed }
                    ]
                }
            ]

        _ ->
            []
