module Outage exposing (shown)

{-| What a widget shows above its own drawing, at every width, when an integration it reads gives it nothing: in plain words why, and what to do (set the secret it lacks, sign in, wait for the retry, turn it on).
-}

import Json.Decode as Decode
import Protocol
import Widget exposing (Direction(..), Support(..), Widget(..))


{-| Why an integration gives a widget nothing.
-}
type Reason
    = Off
    | Secrets (List String)
    | SignIn String
    | Broken String
    | Again { said : String, seconds : Int }


{-| An integration the widget reads that gives it nothing, with its title, the secrets its live side needs, and why.
-}
type alias Down =
    { name : String, title : String, needs : List String, reason : Reason }


shown : Decode.Value -> String -> ({ integration : String, variable : String } -> String -> msg) -> Maybe (Widget msg)
shown catalog sources keep =
    let
        read =
            List.filter (\source -> not (String.isEmpty source)) (List.map String.trim (String.split "," sources))

        problem error =
            let
                carried decoder =
                    Decode.decodeValue (Decode.index 1 (Decode.index 1 decoder)) error
            in
            case ( Decode.decodeValue (Decode.index 1 Protocol.constructorDecoder) error, carried (Decode.field "code" Decode.int) ) of
                ( Ok "exited", Ok code ) ->
                    case Result.withDefault "" (carried (Decode.field "said" Decode.string)) of
                        "" ->
                            "Its server exited with code " ++ String.fromInt code ++ "."

                        words ->
                            "Its server exited with code "
                                ++ String.fromInt code
                                ++ ": "
                                ++ words
                                ++ (case String.right 1 words of
                                        "." ->
                                            ""

                                        _ ->
                                            "."
                                   )

                ( Ok "missing_program", _ ) ->
                    "Its program is not installed: " ++ Result.withDefault "" (carried Decode.string)

                ( Ok "closed", _ ) ->
                    "Its server closed the connection."

                ( Ok "silent", _ ) ->
                    "Its server did not answer within 30 seconds."

                ( Ok code, _ ) ->
                    "It failed: " ++ String.replace "_" " " code ++ "."

                ( Err _, _ ) ->
                    "It failed."

        reason =
            Protocol.constructorDecoder
                |> Decode.andThen
                    (\constructor ->
                        case constructor of
                            "off" ->
                                Decode.succeed Off

                            "needs_secrets" ->
                                Decode.index 1 (Decode.map Secrets (Decode.field "variables" (Decode.list Decode.string)))

                            "needs_auth" ->
                                Decode.index 1 (Decode.map SignIn (Decode.field "url" Decode.string))

                            "authorizing" ->
                                Decode.index 1 (Decode.map SignIn (Decode.field "url" Decode.string))

                            "failed" ->
                                Decode.index 1 (Decode.map (\error -> Broken (problem error)) (Decode.field "error" Decode.value))

                            "restarting" ->
                                Decode.index 1
                                    (Decode.map2 (\error retryIn -> Again { said = problem error, seconds = ceiling retryIn })
                                        (Decode.field "error" Decode.value)
                                        (Decode.field "retry_in" Decode.float)
                                    )

                            other ->
                                Decode.fail other
                    )

        down =
            Decode.map4 Down
                (Decode.field "name" Decode.string)
                (Decode.field "title" Decode.string)
                (Decode.oneOf [ Decode.field "needs" (Decode.list Decode.string), Decode.succeed [] ])
                (Decode.field "link" reason)

        downs =
            List.filter (\found -> List.member found.name read)
                (Result.withDefault []
                    (Decode.decodeValue (Decode.list (Decode.oneOf [ Decode.map Just down, Decode.succeed Nothing ])) catalog
                        |> Result.map (List.filterMap identity)
                    )
                )

        secrets found variables =
            List.map
                (\variable ->
                    Secret
                        { variable = variable
                        , about = "Kept in the Keychain and given only to " ++ found.title ++ "'s server, which starts again live with it."
                        , onKeep = keep { integration = found.name, variable = variable }
                        }
                )
                variables

        said found =
            case found.reason of
                Off ->
                    [ Notification { kind = Warning, title = found.title ++ " is off", subtitle = "This widget reads " ++ found.title ++ " and gets nothing from it. Turn it on in Integrations." } ]

                Secrets variables ->
                    Notification { kind = Warning, title = found.title ++ " is not connected", subtitle = "Its live side needs " ++ String.join ", " variables ++ ". Set it here and this widget fills in." }
                        :: secrets found variables

                SignIn url ->
                    [ Notification { kind = Warning, title = found.title ++ " needs you to sign in", subtitle = "This widget fills in once you have signed in." }
                    , ExternalLink { label = "Sign in to " ++ found.title, url = url }
                    ]

                Broken words ->
                    Notification { kind = Error, title = found.title ++ " is not connected", subtitle = words ++ " This widget fills in once it is; check its secrets here or in Integrations." }
                        :: secrets found found.needs

                Again again ->
                    Notification { kind = Error, title = found.title ++ " failed; it tries again in " ++ String.fromInt again.seconds ++ " s", subtitle = again.said ++ " This widget fills in once it answers." }
                        :: secrets found found.needs
    in
    case downs of
        [] ->
            Nothing

        _ :: _ ->
            Just (Stack Column (List.concatMap said downs))
