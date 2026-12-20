module Layer exposing
    ( Context
    , Core
    , Facts
    , Layer
    , Layered
    , Mode(..)
    , Scope(..)
    , Base
    , State(..)
    , Why(..)
    , addCommand
    , addRule
    , addStatus
    , bind
    , checkout
    , listen
    , make
    , program
    , setting
    , unknown
    , withLayout
    )

{-| The workspace program (docs/os.md §2): a stack of layers over a starter. A layer is a pure function from a context and the desktop below it to a new desktop; it lives in a file of its scope (the organization, a team, a role, the project, the person, the person in this project) and exposes `layer`:

    module Personal exposing (layer)

    import Action exposing (Action(..))
    import Desktop exposing (Side(..), StatusShows(..))
    import Layer

    layer : Layer.Layer msg
    layer =
        Layer.make "Deploys"
            (\_ desktop ->
                Layer.addStatus
                    { id = "deploys", side = Leading, rank = 9, shows = Fact { icon = Nothing, text = "Deploys: 2 running", tip = "Deploys", run = Nothing } }
                    desktop
            )

The core writes the program that applies them in order, from the starter up, and hot-reloads it when a file changes; a layer that does not build leaves the last good desktop running. To drop something from below, use ordinary Elm (`List.filter`).

-}

import Desktop exposing (Binding, Command, Desktop, Layout, Rule, StatusItem)
import Json.Decode as Decode
import Live


{-| How one scope changes the desktop below it: a name and a function from the context and the desktop below to a new desktop, built only with `make`.
-}
type Layer msg
    = Layer { name : String, extend : Context -> Desktop msg -> Desktop msg }


{-| What a layer may read: the agents at work and those that need the person, the branch, whether the stack runs in safe mode, every layer the core found with its state, the layers this program applies (by path), and the settings resolved across scopes.
-}
type alias Context =
    { agents : { running : Int, needYou : Int }
    , branch : Maybe String
    , mode : Mode
    , stack : List Layered
    , applied : List String
    , settings : List ( String, Decode.Value )
    }


{-| Whether the core runs every layer or the starter alone (`teaide --safe`).
-}
type Mode
    = Full
    | Safe


{-| A layer the core found: its scope, its file, and how it stands.
-}
type alias Layered =
    { scope : Scope, path : String, state : State }


{-| Where a layer comes from, from the bottom of the stack to the top.
-}
type Scope
    = Starter
    | Org
    | Team String
    | Role String
    | Project
    | Person
    | PersonHere


{-| How a layer stands: applied, kept at its last good version because its file does not build now (with the report), or off.
-}
type State
    = On
    | Kept String
    | Off Why


{-| Why a layer is off: safe mode, its file does not build and no good version of it ever ran (with the report), or a layer under it broke and the stack fell back below that one (its path).
-}
type Why
    = SafeMode
    | Broken String
    | Above String


{-| What the core tells every program of the stack.
-}
type alias Core =
    { mode : Mode, stack : List Layered, settings : List ( String, Decode.Value ) }


{-| What the starter knows besides the core's part.
-}
type alias Facts =
    { core : Core, agents : { running : Int, needYou : Int }, branch : Maybe String }


{-| The starter, the program at the bottom of the stack: a Live program whose view is a desktop drawn for a context, and the facts it knows.
-}
type alias Base model msg =
    { init : ( model, Cmd msg )
    , update : msg -> model -> ( model, Cmd msg )
    , subscriptions : model -> Sub msg
    , desktop : Context -> model -> Desktop msg
    , facts : model -> Facts
    }


make : String -> (Context -> Desktop msg -> Desktop msg) -> Layer msg
make name extend =
    Layer { name = name, extend = extend }


unknown : Core
unknown =
    { mode = Full, stack = [], settings = [] }


