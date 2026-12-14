module Rules exposing (main)

import Agents
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget


{-| Which work a rule is for, as agents.rules says.
-}
type Scope
    = Always
    | Within String
    | Globs (List String)
    | OnRequest String


{-| Why a rule applies to the path asked about.
-}
type Reason
    = Applies
    | Inside String String
    | Touches String String
    | Listed


{-| How much of a rule fit under the prompt's cap.
-}
type Fit
    = Whole
    | Clipped Int Int
    | LeftOut


type alias Rule =
    { path : String, scope : Scope, bytes : Int }


type alias Applied =
    { path : String, scope : Scope, reason : Reason, fit : Fit }


{-| The answer for the path the person asked about.
-}
type Probe
    = Unasked
    | Probing String
    | Probed String (List Applied)
    | Failed String


type alias Model =
    { rules : Feed (List Rule), draft : String, probe : Probe }


type Msg
    = GotRules Decode.Value
    | Typed String
    | Check
    | Checked String (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { rules = Feed.Waiting, draft = "app/api/posts/route.ts", probe = Unasked }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Agents.rulesFeed (Encode.object []) GotRules
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotRules value ->
            ( { model | rules = Feed.decode (Decode.field "rules" (Decode.list rule)) value }, Cmd.none )

        Typed text ->
            ( { model | draft = text }, Cmd.none )

        Check ->
            ( { model | probe = Probing model.draft }
            , Live.attempt (Checked model.draft) (Agents.rules (Encode.object [ ( "path", Encode.string model.draft ) ]))
            )

        Checked path (Ok value) ->
            ( { model
                | probe =
                    case Decode.decodeValue (Decode.field "rules" (Decode.list applied)) value of
                        Ok found ->
                            Probed path found

                        Err error ->
                            Failed (Decode.errorToString error)
              }
            , Cmd.none
            )

        Checked _ (Err reason) ->
            ( { model | probe = Failed reason }, Cmd.none )


constructor : Decode.Decoder String
constructor =
    Decode.oneOf [ Decode.string, Decode.index 0 Decode.string ]


scope : Decode.Decoder Scope
scope =
    constructor
        |> Decode.andThen
            (\word ->
                case word of
                    "always" ->
                        Decode.succeed Always

                    "within" ->
                        Decode.index 1 (Decode.map Within (Decode.field "directory" Decode.string))

                    "globs" ->
                        Decode.index 1 (Decode.map Globs (Decode.field "globs" (Decode.list Decode.string)))

                    "on_request" ->
                        Decode.index 1 (Decode.map OnRequest (Decode.field "description" Decode.string))

                    other ->
                        Decode.fail other
            )


rule : Decode.Decoder Rule
rule =
    Decode.map3 Rule (Decode.field "path" Decode.string) (Decode.field "scope" scope) (Decode.field "bytes" Decode.int)


applied : Decode.Decoder Applied
applied =
    Decode.map4 Applied
        (Decode.field "path" Decode.string)
        (Decode.field "scope" scope)
        (Decode.field "reason"
            (constructor
                |> Decode.andThen
                    (\word ->
                        case word of
                            "always" ->
                                Decode.succeed Applies

                            "inside" ->
                                Decode.index 1 (Decode.map2 Inside (Decode.field "path" Decode.string) (Decode.field "directory" Decode.string))

                            "touches" ->
                                Decode.index 1 (Decode.map2 Touches (Decode.field "path" Decode.string) (Decode.field "glob" Decode.string))

                            "listed" ->
                                Decode.succeed Listed

                            other ->
                                Decode.fail other
                    )
            )
        )
        (Decode.field "fit"
            (constructor
                |> Decode.andThen
                    (\word ->
                        case word of
                            "whole" ->
                                Decode.succeed Whole

                            "clipped" ->
                                Decode.index 1 (Decode.map2 Clipped (Decode.field "kept" Decode.int) (Decode.field "total" Decode.int))

                            "left_out" ->
                                Decode.succeed LeftOut

                            other ->
                                Decode.fail other
                    )
            )
        )


scopeText : Scope -> String
scopeText given =
    case given of
        Always ->
            "Every session"

        Within directory ->
            "Files under " ++ directory ++ "/"

        Globs globs ->
            "Files matching " ++ String.join ", " globs

        OnRequest description ->
            "On request: " ++ description


reasonText : Reason -> String
reasonText given =
    case given of
        Applies ->
            "Always applies"

        Inside path directory ->
            path ++ " is under " ++ directory ++ "/"

        Touches path glob ->
            path ++ " matches " ++ glob

        Listed ->
            "Listed; the agent reads it when it needs it"


fitText : Fit -> Widget.Widget Msg
fitText given =
    case given of
        Whole ->
            Widget.tag Widget.Green "In full"

        Clipped kept total ->
            Widget.tag Widget.Magenta ("Clipped to " ++ String.fromInt kept ++ " of " ++ String.fromInt total ++ " bytes")

        LeftOut ->
            Widget.tag Widget.Red "Left out: over the size cap"


view : Model -> Widget.Widget Msg
view model =
    Widget.column
        [ Widget.panel "Project rules"
            [ case model.rules of
                Feed.Waiting ->
                    Widget.skeleton 3

                Ready [] ->
                    Widget.muted "No AGENTS.md and no .teaide/rules/*.md in this project yet."

                Ready rules ->
                    Widget.table [ "File", "Applies to", "Size" ]
                        (List.map (\known -> [ Widget.code known.path, Widget.text (scopeText known.scope), Widget.muted (String.fromInt known.bytes ++ " bytes") ]) rules)

                Refused error ->
                    Widget.notification Widget.Error "The agents integration refused" (Encode.encode 0 error)

                Garbled report ->
                    Widget.notification Widget.Error "The agents integration answered something else" report
            ]
        , Widget.panel "Which rules apply to a file"
            [ Widget.line [ Widget.textInput "Path" "app/api/posts/route.ts" Typed, Widget.button "Check" Check ]
            , case model.probe of
                Unasked ->
                    Widget.muted "Agents get the rules that apply to the files they touch."

                Probing path ->
                    Widget.loading Widget.Active ("Checking " ++ path)

                Probed path [] ->
                    Widget.muted ("No rule applies to " ++ path ++ ".")

                Probed _ found ->
                    Widget.table [ "File", "Why", "In the prompt" ]
                        (List.map (\given -> [ Widget.code given.path, Widget.text (reasonText given.reason), fitText given.fit ]) found)

                Failed reason ->
                    Widget.notification Widget.Error "The rules could not be checked" reason
            ]
        ]
