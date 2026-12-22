module Ssh exposing (Model, Msg, Order(..), answered, closed, known, opened, polling, update, view)

{-| Connect over SSH (board O, states ssh, ssh-host and ssh-wide): every host of the person's ~/.ssh/config as ssh -G
resolves it, a Host field, and the connection's steps while the daemon dials, installs TeaIDE and starts it there.
-}

import Html exposing (Html)
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol exposing (Command(..))
import Ui.Sheet


{-| A Host of ~/.ssh/config as ssh -G resolves it.
-}
type alias Host =
    { called : String, user : Maybe String, address : Maybe String, port_ : Port, through : Maybe String, key : Maybe String }


{-| The port ssh dials: its own, or one the config names.
-}
type Port
    = SshDefault
    | Port Int


type Load a
    = Loading
    | Loaded a
    | Broken String


{-| How far a connection under way has come, as the daemon tells it.
-}
type Joining
    = SigningIn
    | Installing { version : String, moved : Maybe { arrived : Int, whole : Maybe Int } }
    | Starting


{-| What the sheet is doing: letting the person pick, or connecting to what they picked.
-}
type Stage
    = Picking (Maybe String)
    | Connecting { target : String, joining : Joining, version : Maybe String }


type alias Sheet =
    { target : String
    , hosts : Load (List Host)
    , connected : List String
    , size : Ui.Sheet.Size
    , find : String
    , stage : Stage
    , folders : List String
    }


type Model
    = Closed
    | Open Sheet


type Msg
    = Typed String
    | Found String
    | Picked String
    | Chose String
    | Moved Int
    | Connect
    | Resized
    | Close
    | Cancel
    | Ask


{-| What the sheet asks of the shell around it.
-}
type Order
    = Call Command
    | AskAgent
    | Joined


closed : Model
closed =
    Closed


call : String -> String -> String -> List ( String, Encode.Value ) -> Order
call key integration tool fields =
    Call (ToolCall { call = "ssh:" ++ key, integration = integration, tool = tool, arguments = Encode.object fields })


opened : String -> Model -> ( Model, List Order )
opened target model =
    ( Open
        { target = target
        , hosts =
            case model of
                Open sheet ->
                    sheet.hosts

                Closed ->
                    Loading
        , connected = []
        , size = Ui.Sheet.Compact
        , find = ""
        , stage = Picking Nothing
        , folders = []
        }
    , [ call "hosts" "machines" "ssh_hosts" [], call "joined" "node" "hosts" [] ]
    )


known : Model -> List String
known model =
    case model of
        Open { hosts } ->
            case hosts of
                Loaded found ->
                    List.map .called found

                _ ->
                    []

        Closed ->
            []


polling : Model -> Maybe Order
polling model =
    case model of
        Open { stage } ->
            case stage of
                Connecting _ ->
                    Just (call "joined" "node" "hosts" [])

                Picking _ ->
                    Nothing

        Closed ->
            Nothing


shownHosts : Sheet -> List Host
shownHosts sheet =
    case sheet.hosts of
        Loaded found ->
            List.filter
                (\host ->
                    let
                        wanted =
                            String.toLower (String.trim sheet.find)
                    in
                    List.any (String.contains wanted << String.toLower) (host.called :: List.filterMap identity [ host.user, host.address ])
                )
                found

        _ ->
            []


