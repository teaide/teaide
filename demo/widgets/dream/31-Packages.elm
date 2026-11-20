module Packages exposing (main)

import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Ocaml
import Widget


{-| Why the project has a package: it names it, only for tests or docs, or something else pulls it in.
-}
type Scope
    = Direct
    | Test
    | Transitive


{-| An opam package installed in the project's switch.
-}
type alias Package =
    { name : String, version : String, latest : String, scope : Scope }


{-| The switch and what it holds.
-}
type alias Switch =
    { prefix : Maybe String, packages : List Package }


{-| Which packages the table lists.
-}
type Filter
    = Everything
    | Only Scope
    | Outdated


type Model
    = Model { switch : Feed Switch, filter : Filter }


type Msg
    = GotSwitch (Result String Decode.Value)
    | Refresh
    | Filtered String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { switch = Waiting, filter = Only Direct }, Live.attempt GotSwitch (Ocaml.ocamlPackages (Encode.object [])) )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


filters : List ( String, Filter )
filters =
    [ ( "Direct", Only Direct ), ( "For tests", Only Test ), ( "Transitive", Only Transitive ), ( "Outdated", Outdated ), ( "All", Everything ) ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotSwitch (Ok value) ->
            let
                scope =
                    Decode.string
                        |> Decode.map
                            (\word ->
                                case word of
                                    "direct" ->
                                        Direct

                                    "test" ->
                                        Test

                                    _ ->
                                        Transitive
                            )

                package =
                    Decode.map4 Package
                        (Decode.field "name" Decode.string)
                        (Decode.field "version" Decode.string)
                        (Decode.field "latest" Decode.string)
                        (Decode.field "scope" scope)
            in
            ( Model { model | switch = Feed.decode (Decode.map2 Switch (Decode.field "switch" (Decode.nullable Decode.string)) (Decode.field "packages" (Decode.list package))) value }, Cmd.none )

        GotSwitch (Err why) ->
            ( Model { model | switch = Refused (Encode.string why) }, Cmd.none )

        Refresh ->
            ( Model { model | switch = Waiting }, Live.attempt GotSwitch (Ocaml.ocamlPackages (Encode.object [])) )

        Filtered label ->
            ( Model { model | filter = Maybe.withDefault model.filter (Maybe.map Tuple.second (List.head (List.filter (\( name, _ ) -> name == label) filters))) }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        outdated package =
            package.version /= package.latest

        kept package =
            case model.filter of
                Everything ->
                    True

                Only scope ->
                    package.scope == scope

                Outdated ->
                    outdated package

        body switch =
            let
                shown =
                    List.filter kept switch.packages
            in
            Widget.column
                [ Widget.line
                    [ Widget.stat "Installed" (String.fromInt (List.length switch.packages))
                    , Widget.stat "Direct" (String.fromInt (List.length (List.filter (\package -> package.scope == Direct) switch.packages)))
                    , Widget.stat "Outdated" (String.fromInt (List.length (List.filter outdated switch.packages)))
                    ]
                , Maybe.withDefault Widget.none (Maybe.map (\prefix -> Widget.muted ("Switch " ++ prefix)) switch.prefix)
                , Widget.dropdown "Show"
                    (List.map Tuple.first filters)
                    (Maybe.withDefault "All" (Maybe.map Tuple.first (List.head (List.filter (\( _, filter ) -> filter == model.filter) filters))))
                    Filtered
                , case shown of
                    [] ->
                        Widget.emptyState Widget.NotFound "No package fits" "Pick another filter; with Outdated, every package is at the newest version opam knows." []

                    _ ->
                        Widget.table [ "Package", "Installed", "Newest", "Scope" ]
                            (List.map
                                (\package ->
                                    [ Widget.code package.name
                                    , Widget.text package.version
                                    , if outdated package then
                                        Widget.tag Widget.Magenta package.latest

                                      else
                                        Widget.muted package.latest
                                    , case package.scope of
                                        Direct ->
                                            Widget.tag Widget.Blue "direct"

                                        Test ->
                                            Widget.tag Widget.Teal "test"

                                        Transitive ->
                                            Widget.tag Widget.Gray "transitive"
                                    ]
                                )
                                shown
                            )
                ]
    in
    Widget.panel "Packages"
        [ case model.switch of
            Waiting ->
                Widget.skeleton 8

            Refused error ->
                Widget.notification Widget.Error "opam did not answer" (Encode.encode 0 error)

            Garbled report ->
                Widget.notification Widget.Error "The package list did not read" report

            Ready switch ->
                body switch
        , Widget.tonedButton Widget.Normal "Ask opam again" Refresh
        ]