listen : (Core -> msg) -> Sub msg
listen toMsg =
    let
        constructor =
            Decode.oneOf [ Decode.string, Decode.index 0 Decode.string ]

        scope =
            constructor
                |> Decode.andThen
                    (\word ->
                        case word of
                            "org" ->
                                Decode.succeed Org

                            "team" ->
                                Decode.index 1 (Decode.map Team (Decode.field "name" Decode.string))

                            "role" ->
                                Decode.index 1 (Decode.map Role (Decode.field "name" Decode.string))

                            "project" ->
                                Decode.succeed Project

                            "person" ->
                                Decode.succeed Person

                            "person_here" ->
                                Decode.succeed PersonHere

                            _ ->
                                Decode.succeed Starter
                    )

        state =
            constructor
                |> Decode.andThen
                    (\word ->
                        case word of
                            "kept" ->
                                Decode.index 1 (Decode.map Kept (Decode.field "report" Decode.string))

                            "safe" ->
                                Decode.succeed (Off SafeMode)

                            "broken" ->
                                Decode.index 1 (Decode.map (\report -> Off (Broken report)) (Decode.field "report" Decode.string))

                            "above" ->
                                Decode.index 1 (Decode.map (\path -> Off (Above path)) (Decode.field "path" Decode.string))

                            _ ->
                                Decode.succeed On
                    )

        core =
            Decode.map3 Core
                (Decode.field "mode" (Decode.map (\mode -> if mode == "safe" then Safe else Full) Decode.string))
                (Decode.field "stack" (Decode.list (Decode.map3 Layered (Decode.field "scope" scope) (Decode.field "path" Decode.string) (Decode.field "state" state))))
                (Decode.field "settings" (Decode.list (Decode.map2 Tuple.pair (Decode.field "key" Decode.string) (Decode.field "value" Decode.value))))
    in
    Live.listen "workspace.context" (\value -> toMsg (Result.withDefault unknown (Decode.decodeValue core value)))


checkout : (Decode.Value -> msg) -> Sub msg
checkout toMsg =
    Live.listen "mcp:git/git_status?{}" toMsg


program : Base model msg -> List ( String, Layer msg ) -> Live.Program model msg (Desktop msg)
program base layers =
    let
        drawn model =
            let
                facts =
                    base.facts model

                context =
                    { agents = facts.agents
                    , branch = facts.branch
                    , mode = facts.core.mode
                    , stack = facts.core.stack
                    , applied = List.map Tuple.first layers
                    , settings = facts.core.settings
                    }

                layered =
                    List.foldl (\( _, Layer each ) below -> each.extend context below) (base.desktop context model) layers

                hiddenItems =
                    Maybe.withDefault [] (setting "statusBar.hidden" (Decode.list Decode.string) context)
            in
            { layered | status = List.filter (\item -> not (List.member item.id hiddenItems)) layered.status }
    in
    Live.program { init = base.init, update = base.update, view = drawn, subscriptions = base.subscriptions }


setting : String -> Decode.Decoder a -> Context -> Maybe a
setting key decoder context =
    List.head
        (List.filterMap
            (\( name, value ) ->
                if name == key then
                    Result.toMaybe (Decode.decodeValue decoder value)

                else
                    Nothing
            )
            context.settings
        )


addStatus : StatusItem msg -> Desktop msg -> Desktop msg
addStatus item desktop =
    { desktop | status = List.filter (\each -> each.id /= item.id) desktop.status ++ [ item ] }


withLayout : Layout -> Desktop msg -> Desktop msg
withLayout layout desktop =
    if List.any (\each -> each.name == layout.name) desktop.layouts then
        { desktop
            | layouts =
                List.map
                    (\each ->
                        if each.name == layout.name then
                            layout

                        else
                            each
                    )
                    desktop.layouts
        }

    else
        { desktop | layouts = desktop.layouts ++ [ layout ] }


addCommand : Command msg -> Desktop msg -> Desktop msg
addCommand command desktop =
    { desktop | commands = List.filter (\each -> each.id /= command.id) desktop.commands ++ [ command ] }


bind : Binding msg -> Desktop msg -> Desktop msg
bind binding desktop =
    { desktop | keys = List.filter (\each -> each.chord /= binding.chord) desktop.keys ++ [ binding ] }


addRule : Rule msg -> Desktop msg -> Desktop msg
addRule rule desktop =
    { desktop | rules = desktop.rules ++ [ rule ] }