update : Msg -> Model -> ( Model, List Order )
update msg model =
    case model of
        Closed ->
            ( model, [] )

        Open sheet ->
            let
                connect target =
                    if String.isEmpty (String.trim target) then
                        ( model, [] )

                    else
                        ( Open { sheet | target = String.trim target, stage = Connecting { target = String.trim target, joining = SigningIn, version = Nothing } }
                        , [ call ("connect:" ++ String.trim target) "node" "connect" [ ( "target", Encode.string (String.trim target) ), ( "accept_new", Encode.string "no" ) ] ]
                        )

                folders target =
                    if List.member target sheet.connected then
                        [ call ("projects:" ++ target) "node" "projects" [ ( "host", Encode.string target ) ] ]

                    else
                        []
            in
            case msg of
                Typed text ->
                    ( Open { sheet | target = text, stage = Picking Nothing }, [] )

                Found text ->
                    ( Open { sheet | find = text }, [] )

                Picked called ->
                    ( Open { sheet | target = called, folders = [] }
                    , case sheet.size of
                        Ui.Sheet.Roomy ->
                            folders called

                        Ui.Sheet.Compact ->
                            []
                    )

                Chose called ->
                    connect called

                Moved by ->
                    let
                        aliases =
                            List.map .called (shownHosts sheet)

                        at =
                            Maybe.withDefault -1 (List.head (List.filterMap (\( index, called ) -> if called == String.trim sheet.target then Just index else Nothing) (List.indexedMap Tuple.pair aliases)))
                    in
                    ( Open { sheet | target = Maybe.withDefault sheet.target (List.head (List.drop (modBy (max 1 (List.length aliases)) (at + by)) aliases)) }, [] )

                Connect ->
                    case sheet.stage of
                        Picking _ ->
                            connect sheet.target

                        Connecting _ ->
                            ( model, [] )

                Resized ->
                    case sheet.size of
                        Ui.Sheet.Compact ->
                            ( Open { sheet | size = Ui.Sheet.Roomy }, folders (String.trim sheet.target) )

                        Ui.Sheet.Roomy ->
                            ( Open { sheet | size = Ui.Sheet.Compact }, [] )

                Close ->
                    case sheet.stage of
                        Picking _ ->
                            ( Closed, [] )

                        Connecting connecting ->
                            ( Closed, [ call "disconnect" "node" "disconnect" [ ( "host", Encode.string connecting.target ) ] ] )

                Cancel ->
                    case sheet.stage of
                        Picking _ ->
                            ( Closed, [] )

                        Connecting connecting ->
                            ( Open { sheet | stage = Picking Nothing }, [ call "disconnect" "node" "disconnect" [ ( "host", Encode.string connecting.target ) ] ] )

                Ask ->
                    ( Closed, [ AskAgent ] )


