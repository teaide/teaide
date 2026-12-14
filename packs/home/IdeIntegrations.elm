module IdeIntegrations exposing (main)

import Bus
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
    | Restarting { error : Decode.Value, tries : Int, retryIn : Float }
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
    , notes : List String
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


{-| What became of the last switch or sign-in asked for.
-}
type Acting
    = Quiet
    | Done String
    | Undone String String


type alias Model =
    { catalog : Catalog, making : Making, acting : Acting, category : String }


allCategories : String
allCategories =
    "All"


type Msg
    = Got Decode.Value
    | Make String String
    | Answered (Result String Decode.Value)
    | Switch String String
    | Connect String
    | Acted String (Result String ())
    | Category String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { catalog = Waiting, making = Idle, acting = Quiet, category = allCategories }, Cmd.none )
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

        Acted done (Ok ()) ->
            ( { model | acting = Done done }, Cmd.none )

        Acted done (Err error) ->
            ( { model | acting = Undone done error }, Cmd.none )

        Category picked ->
            ( { model | category = picked }, Cmd.none )


constructor : Decode.Decoder String
constructor =
    Decode.oneOf [ Decode.string, Decode.index 0 Decode.string ]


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
            constructor
                |> Decode.andThen
                    (\name ->
                        case name of
                            "starting" ->
                                Decode.succeed Starting

                            "ready" ->
                                Decode.succeed Ready

                            "needs_secrets" ->
                                Decode.index 1 (Decode.map NeedsSecrets (Decode.field "variables" (Decode.list Decode.string)))

                            "needs_auth" ->
                                Decode.index 1 (Decode.map NeedsAuth (Decode.field "url" Decode.string))

                            "authorizing" ->
                                Decode.index 1 (Decode.map Authorizing (Decode.field "url" Decode.string))

                            "failed" ->
                                Decode.index 1 (Decode.map Broken (Decode.field "error" Decode.value))

                            "restarting" ->
                                Decode.index 1
                                    (Decode.map3 (\error tries retryIn -> Restarting { error = error, tries = tries, retryIn = retryIn })
                                        (Decode.field "error" Decode.value)
                                        (Decode.field "tries" Decode.int)
                                        (Decode.field "retry_in" Decode.float)
                                    )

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
                |> with "notes" (Decode.oneOf [ Decode.list Decode.string, Decode.succeed [] ])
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

        standing link =
            case link of
                Starting ->
                    ( Bus.Running, "Starting", "Starting" )

                Ready ->
                    ( Bus.Done, "On", "Connected" )

                NeedsSecrets _ ->
                    ( Bus.NeedsYou, "Secret", "Needs a secret" )

                NeedsAuth _ ->
                    ( Bus.NeedsYou, "Sign in", "Needs sign-in" )

                Authorizing _ ->
                    ( Bus.Running, "Signing", "Signing in" )

                Broken _ ->
                    ( Bus.Failed, "Failed", "Failed" )

                Restarting _ ->
                    ( Bus.Failed, "Retrying", "Restarting" )

                Disabled ->
                    ( Bus.Stopped, "Off", "Off" )

        shortly link =
            let
                ( state, word, _ ) =
                    standing link
            in
            Widget.status state word

        fully link =
            let
                ( state, _, words ) =
                    standing link
            in
            Widget.status state words

        problem error =
            let
                kind =
                    Decode.decodeValue (Decode.index 1 constructor) error

                carried decoder =
                    Decode.decodeValue (Decode.index 1 (Decode.index 1 decoder)) error
            in
            case ( kind, carried (Decode.field "code" Decode.int), carried (Decode.field "said" Decode.string) ) of
                ( Ok "exited", Ok code, Ok "" ) ->
                    "Its server exited with code " ++ String.fromInt code ++ " and said nothing."

                ( Ok "exited", Ok code, Ok said ) ->
                    "Its server exited with code " ++ String.fromInt code ++ ": " ++ said

                ( Ok "missing_program", _, _ ) ->
                    "Its program is not installed: " ++ Result.withDefault "" (carried Decode.string)

                ( Ok "closed", _, _ ) ->
                    "Its server closed the connection."

                ( Ok "silent", _, _ ) ->
                    "Its server did not answer within 30 seconds."

                _ ->
                    Result.withDefault "" (Decode.decodeValue constructor error) ++ ": " ++ Result.withDefault "" kind ++ " " ++ Encode.encode 0 error

        secrets integration variables =
            List.map
                (\variable ->
                    Widget.secret
                        { integration = integration.name
                        , variable = variable
                        , about = "Kept in the macOS Keychain and given only to " ++ integration.title ++ "'s server, which starts again live with it. TeaIDE never shows it again."
                        }
                )
                variables

        linkRows integration =
            case integration.link of
                NeedsSecrets variables ->
                    Widget.muted ("Live " ++ integration.title ++ " needs " ++ String.join ", " variables ++ ".") :: secrets integration variables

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
                    Widget.notification Widget.Error "Not connected" (problem error) :: secrets integration integration.needs

                Restarting restarting ->
                    Widget.notification Widget.Error
                        ("Starting again in " ++ String.fromInt (round restarting.retryIn) ++ " s")
                        (problem restarting.error ++ " (try " ++ String.fromInt restarting.tries ++ ")")
                        :: secrets integration integration.needs

                Starting ->
                    []

                Ready ->
                    []

                Disabled ->
                    []

        liveSetup integration =
            case ( integration.mode, integration.needs, List.head (List.filter (\side -> side == "live") integration.modes) ) of
                ( Real, _, _ ) ->
                    []

                ( _, [], _ ) ->
                    []

                ( _, _, Nothing ) ->
                    []

                ( _, needs, Just _ ) ->
                    [ Widget.details ("Go live: " ++ String.join ", " needs) (Widget.column (secrets integration needs)) ]

        modeTag mode =
            case mode of
                Demo ->
                    Widget.tag Widget.Purple "Replay"

                Real ->
                    Widget.tag Widget.Teal "Live"

                Unused ->
                    Widget.tag Widget.CoolGray "Unused"

        accessWord access =
            case access of
                Reads ->
                    "Reads"

                Changes ->
                    "Changes"

        modeHelp mode =
            case mode of
                Demo ->
                    "A recorded double answers; nothing leaves this machine"

                Real ->
                    "Its real server runs with your secrets"

                Unused ->
                    "Agents cannot reach it"

        tools integration =
            case integration.tools of
                [] ->
                    Widget.emptyState Widget.NoData "No tools yet" "Tools appear once it is connected." []

                listed ->
                    Widget.dataTable
                        { title = "Tools"
                        , description = "Each tool can become a widget of its own."
                        , toolbar = [ Widget.tableSearch ("Search " ++ String.fromInt (List.length listed) ++ " tools") ]
                        , columns = [ "Tool", "Access", "What it does", "" ]
                        }
                        (List.map
                            (\one ->
                                ( one.name
                                , [ Widget.code one.name
                                  , Widget.text (accessWord one.access)
                                  , Widget.text one.about
                                  , Widget.tonedButton Widget.Normal "Make widget" (Make integration.name one.name)
                                  ]
                                )
                            )
                            listed
                        )

        detail integration =
            Widget.grid
                [ ( 16
                  , Widget.column
                        (List.concat
                            [ [ Widget.heading integration.title
                              , Widget.line (fully integration.link :: modeTag integration.mode :: List.map (Widget.tag Widget.WarmGray) integration.needs ++ [ Widget.tag Widget.Gray (String.fromInt (List.length integration.tools) ++ " tools") ])
                              ]
                            , linkRows integration
                            , List.map (\note -> Widget.notification Widget.Warning "Needs your attention" note) integration.notes
                            , liveSetup integration
                            ]
                        )
                  )
                , ( 6
                  , Widget.helpedSelect
                        { label = "Mode"
                        , helper = modeHelp integration.mode
                        , options = integration.modes
                        , selected =
                            case integration.mode of
                                Demo ->
                                    "demo"

                                Real ->
                                    "live"

                                Unused ->
                                    "off"
                        }
                        (Switch integration.name)
                  )
                , ( 10
                  , Widget.column
                        [ Widget.label "How it connects"
                        , Widget.structuredList []
                            (List.filter (\cells -> List.length cells == 2)
                            [ [ Widget.text "Module", Widget.code integration.module_ ]
                            , if integration.reach == "" then
                                []

                              else
                                [ Widget.text "Runs"
                                , Widget.tooltip
                                    (Maybe.withDefault integration.reach (Maybe.andThen (String.split "/" >> List.reverse >> List.head) (List.head (String.words integration.reach))))
                                    integration.reach
                                ]
                            , if integration.docs == "" then
                                []

                              else
                                [ Widget.text "Docs", Widget.text integration.docs ]
                            ]
                            )
                        ]
                  )
                , ( 16, tools integration )
                ]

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

        framed body =
            Widget.page { title = "Integrations", subtitle = "What TeaIDE and its agents can reach, and the tools each integration gives them.", actions = [], body = body }
    in
    case model.catalog of
        Waiting ->
            framed (Widget.skeleton 6)

        Listed [] ->
            framed (Widget.emptyState Widget.NoData "No integrations" "Integrations appear here once the catalog lists one." [])

        Listed integrations ->
            let
                shown =
                    List.filter (\one -> model.category == allCategories || one.category == model.category) integrations

                fallback =
                    Maybe.withDefault "" (Maybe.map .name (List.head shown))

                found =
                    categories integrations
            in
            framed
                (Widget.column
                    (making
                        ++ acting
                        ++ [ Widget.grid
                                [ ( 5
                                  , Widget.column
                                        [ Widget.dropdown "Category"
                                            (allCategories :: found)
                                            model.category
                                            Category
                                        , Widget.choiceTable
                                            { title = "Integrations"
                                            , host = "IdeIntegrations/integration"
                                            , fallback = fallback
                                            , toolbar = []
                                            , columns = [ "Name", "State" ]
                                            }
                                            (List.map (\one -> ( one.name, [ Widget.text one.title, shortly one.link ] )) shown)
                                        ]
                                  )
                                , ( 11, Widget.choice "IdeIntegrations/integration" fallback (List.map (\one -> ( one.name, detail one )) shown) )
                                ]
                           ]
                    )
                )

        Unlisted reason ->
            framed (Widget.notification Widget.Error "Could not read the catalog" reason)
