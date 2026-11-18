module Integrations exposing (main)

import Integration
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
    | NeedsSecrets (List String)
    | NeedsAuth String
    | Authorizing String
    | Broken Decode.Value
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
    , modes : List String
    , link : Link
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


{-| What became of the last switch, sign-in or secret asked for.
-}
type Acting
    = Quiet
    | Done String
    | Undone String String


type alias Model =
    { catalog : Catalog, making : Making, acting : Acting }


type Msg
    = Got Decode.Value
    | Make String String
    | Answered (Result String Decode.Value)
    | Switch String String
    | Connect String
    | Remember String String
    | Acted String (Result String ())


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { catalog = Waiting, making = Idle, acting = Quiet }, Cmd.none )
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

        Switch name word ->
            let
                use =
                    case word of
                        "demo" ->
                            Integration.Demo

                        "live" ->
                            Integration.Live

                        _ ->
                            Integration.Off
            in
            ( model, Live.attempt (Acted (name ++ " is now " ++ word)) (Integration.set name use) )

        Connect name ->
            ( model, Live.attempt (Acted ("Sign in to " ++ name ++ " in the browser")) (Integration.connect name) )

        Remember variable value ->
            ( model, Live.attempt (Acted (variable ++ " is kept in the Keychain")) (Integration.remember variable value) )

        Acted done (Ok ()) ->
            ( { model | acting = Done done }, Cmd.none )

        Acted done (Err error) ->
            ( { model | acting = Undone done error }, Cmd.none )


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

        link =
            Decode.field "tag" Decode.string
                |> Decode.andThen
                    (\tag ->
                        case tag of
                            "starting" ->
                                Decode.succeed Starting

                            "ready" ->
                                Decode.succeed Ready

                            "needs_secrets" ->
                                Decode.map NeedsSecrets (Decode.field "variables" (Decode.list Decode.string))

                            "needs_auth" ->
                                Decode.map NeedsAuth (Decode.field "url" Decode.string)

                            "authorizing" ->
                                Decode.map Authorizing (Decode.field "url" Decode.string)

                            "failed" ->
                                Decode.map Broken (Decode.field "error" Decode.value)

                            "off" ->
                                Decode.succeed Disabled

                            other ->
                                Decode.fail other
                    )

        integration =
            Decode.succeed Integration
                |> with "name" Decode.string
                |> with "title" Decode.string
                |> with "category" Decode.string
                |> with "mode" (tagged [ ( "demo", Demo ), ( "live", Real ), ( "off", Unused ) ])
                |> with "modes" (Decode.list Decode.string)
                |> with "link" link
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

                NeedsSecrets _ ->
                    Widget.tag Widget.WarmGray "needs secrets"

                NeedsAuth _ ->
                    Widget.tag Widget.Magenta "needs sign-in"

                Authorizing _ ->
                    Widget.tag Widget.Blue "signing in"

                Broken _ ->
                    Widget.tag Widget.Red "failed"

                Disabled ->
                    Widget.tag Widget.Gray "off"

        problem error =
            let
                text key =
                    Result.withDefault "" (Decode.decodeValue (Decode.field key Decode.string) error)
            in
            text "in" ++ ": " ++ text "error" ++ " " ++ Encode.encode 0 error

        secrets variables =
            List.map (\variable -> Widget.field variable (Remember variable)) variables

        linkRows integration =
            case integration.link of
                NeedsSecrets variables ->
                    Widget.muted "Type each secret and press Enter; it is kept in the macOS Keychain." :: secrets variables

                NeedsAuth url ->
                    [ Widget.line
                        [ Widget.tonedButton Widget.Accent "Connect" (Connect integration.name)
                        , Widget.externalLink "Sign-in page" url
                        ]
                    ]

                Authorizing url ->
                    [ Widget.line
                        [ Widget.muted "Waiting for the sign-in in the browser"
                        , Widget.tonedButton Widget.Normal "Open again" (Connect integration.name)
                        , Widget.externalLink "Sign-in page" url
                        ]
                    ]

                Broken error ->
                    Widget.notification Widget.Error "Not connected" (problem error) :: secrets integration.needs

                Starting ->
                    []

                Ready ->
                    []

                Disabled ->
                    []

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
                      , Widget.line
                            [ Widget.muted "Module"
                            , Widget.code integration.module_
                            , Widget.select "Use"
                                integration.modes
                                (case integration.mode of
                                    Demo ->
                                        "demo"

                                    Real ->
                                        "live"

                                    Unused ->
                                        "off"
                                )
                                (Switch integration.name)
                            ]
                      ]
                    , linkRows integration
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

        acting =
            case model.acting of
                Quiet ->
                    []

                Done done ->
                    [ Widget.notification Widget.Success "Done" done ]

                Undone done error ->
                    [ Widget.notification Widget.Error ("Not done: " ++ done) error ]
    in
    case model.catalog of
        Waiting ->
            Widget.panel "Integrations" [ Widget.skeleton 6 ]

        Listed [] ->
            Widget.panel "Integrations" [ Widget.muted "No integrations" ]

        Listed integrations ->
            Widget.panel "Integrations"
                (making
                    ++ acting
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