answered : String -> Result String Decode.Value -> Model -> ( Model, List Order )
answered key result model =
    case model of
        Closed ->
            ( model, [] )

        Open sheet ->
            let
                maybe field decoder =
                    Decode.maybe (Decode.field field decoder)

                host =
                    Decode.map6 Host
                        (Decode.field "alias" Decode.string)
                        (maybe "user" Decode.string)
                        (maybe "address" Decode.string)
                        (Decode.oneOf [ Decode.field "port" (Decode.index 1 (Decode.map Port Decode.int)), Decode.succeed SshDefault ])
                        (maybe "through" Decode.string)
                        (maybe "key" Decode.string)

                joining =
                    Decode.oneOf
                        [ Decode.string
                            |> Decode.andThen
                                (\word ->
                                    case word of
                                        "signing_in" ->
                                            Decode.succeed SigningIn

                                        "starting" ->
                                            Decode.succeed Starting

                                        _ ->
                                            Decode.fail word
                                )
                        , Decode.index 1
                            (Decode.map2 (\version moved -> Installing { version = version, moved = moved })
                                (Decode.at [ "release", "version" ] Decode.string)
                                (maybe "moved" (Decode.map2 (\arrived whole -> { arrived = arrived, whole = whole }) (Decode.field "arrived" Decode.int) (maybe "whole" Decode.int)))
                            )
                        ]

                machine =
                    Decode.map4 (\id target state joined -> { id = id, target = target, state = state, joining = joined })
                        (Decode.field "id" Decode.string)
                        (Decode.oneOf [ Decode.field "target" Decode.string, Decode.field "id" Decode.string ])
                        (Decode.field "state" Decode.string)
                        (maybe "joining" joining)
            in
            case ( key, result ) of
                ( "ssh:hosts", Ok value ) ->
                    ( Open { sheet | hosts = Result.withDefault (Broken "TeaIDE could not read ~/.ssh/config.") (Result.map Loaded (Decode.decodeValue (Decode.field "hosts" (Decode.list host)) value)) }, [] )

                ( "ssh:hosts", Err text ) ->
                    ( Open { sheet | hosts = Broken text }, [] )

                ( "ssh:joined", Ok value ) ->
                    let
                        machines =
                            Result.withDefault [] (Decode.decodeValue (Decode.field "hosts" (Decode.list machine)) value)

                        connectedNow =
                            List.concatMap (\one -> [ one.id, one.target ]) (List.filter (\one -> one.state == "connected") machines)
                    in
                    ( Open
                        { sheet
                            | connected = connectedNow
                            , stage =
                                case sheet.stage of
                                    Connecting connecting ->
                                        Maybe.withDefault sheet.stage
                                            (Maybe.map
                                                (\now ->
                                                    Connecting
                                                        { connecting
                                                            | joining = now
                                                            , version =
                                                                case now of
                                                                    Installing installing ->
                                                                        Just installing.version

                                                                    _ ->
                                                                        connecting.version
                                                        }
                                                )
                                                (List.head (List.filterMap (\one -> if one.target == connecting.target || one.id == connecting.target then one.joining else Nothing) machines))
                                            )

                                    Picking _ ->
                                        sheet.stage
                        }
                    , []
                    )

                ( "ssh:joined", Err _ ) ->
                    ( model, [] )

                ( "ssh:disconnect", _ ) ->
                    ( model, [] )

                _ ->
                    if String.startsWith "ssh:connect:" key then
                        case ( sheet.stage, result ) of
                            ( Connecting connecting, Ok _ ) ->
                                if "ssh:connect:" ++ connecting.target == key then
                                    ( Closed, [ Joined ] )

                                else
                                    ( model, [] )

                            ( Connecting connecting, Err text ) ->
                                if "ssh:connect:" ++ connecting.target == key then
                                    ( Open { sheet | stage = Picking (Just text) }, [] )

                                else
                                    ( model, [] )

                            ( Picking _, _ ) ->
                                ( model, [] )

                    else if String.startsWith "ssh:projects:" key then
                        ( Open { sheet | folders = Result.withDefault [] (Result.andThen (Result.mapError Decode.errorToString << Decode.decodeValue (Decode.field "projects" (Decode.list (Decode.field "path" Decode.string)))) result) }, [] )

                    else
                        ( model, [] )


