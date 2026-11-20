module Licences exposing (main)

import Dict exposing (Dict)
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Ocaml
import Widget


{-| How freely a licence lets the code be linked into closed-source work, freest first.
-}
type Family
    = Permissive
    | LinkingException
    | WeakCopyleft
    | Undeclared
    | StrongCopyleft


{-| An installed package and the licences its opam metadata declares.
-}
type alias Package =
    { name : String, version : String, licenses : List String, family : Family }


{-| Which packages the table lists.
-}
type Filter
    = NeedsALook
    | Only Family


type Model
    = Model { packages : Feed (List Package), scopes : Feed (Dict String String), filter : Filter }


type Msg
    = GotLicences (Result String Decode.Value)
    | GotScopes (Result String Decode.Value)
    | Show String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( Model { packages = Waiting, scopes = Waiting, filter = NeedsALook }
            , Cmd.batch [ Live.attempt GotLicences (Ocaml.ocamlLicenses (Encode.object [])), Live.attempt GotScopes (Ocaml.ocamlPackages (Encode.object [])) ]
            )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


families : List ( String, Family )
families =
    [ ( "permissive", Permissive ), ( "linking exception", LinkingException ), ( "weak copyleft", WeakCopyleft ), ( "unknown", Undeclared ), ( "strong copyleft", StrongCopyleft ) ]


named : Family -> String
named family =
    Maybe.withDefault "unknown" (Maybe.map Tuple.first (List.head (List.filter (\( _, known ) -> known == family) families)))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    let
        remote decoder result =
            case result of
                Ok value ->
                    Feed.decode decoder value

                Err why ->
                    Refused (Encode.string why)

        family word =
            Maybe.withDefault Undeclared (Maybe.map Tuple.second (List.head (List.filter (\( name, _ ) -> name == word) families)))
    in
    case msg of
        GotLicences result ->
            let
                package =
                    Decode.map4 Package
                        (Decode.field "name" Decode.string)
                        (Decode.field "version" Decode.string)
                        (Decode.field "licenses" (Decode.list Decode.string))
                        (Decode.field "family" (Decode.map family Decode.string))
            in
            ( Model { model | packages = remote (Decode.field "packages" (Decode.list package)) result }, Cmd.none )

        GotScopes result ->
            let
                scope =
                    Decode.map2 Tuple.pair (Decode.field "name" Decode.string) (Decode.field "scope" Decode.string)
            in
            ( Model { model | scopes = remote (Decode.field "packages" (Decode.map Dict.fromList (Decode.list scope))) result }, Cmd.none )

        Show label ->
            ( Model { model | filter = Maybe.withDefault NeedsALook (Maybe.map (Only << Tuple.second) (List.head (List.filter (\( name, _ ) -> name == label) families))) }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        scopes =
            Feed.withDefault Dict.empty model.scopes

        tone family =
            case family of
                StrongCopyleft ->
                    Widget.Red

                WeakCopyleft ->
                    Widget.Magenta

                Undeclared ->
                    Widget.WarmGray

                LinkingException ->
                    Widget.Teal

                Permissive ->
                    Widget.Green

        scoped name =
            case Dict.get name scopes of
                Just "direct" ->
                    Widget.tag Widget.Blue "direct"

                Just "test" ->
                    Widget.tag Widget.Purple "tests only"

                Just _ ->
                    Widget.tag Widget.Gray "transitive"

                Nothing ->
                    Widget.tag Widget.Gray "tooling"

        counted packages family =
            List.length (List.filter (\package -> package.family == family) packages)

        looked family =
            case family of
                StrongCopyleft ->
                    True

                WeakCopyleft ->
                    True

                Undeclared ->
                    True

                LinkingException ->
                    False

                Permissive ->
                    False
    in
    Widget.panel "Licences"
        [ case model.packages of
            Waiting ->
                Widget.skeleton 6

            Refused error ->
                Widget.notification Widget.Error "The licences were not read" (Encode.encode 0 error)

            Garbled report ->
                Widget.notification Widget.Error "The answer did not read" report

            Ready packages ->
                let
                    shown =
                        List.filter
                            (\package ->
                                case model.filter of
                                    NeedsALook ->
                                        looked package.family

                                    Only family ->
                                        package.family == family
                            )
                            packages
                in
                Widget.column
                    [ Widget.muted "The licence of every package in the project's opam switch, from its opam metadata. Strong copyleft covers the whole program that links it: check that those packages are only tooling."
                    , Widget.chart Widget.DonutChart
                        "Packages by licence family"
                        (List.filterMap
                            (\( name, family ) ->
                                case counted packages family of
                                    0 ->
                                        Nothing

                                    count ->
                                        Just { group = name, key = name, value = toFloat count }
                            )
                            families
                        )
                    , Widget.dropdown "Show"
                        ("Needs a look" :: List.map Tuple.first families)
                        (case model.filter of
                            NeedsALook ->
                                "Needs a look"

                            Only family ->
                                named family
                        )
                        Show
                    , case shown of
                        [] ->
                            Widget.emptyState Widget.NoData "Nothing to look at" "No package here has this licence family." []

                        _ ->
                            Widget.table [ "Package", "Licence", "Family", "Used" ]
                                (List.map
                                    (\package ->
                                        [ Widget.code (package.name ++ "." ++ package.version)
                                        , Widget.text
                                            (if List.isEmpty package.licenses then
                                                "not declared"

                                             else
                                                String.join ", " package.licenses
                                            )
                                        , Widget.tag (tone package.family) (named package.family)
                                        , scoped package.name
                                        ]
                                    )
                                    shown
                                )
                    ]
        ]
