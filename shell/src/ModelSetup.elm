module ModelSetup exposing (Key(..), Provider(..), Setup(..), blocker, decoder, detail, name)

{-| The model a project's agents use, as the core reads it from the project's `.teaide/model.json` (`node.here`, `node.recent`), and whether the key it needs is at hand.
-}

import Json.Decode as Decode


type Provider
    = Anthropic String
    | Endpoint { model : String, baseUrl : String }
    | Command String
    | Replay String


type Key
    = NotNeeded
    | Present String
    | Missing String


type Setup
    = Unset
    | Unreadable String
    | Set { provider : Provider, key : Key }


decoder : Decode.Decoder Setup
decoder =
    let
        text member =
            Decode.oneOf [ Decode.field member Decode.string, Decode.succeed "" ]

        provider =
            Decode.field "provider" Decode.string
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "anthropic" ->
                                Decode.map Anthropic (text "model")

                            "openai" ->
                                Decode.map2 (\model baseUrl -> Endpoint { model = model, baseUrl = baseUrl }) (text "model") (text "base_url")

                            "command" ->
                                Decode.map Command (text "command")

                            "replay" ->
                                Decode.map Replay (text "script")

                            other ->
                                Decode.fail other
                    )

        key =
            Decode.field "key" Decode.string
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "present" ->
                                Decode.map Present (text "variable")

                            "missing" ->
                                Decode.map Missing (text "variable")

                            _ ->
                                Decode.succeed NotNeeded
                    )
    in
    Decode.field "state" Decode.string
        |> Decode.andThen
            (\state ->
                case state of
                    "set" ->
                        Decode.map2 (\found needed -> Set { provider = found, key = needed }) provider key

                    "unreadable" ->
                        Decode.map Unreadable (text "reason")

                    _ ->
                        Decode.succeed Unset
            )


blocker : Setup -> Maybe String
blocker setup =
    case setup of
        Set { key } ->
            case key of
                Missing variable ->
                    Just (variable ++ " is not set")

                Present _ ->
                    Nothing

                NotNeeded ->
                    Nothing

        Unset ->
            Just "No model yet"

        Unreadable _ ->
            Just "The model file needs a look"


name : Setup -> String
name setup =
    case setup of
        Set { provider } ->
            case provider of
                Anthropic model ->
                    "Anthropic · " ++ model

                Endpoint endpoint ->
                    "OpenAI-compatible · " ++ endpoint.model

                Command command ->
                    "Local command · " ++ command

                Replay script ->
                    "Replay · " ++ script

        Unset ->
            "No model yet"

        Unreadable _ ->
            "The model file needs a look"


detail : Setup -> String
detail setup =
    case setup of
        Set { provider, key } ->
            case ( provider, key ) of
                ( Replay _, _ ) ->
                    "Recorded turns; no tokens are spent and no key is needed."

                ( Command _, _ ) ->
                    "A program on this machine answers; no key is needed."

                ( Endpoint endpoint, Present variable ) ->
                    endpoint.baseUrl ++ " answers; its key comes from " ++ variable ++ "."

                ( Endpoint endpoint, _ ) ->
                    endpoint.baseUrl ++ " answers, with no key."

                ( Anthropic _, Present variable ) ->
                    "Its key comes from " ++ variable ++ "."

                ( Anthropic _, Missing variable ) ->
                    variable ++ " is not set, so agents cannot start."

                ( Anthropic _, NotNeeded ) ->
                    ""

        Unset ->
            "Agents need a model before they can start."

        Unreadable reason ->
            ".teaide/model.json has an error: " ++ reason