view : (Msg -> msg) -> Model -> List (Html msg)
view toMsg model =
    case model of
        Closed ->
            []

        Open sheet ->
            let
                hosts =
                    case sheet.hosts of
                        Loaded found ->
                            found

                        _ ->
                            []

                named called =
                    List.head (List.filter (\host -> host.called == called) hosts)

                address host =
                    Maybe.withDefault "" (Maybe.map (\user -> user ++ "@") host.user)
                        ++ Maybe.withDefault host.called host.address
                        ++ (case host.port_ of
                                SshDefault ->
                                    ""

                                Port number ->
                                    ":" ++ String.fromInt number
                           )

                detail host =
                    address host ++ Maybe.withDefault "" (Maybe.map (\through -> " · through " ++ through) host.through)

                isConnected host =
                    List.member host.called sheet.connected

                chosen host =
                    if host.called == String.trim sheet.target then
                        Ui.Sheet.Chosen

                    else
                        Ui.Sheet.Unchosen

                rowOf host =
                    let
                        config =
                            { icon = "virtual-machine"
                            , title = host.called
                            , detail = detail host
                            , aside =
                                if isConnected host then
                                    "Connected"

                                else
                                    ""
                            , chosen = chosen host
                            , onPress = toMsg (Picked host.called)
                            , onOpen = toMsg (Chose host.called)
                            }
                    in
                    if isConnected host then
                        Ui.Sheet.connected config

                    else
                        Ui.Sheet.row config

                counted =
                    case sheet.hosts of
                        Loading ->
                            "Reading your ~/.ssh/config…"

                        Broken text ->
                            text

                        Loaded [] ->
                            "No hosts in ~/.ssh/config. Type an address."

                        Loaded [ _ ] ->
                            "Your host from ~/.ssh/config. Pick it or type an address."

                        Loaded found ->
                            "Your " ++ String.fromInt (List.length found) ++ " hosts from ~/.ssh/config. Pick one or type an address."

                keys =
                    [ ( Ui.Sheet.Escape, toMsg Close ), ( Ui.Sheet.Enter, toMsg Connect ), ( Ui.Sheet.CommandEnter, toMsg Resized ), ( Ui.Sheet.Up, toMsg (Moved -1) ), ( Ui.Sheet.Down, toMsg (Moved 1) ) ]

                field =
                    Ui.Sheet.field
                        { id = "ssh-host"
                        , label = "Host"
                        , value = sheet.target
                        , placeholder = "user@host, user@host:port or a host from ~/.ssh/config"
                        , onInput = toMsg << Typed
                        }

                note =
                    "Your SSH keys and config are used; TeaIDE installs itself on the host and its agents run there."

                help refusal =
                    Maybe.withDefault note refusal
            in
            case sheet.stage of
                Connecting connecting ->
                    let
                        host =
                            named connecting.target

                        shown =
                            Maybe.withDefault connecting.target (Maybe.map address host)

                        megabytes bytes =
                            String.fromInt (round (toFloat bytes / 1000000)) ++ " MB"

                        installing =
                            "Installing TeaIDE " ++ Maybe.withDefault "" (Maybe.map (\version -> version ++ " ") connecting.version) ++ "on " ++ connecting.target

                        ( signed, install, opening ) =
                            case connecting.joining of
                                SigningIn ->
                                    ( { step = Ui.Sheet.Now, text = "Signing in with your SSH keys", aside = shown }
                                    , { step = Ui.Sheet.Ahead, text = installing, aside = "" }
                                    , Ui.Sheet.Ahead
                                    )

                                Installing { moved } ->
                                    ( { step = Ui.Sheet.Done, text = "Signed in with your SSH keys", aside = shown }
                                    , { step = Ui.Sheet.Now
                                      , text = installing
                                      , aside =
                                            Maybe.withDefault ""
                                                (Maybe.map (\bytes -> megabytes bytes.arrived ++ Maybe.withDefault "" (Maybe.map (\whole -> " of " ++ megabytes whole) bytes.whole)) moved)
                                      }
                                    , Ui.Sheet.Ahead
                                    )

                                Starting ->
                                    ( { step = Ui.Sheet.Done, text = "Signed in with your SSH keys", aside = shown }
                                    , { step = Ui.Sheet.Done, text = Maybe.withDefault ("TeaIDE is on " ++ connecting.target) (Maybe.map (\_ -> installing) connecting.version), aside = "" }
                                    , Ui.Sheet.Now
                                    )
                    in
                    Ui.Sheet.waiting
                        { icon = "virtual-machine"
                        , title = "Connecting to " ++ connecting.target
                        , said =
                            case host of
                                Just found ->
                                    "Connecting to " ++ found.called ++ " from your ~/.ssh/config" ++ Maybe.withDefault "." (Maybe.map (\through -> ", through " ++ through ++ ".") found.through)

                                Nothing ->
                                    "Connecting to " ++ connecting.target ++ "."
                        , close = toMsg Close
                        , keys = [ ( Ui.Sheet.Escape, toMsg Cancel ) ]
                        , body = [ Ui.Sheet.steps [ signed, install, { step = opening, text = "Opening its folders", aside = "" } ] ]
                        , help =
                            case connecting.joining of
                                Starting ->
                                    "TeaIDE is installed on " ++ connecting.target ++ "; Cancel stops it from starting there."

                                _ ->
                                    "Cancel stops here and leaves " ++ connecting.target ++ " as it was."
                        , cancel = toMsg Cancel
                        }

                Picking refusal ->
                    case sheet.size of
                        Ui.Sheet.Compact ->
                            Ui.Sheet.view
                                { icon = "virtual-machine"
                                , title = "Connect over SSH"
                                , said = counted
                                , size = Ui.Sheet.Compact
                                , resize = Just (toMsg Resized)
                                , close = toMsg Close
                                , keys = keys
                                , body =
                                    field
                                        :: (case hosts of
                                                [] ->
                                                    []

                                                _ ->
                                                    [ Ui.Sheet.group "From ~/.ssh/config" (List.map rowOf hosts) ]
                                           )
                                , help = help refusal
                                , ask = Just (toMsg Ask)
                                , cancel = toMsg Cancel
                                , primary = { label = "Connect", onPress = toMsg Connect }
                                }

                        Ui.Sheet.Roomy ->
                            let
                                listed =
                                    shownHosts sheet

                                ( online, others ) =
                                    List.partition isConnected listed

                                groups =
                                    List.filterMap
                                        (\( title, rows ) ->
                                            if List.isEmpty rows then
                                                Nothing

                                            else
                                                Just (Ui.Sheet.group title (List.map rowOf rows))
                                        )
                                        [ ( "Connected", online ), ( "All in ~/.ssh/config", others ) ]

                                picked =
                                    named (String.trim sheet.target)

                                fact term value =
                                    Maybe.map (\said -> { term = term, value = said }) value
                            in
                            Ui.Sheet.view
                                { icon = "virtual-machine"
                                , title = "Connect over SSH"
                                , said =
                                    counted
                                        |> (\line ->
                                                Maybe.withDefault line
                                                    (Maybe.andThen
                                                        (\host -> Maybe.map (\through -> String.replace " Pick one or type an address." "" line ++ " " ++ host.called ++ " goes through " ++ through ++ ".") host.through)
                                                        picked
                                                    )
                                           )
                                , size = Ui.Sheet.Roomy
                                , resize = Just (toMsg Resized)
                                , close = toMsg Close
                                , keys = keys
                                , body =
                                    [ field
                                    , Ui.Sheet.split
                                        { label = "Hosts"
                                        , side = Ui.Sheet.search { id = "ssh-find", label = "Find a host", value = sheet.find, onInput = toMsg << Found } :: groups
                                        , detail =
                                            Maybe.withDefault []
                                                (Maybe.map
                                                    (\host ->
                                                        Ui.Sheet.detail
                                                            { title = host.called
                                                            , line = "From ~/.ssh/config · Host " ++ host.called
                                                            , facts =
                                                                List.filterMap identity
                                                                    [ fact "Address" host.address
                                                                    , fact "User" host.user
                                                                    , fact "Port"
                                                                        (Just
                                                                            (case host.port_ of
                                                                                SshDefault ->
                                                                                    "22"

                                                                                Port number ->
                                                                                    String.fromInt number
                                                                            )
                                                                        )
                                                                    , fact "Through" (Maybe.map (\through -> through ++ Maybe.withDefault "" (Maybe.map (\jump -> " (" ++ address jump ++ ")") (named through))) host.through)
                                                                    , fact "Key" host.key
                                                                    ]
                                                            , groups =
                                                                if List.isEmpty sheet.folders then
                                                                    []

                                                                else
                                                                    [ Ui.Sheet.group ("Recent folders on " ++ host.called)
                                                                        (List.map
                                                                            (\path ->
                                                                                Ui.Sheet.row
                                                                                    { icon = "folder"
                                                                                    , title = Maybe.withDefault path (List.head (List.reverse (String.split "/" path)))
                                                                                    , detail = path
                                                                                    , aside = ""
                                                                                    , chosen = Ui.Sheet.Unchosen
                                                                                    , onPress = toMsg (Chose host.called)
                                                                                    , onOpen = toMsg (Chose host.called)
                                                                                    }
                                                                            )
                                                                            sheet.folders
                                                                        )
                                                                    ]
                                                            }
                                                    )
                                                    picked
                                                )
                                        }
                                    ]
                                , help = help refusal
                                , ask = Just (toMsg Ask)
                                , cancel = toMsg Cancel
                                , primary = { label = "Connect", onPress = toMsg Connect }
                                }
