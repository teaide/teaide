module Integrations exposing (main)

import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Widget


{-| Where an integration's connection stands.
-}
type Link
    = Starting
    | Ready
    | Broken
    | Disabled


{-| Which server an integration runs: the demo double, the real one, or none.
-}
type Mode
    = Demo
    | Real
    | Unused


type Access
    = Reads
    | Changes


type alias Tool =
    { name : String, about : String, access : Access }


type alias Integration =
    { name : String
    , title : String
    , category : String
    , mode : Mode
    , link : Link
    , note : String
    , module_ : String
    , needs : List String
    , reach : String
    , docs : String
    , tools : List Tool
    }


{-| The catalog as the source last sent it.
-}
type Catalog
    = Waiting
    | Listed (List Integration)
    | Unlisted String


{-| What became of the last widget made from a tool.
-}
type Making
    = Idle
    | Writing String
    | Made String
    | Refused String


type alias Model =
    { catalog : Catalog, making : Making }


type Msg
    = Got Decode.Value
    | Make String String
    | Answered (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { catalog = Waiting, making = Idle }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Live.listen "integrations" Got
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Got value ->
            ( { model | catalog = catalog value }, Cmd.none )

        Make integration tool ->
            ( { model | making = Writing (integration ++ "." ++ tool) }
            , Live.attempt Answered
                (Teaide.createWidget
                    (Encode.object
                        [ ( "integration", Encode.string integration )
                        , ( "tool", Encode.string tool )
                        , ( "arguments", Encode.object [] )
                        ]
                    )
                )
            )

        Answered (Ok answer) ->
            ( { model | making = Made (Result.withDefault "" (Decode.decodeValue (Decode.field "widget" Decode.string) answer)) }, Cmd.none )

        Answered (Err code) ->
            ( { model | making = Refused code }, Cmd.none )


catalog : Decode.Value -> Catalog
catalog value =
    let
        tagged names =
            Decode.string
                |> Decode.andThen
                    (\tag ->
                        List.filter (\( name, _ ) -> name == tag) names
                            |> List.head
                            |> Maybe.map (\( _, meant ) -> Decode.succeed meant)
                            |> Maybe.withDefault (Decode.fail tag)
                    )

        tool =
            Decode.map3 Tool
                (Decode.field "name" Decode.string)
                (Decode.field "about" Decode.string)
                (Decode.field "access" (tagged [ ( "reads", Reads ), ( "changes", Changes ) ]))

        with name decoder =
            Decode.map2 (|>) (Decode.field name decoder)

        integration =
            Decode.succeed Integration
                |> with "name" Decode.string
                |> with "title" Decode.string
                |> with "category" Decode.string
                |> with "mode" (tagged [ ( "demo", Demo ), ( "live", Real ), ( "off", Unused ) ])
                |> with "state" (tagged [ ( "starting", Starting ), ( "ready", Ready ), ( "failed", Broken ), ( "off", Disabled ) ])
                |> with "note" Decode.string
                |> with "module" Decode.string
                |> with "needs" (Decode.list Decode.string)
                |> with "reach" Decode.string
                |> with "docs" Decode.string
                |> with "tools" (Decode.list tool)
    in
    case Decode.decodeValue (Decode.list integration) value of
        Ok listed ->
            Listed listed

        Err error ->
            Unlisted (Decode.errorToString error)


view : Model -> Widget.Widget Msg
view model =
    let
        categories integrations =
            List.foldl
                (\integration seen ->
                    if List.member integration.category seen then
                        seen

                    else
                        seen ++ [ integration.category ]
                )
                []
                integrations

        linkTag link =
            case link of
                Starting ->
                    Widget.tag Widget.Blue "connecting"

                Ready ->
                    Widget.tag Widget.Green "running"

                Broken ->
                    Widget.tag Widget.Red "failed"

                Disabled ->
                    Widget.tag Widget.Gray "off"

        modeTag mode =
            case mode of
                Demo ->
                    Widget.tag Widget.Purple "demo"

                Real ->
                    Widget.tag Widget.Teal "live"

                Unused ->
                    Widget.tag Widget.CoolGray "unused"

        accessTag access =
            case access of
                Reads ->
                    Widget.tag Widget.Cyan "reads"

                Changes ->
                    Widget.tag Widget.Magenta "changes"

        tools integration =
            case integration.tools of
                [] ->
                    Widget.muted "Tools appear once connected"

                listed ->
                    Widget.structuredList [ "Tool", "What it does", "Access", "" ]
                        (List.map
                            (\one ->
                                [ Widget.code one.name
                                , Widget.text one.about
                                , accessTag one.access
                                , Widget.tonedButton Widget.Normal "Make widget" (Make integration.name one.name)
                                ]
                            )
                            listed
                        )

        card integration =
            Widget.tile
                (List.concat
                    [ [ Widget.line [ Widget.heading integration.title, linkTag integration.link, modeTag integration.mode ]
                      , Widget.line [ Widget.muted "Module", Widget.code integration.module_ ]
                      ]
                    , if integration.note == "" then
                        []

                      else
                        [ Widget.muted integration.note ]
                    , if List.isEmpty integration.needs then
                        []

                      else
                        [ Widget.line (Widget.muted "Needs" :: List.map (Widget.tag Widget.WarmGray) integration.needs) ]
                    , if integration.reach == "" then
                        []

                      else
                        [ Widget.tooltip "How it connects" integration.reach ]
                    , if integration.docs == "" then
                        []

                      else
                        [ Widget.muted integration.docs ]
                    , [ tools integration ]
                    ]
                )
    in
    let
        making =
            case model.making of
                Idle ->
                    []

                Writing tool ->
                    [ Widget.loading Widget.Active ("Making a widget from " ++ tool) ]

                Made widget ->
                    [ Widget.notification Widget.Success "Widget made" ("widgets/" ++ widget ++ ".elm draws it live; edit the file to customise it.") ]

                Refused code ->
                    [ Widget.notification Widget.Error "No widget was made" code ]
    in
    case model.catalog of
        Waiting ->
            Widget.panel "Integrations" [ Widget.skeleton 6 ]

        Listed [] ->
            Widget.panel "Integrations" [ Widget.muted "No integrations" ]

        Listed integrations ->
            Widget.panel "Integrations"
                (making
                    ++ [ Widget.line
                            [ Widget.stat "Total" (String.fromInt (List.length integrations))
                            , Widget.stat "Running" (String.fromInt (List.length (List.filter (\one -> one.link == Ready) integrations)))
                            ]
                       , Widget.tabs
                            (List.map
                                (\category ->
                                    ( category
                                    , Widget.column (List.map card (List.filter (\one -> one.category == category) integrations))
                                    )
                                )
                                (categories integrations)
                            )
                       ]
                )

        Unlisted reason ->
            Widget.panel "Integrations" [ Widget.notification Widget.Error "Could not read the catalog" reason ]
