module External exposing (Filter(..), checksLine, filterKey, filters, hunks, keep, signalText, vendorName, vendorTag)

{-| Pull requests from GitHub in the review queue: who wrote them as people read it, the vendor filter, and a pull request's patch as the hunks the review document diffs.
-}

import Board exposing (Board, Pending(..))
import Html exposing (Html)
import Html.Attributes exposing (attribute, class)
import Protocol exposing (CheckState(..), PullCheck, Signal(..), Vendor(..))


{-| Which items of the queue the person looks at: everything, the work of TeaIDE's own agents, or one vendor's pull requests.
-}
type Filter
    = Everything
    | OurAgents
    | OneVendor Vendor


vendorName : Vendor -> String
vendorName vendor =
    case vendor of
        ClaudeCode ->
            "Claude Code"

        Codex ->
            "Codex"

        Cursor ->
            "Cursor"

        Copilot ->
            "Copilot"

        Devin ->
            "Devin"

        OtherBot ->
            "Another bot"

        Human ->
            "A person"


vendorTag : Vendor -> Html msg
vendorTag vendor =
    Html.node "cds-tag"
        [ attribute "size" "sm"
        , attribute "data-vendor" (filterKey (OneVendor vendor))
        , attribute "type"
            (case vendor of
                ClaudeCode ->
                    "purple"

                Codex ->
                    "teal"

                Cursor ->
                    "cyan"

                Copilot ->
                    "blue"

                Devin ->
                    "magenta"

                OtherBot ->
                    "cool-gray"

                Human ->
                    "gray"
            )
        ]
        [ Html.text (vendorName vendor) ]


signalText : Signal -> String
signalText signal =
    case signal of
        ByAuthor by ->
            "opened by " ++ by.login

        ByTrailer by ->
            "commit trailer “" ++ by.trailer ++ "”"

        ByMarker by ->
            "its description has “" ++ by.marker ++ "”"

        ByCheck by ->
            "a check run by the " ++ by.app ++ " app"

        ByLabel by ->
            "the label " ++ by.label

        ByBranch by ->
            "the branch " ++ by.branch


checksLine : List PullCheck -> Html msg
checksLine checks =
    let
        counted state =
            List.length (List.filter (\check -> check.state == state) checks)

        part state word tone =
            if counted state == 0 then
                []

            else
                [ Html.span [ class ("ext-check cds--type-label-01 " ++ tone), attribute "data-check" word ] [ Html.text (String.fromInt (counted state) ++ " " ++ word) ] ]
    in
    Html.span [ class "ext-checks" ]
        (if List.isEmpty checks then
            [ Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text "No checks" ] ]

         else
            part CheckFailed "failed" "tone-danger"
                ++ part CheckPending "pending" "tone-caution"
                ++ part CheckPassed "passed" "tone-good"
                ++ part CheckNeutral "skipped" "tone-muted"
        )


{-| The hunks of a unified patch, each with its header and the text before and after it.
-}
hunks : String -> List { header : String, before : String, after : String }
hunks patch =
    let
        close current found =
            case current of
                Just ( header, before, after ) ->
                    found ++ [ { header = header, before = String.join "\n" (List.reverse before), after = String.join "\n" (List.reverse after) } ]

                Nothing ->
                    found

        step line ( current, found ) =
            if String.startsWith "@@" line then
                ( Just ( line, [], [] ), close current found )

            else
                case current of
                    Nothing ->
                        ( current, found )

                    Just ( header, before, after ) ->
                        if String.startsWith "+" line then
                            ( Just ( header, before, String.dropLeft 1 line :: after ), found )

                        else if String.startsWith "-" line then
                            ( Just ( header, String.dropLeft 1 line :: before, after ), found )

                        else if String.startsWith "\\" line then
                            ( current, found )

                        else
                            ( Just ( header, String.dropLeft 1 line :: before, String.dropLeft 1 line :: after ), found )

        ( last, done ) =
            List.foldl step ( Nothing, [] ) (String.lines patch)
    in
    close last done


filterKey : Filter -> String
filterKey filter =
    case filter of
        Everything ->
            "all"

        OurAgents ->
            "teaide"

        OneVendor vendor ->
            case vendor of
                ClaudeCode ->
                    "claude_code"

                Codex ->
                    "codex"

                Cursor ->
                    "cursor"

                Copilot ->
                    "copilot"

                Devin ->
                    "devin"

                OtherBot ->
                    "other_bot"

                Human ->
                    "human"


keep : Filter -> Pending -> Bool
keep filter pending =
    case ( filter, pending ) of
        ( Everything, _ ) ->
            True

        ( OurAgents, External _ ) ->
            False

        ( OurAgents, _ ) ->
            True

        ( OneVendor vendor, External pull ) ->
            pull.snapshot.attribution.vendor == vendor

        ( OneVendor _, _ ) ->
            False


{-| The filters worth offering for a queue, with how many items each keeps: everything, TeaIDE's agents when they wait on the person, and each vendor that has a pull request waiting.
-}
filters : Board -> List ( Filter, Int )
filters board =
    let
        pending =
            Board.queue board

        counted filter =
            ( filter, List.length (List.filter (keep filter) pending) )
    in
    ( Everything, List.length pending )
        :: List.filter (\( _, count ) -> count > 0)
            (counted OurAgents :: List.map (\vendor -> counted (OneVendor vendor)) [ ClaudeCode, Codex, Cursor, Copilot, Devin, OtherBot, Human ])
