module Ui.Callout exposing (asking)

{-| The callout (DESIGN.md "Callouts", C-P-NOTIF-7): a `$layer-01` block with a 3 px warning edge inside the region that
asked, a label-01 line saying what waits, the words of the asker, the call's details behind a small accordion when it
has any, and the decision as tertiary and ghost buttons, since the region may hold its surface's one primary.
-}

import Html
import Html.Attributes exposing (attribute, class)
import Ui
import Ui.Button
import Ui.Disclosure


asking : { key : String, label : String, words : String, details : List String, allow : msg, deny : msg } -> Ui.Block msg
asking spec =
    Ui.embed
        (Html.div [ class "w-callout w-callout-warning", attribute "data-asking" spec.key, attribute "role" "group", attribute "aria-label" spec.label ]
            ([ Html.p [ class "cds--type-label-01 w-callout-label" ] [ Html.text spec.label ]
             , Html.p [ class "cds--type-body-compact-01" ] [ Html.text spec.words ]
             ]
                ++ (case spec.details of
                        [] ->
                            []

                        lines ->
                            [ Ui.blockHtml
                                (Ui.Disclosure.accordion Ui.Disclosure.Small
                                    Ui.Disclosure.ChevronStart
                                    [ { title = "Details", openness = Ui.Disclosure.Shut, body = List.map (\line -> Ui.embed (Html.p [ class "cds--type-body-compact-01" ] [ Html.text line ])) lines } ]
                                )
                            ]
                   )
                ++ [ Ui.blockHtml
                        (Ui.stack Ui.Horizontal
                            Ui.Spacing03
                            [ Ui.Button.view Ui.Button.Tertiary Ui.Button.Small "Allow" spec.allow
                            , Ui.Button.view Ui.Button.Ghost Ui.Button.Small "Deny" spec.deny
                            ]
                        )
                   ]
            )
        )
