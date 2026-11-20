module Libraries exposing (main)

import Dict
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Ocaml
import Widget


{-| What dune builds from a stanza.
-}
type Kind
    = Library
    | Executable


{-| Whether a unit is part of the project or installed in the switch.
-}
type Origin
    = Project
    | Installed


{-| A library or executable dune describes.
-}
type alias Component =
    { name : String, kind : Kind, origin : Origin, dir : String, requires : List String, modules : List String }


{-| Which units the graph shows.
-}
type Scope
    = ProjectOnly
    | WithInstalled


type Model
    = Model { units : Feed (List Component), scope : Scope, picked : Maybe String }


type Msg
    = GotUnits (Result String Decode.Value)
    | Refresh
    | Show Scope
    | Pick String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { units = Waiting, scope = ProjectOnly, picked = Nothing }, Live.attempt GotUnits (Ocaml.ocamlDescribe (Encode.object [])) )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotUnits (Ok value) ->
            let
                kind =
                    Decode.string |> Decode.map (\word -> if word == "library" then Library else Executable)

                origin =
                    Decode.string |> Decode.map (\word -> if word == "project" then Project else Installed)

                unit =
                    Decode.map6 Component
                        (Decode.field "name" Decode.string)
                        (Decode.field "kind" kind)
                        (Decode.field "origin" origin)
                        (Decode.field "dir" Decode.string)
                        (Decode.field "requires" (Decode.list Decode.string))
                        (Decode.field "modules" (Decode.list Decode.string))
            in
            ( Model { model | units = Feed.decode (Decode.field "units" (Decode.list unit)) value }, Cmd.none )

        GotUnits (Err why) ->
            ( Model { model | units = Refused (Encode.string why) }, Cmd.none )

        Refresh ->
            ( Model { model | units = Waiting }, Live.attempt GotUnits (Ocaml.ocamlDescribe (Encode.object [])) )

        Show scope ->
            ( Model { model | scope = scope }, Cmd.none )

        Pick name ->
            ( Model { model | picked = Just name }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        graph units =
            let
                own =
                    List.filter (\unit -> unit.origin == Project) units

                needed =
                    List.concatMap .requires own

                shown =
                    case model.scope of
                        ProjectOnly ->
                            own

                        WithInstalled ->
                            own ++ List.filter (\unit -> unit.origin == Installed && List.member unit.name needed) units

                shownNames =
                    List.map .name shown

                byName =
                    Dict.fromList (List.map (\unit -> ( unit.name, unit )) shown)

                levels =
                    let
                        settle rounds placed =
                            let
                                next =
                                    Dict.map
                                        (\name unit -> 1 + Maybe.withDefault (-1) (List.maximum (List.filterMap (\other -> if other == name then Nothing else Dict.get other placed) unit.requires)))
                                        byName
                            in
                            if next == placed || rounds == 0 then
                                next

                            else
                                settle (rounds - 1) next
                    in
                    settle 32 Dict.empty

                layers =
                    Dict.foldl
                        (\name level found -> Maybe.withDefault found (Maybe.map (\unit -> Dict.update level (\at -> Just (unit :: Maybe.withDefault [] at)) found) (Dict.get name byName)))
                        Dict.empty
                        levels

                deepest =
                    Maybe.withDefault 0 (List.maximum (Dict.keys layers))

                nodes =
                    List.concatMap
                        (\( level, members ) ->
                            List.indexedMap
                                (\row unit ->
                                    { id = unit.name
                                    , x = (deepest - level) * 340
                                    , y = row * 96
                                    , width = 300
                                    , height = 72
                                    , body =
                                        Widget.column
                                            [ Widget.link unit.name (Pick unit.name)
                                            , Widget.tag
                                                (case ( unit.origin, unit.kind ) of
                                                    ( Installed, _ ) ->
                                                        Widget.Gray

                                                    ( Project, Library ) ->
                                                        Widget.Blue

                                                    ( Project, Executable ) ->
                                                        Widget.Teal
                                                )
                                                (case ( unit.origin, unit.kind ) of
                                                    ( Installed, _ ) ->
                                                        "installed"

                                                    ( Project, Library ) ->
                                                        "library"

                                                    ( Project, Executable ) ->
                                                        "executable"
                                                )
                                            ]
                                    }
                                )
                                (List.sortBy .name members)
                        )
                        (Dict.toList layers)

                edges =
                    List.concatMap
                        (\unit -> List.filterMap (\other -> if List.member other shownNames then Just { from = unit.name, to = other, label = "" } else Nothing) unit.requires)
                        shown

                detail =
                    model.picked
                        |> Maybe.andThen (\name -> List.head (List.filter (\unit -> unit.name == name) units))
                        |> Maybe.map
                            (\unit ->
                                Widget.column
                                    [ Widget.heading unit.name
                                    , Widget.keyValue
                                        [ ( "Folder", unit.dir )
                                        , ( "Modules", String.join ", " unit.modules )
                                        , ( "Requires", String.join ", " unit.requires )
                                        , ( "Required by", String.join ", " (List.map .name (List.filter (\other -> List.member unit.name other.requires) units)) )
                                        ]
                                    ]
                            )
                        |> Maybe.withDefault (Widget.muted "Pick a unit in the graph to see its modules and what it requires.")
            in
            Widget.column
                [ Widget.line
                    [ Widget.stat "Libraries" (String.fromInt (List.length (List.filter (\unit -> unit.kind == Library) own)))
                    , Widget.stat "Executables" (String.fromInt (List.length (List.filter (\unit -> unit.kind == Executable) own)))
                    , Widget.stat "Installed libraries used" (String.fromInt (List.length (List.filter (\unit -> unit.origin == Installed && List.member unit.name needed) units)))
                    ]
                , Widget.dropdown "Show"
                    [ "Project units", "With the installed libraries they use" ]
                    (case model.scope of
                        ProjectOnly ->
                            "Project units"

                        WithInstalled ->
                            "With the installed libraries they use"
                    )
                    (\label -> Show (if label == "Project units" then ProjectOnly else WithInstalled))
                , Widget.canvas nodes edges
                , detail
                ]
    in
    Widget.panel "Libraries"
        [ case model.units of
            Waiting ->
                Widget.skeleton 8

            Refused error ->
                Widget.notification Widget.Error "dune describe did not answer" (Encode.encode 0 error)

            Garbled report ->
                Widget.notification Widget.Error "The description did not read" report

            Ready [] ->
                Widget.emptyState Widget.NoData "No dune units" "The project declares no libraries or executables." []

            Ready units ->
                graph units
        , Widget.tonedButton Widget.Normal "Describe again" Refresh
        ]
