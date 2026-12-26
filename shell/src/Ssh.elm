module Ssh exposing (Link(..), Model, Msg, Order(..), Roster, answered, closed, heard, known, nowhere, opened, polling, servers, sought, update, view)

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
    | Arrived Arrival


{-| A connected host whose folder is being chosen: the folder typed or picked, what the host holds, and how
opening it stands.
-}
type alias Arrival =
    { target : String, folder : String, place : Load Place, attempt : Attempt }


type Attempt
    = Choosing
    | Launching
    | Refused String


type alias Place =
    { path : String, folders : List { name : String, path : String, detail : String }, claude : Claude }


{-| The Claude Code on the host, which answers the chats there.
-}
type Claude
    = SignedIn (Maybe String)
    | SignedOut
    | NotInstalled
    | Unsure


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
    | Looked
    | Entered String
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
    | Visit String


{-| The person's servers as the search window knows them: the hosts of ~/.ssh/config and the names that are connected now.
-}
type alias Roster =
    { hosts : List Host, connected : List String }


{-| Whether TeaIDE is connected to a server now.
-}
type Link
    = Connected
    | Apart


closed : Model
closed =
    Closed


nowhere : Roster
nowhere =
    { hosts = [], connected = [] }


sought : List Command
sought =
    [ ToolCall { call = "find:hosts", integration = "machines", tool = "ssh_hosts", arguments = Encode.object [] }
    , ToolCall { call = "find:joined", integration = "node", tool = "hosts", arguments = Encode.object [] }
    ]


heard : String -> Decode.Value -> Roster -> Roster
heard key value kept =
    case key of
        "find:hosts" ->
            Result.withDefault kept (Result.map (\hosts -> { kept | hosts = hosts }) (Decode.decodeValue hostsDecoder value))

        "find:joined" ->
            Result.withDefault kept (Result.map (\machines -> { kept | connected = connectedOf machines }) (Decode.decodeValue machinesDecoder value))

        _ ->
            kept


servers : Roster -> List { called : String, at : String, link : Link }
servers kept =
    List.map
        (\host ->
            { called = host.called
            , at = addressOf host
            , link =
                if List.member host.called kept.connected then
                    Connected

                else
                    Apart
            }
        )
        kept.hosts


addressOf : Host -> String
addressOf host =
    Maybe.withDefault "" (Maybe.map (\user -> user ++ "@") host.user)
        ++ Maybe.withDefault host.called host.address
        ++ (case host.port_ of
                SshDefault ->
                    ""

                Port port_ ->
                    ":" ++ String.fromInt port_
           )


type alias Machine =
    { id : String, target : String, state : String, joining : Maybe Joining }


connectedOf : List Machine -> List String
connectedOf machines =
    List.concatMap (\one -> [ one.id, one.target ]) (List.filter (\one -> one.state == "connected") machines)


hostsDecoder : Decode.Decoder (List Host)
hostsDecoder =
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
    in
    Decode.field "hosts" (Decode.list host)


machinesDecoder : Decode.Decoder (List Machine)
machinesDecoder =
    let
        maybe field decoder =
            Decode.maybe (Decode.field field decoder)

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
            Decode.map4 Machine
                (Decode.field "id" Decode.string)
                (Decode.oneOf [ Decode.field "target" Decode.string, Decode.field "id" Decode.string ])
                (Decode.field "state" Decode.string)
                (maybe "joining" joining)
    in
    Decode.field "hosts" (Decode.list machine)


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

                Arrived _ ->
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


look : String -> String -> Order
look target under =
    call ("look:" ++ target) "node" "surroundings" [ ( "host", Encode.string target ), ( "under", Encode.string under ) ]


opening : Sheet -> Arrival -> ( Model, List Order )
opening sheet arrival =
    ( Open { sheet | stage = Arrived { arrival | attempt = Launching } }
    , [ call ("open:" ++ arrival.target) "node" "open" [ ( "folder", Encode.string arrival.folder ), ( "host", Encode.string arrival.target ) ] ]
    )


placeDecoder : Decode.Decoder Place
placeDecoder =
    let
        claude =
            Decode.oneOf
                [ Decode.string
                    |> Decode.andThen
                        (\word ->
                            case word of
                                "signed_out" ->
                                    Decode.succeed SignedOut

                                "not_installed" ->
                                    Decode.succeed NotInstalled

                                _ ->
                                    Decode.succeed Unsure
                        )
                , Decode.map SignedIn (Decode.index 1 (Decode.maybe (Decode.field "account" Decode.string)))
                ]

        folder =
            Decode.map3 (\name path kind -> { name = name, path = path, detail = if kind == "repository" then "git repository" else "folder" })
                (Decode.field "name" Decode.string)
                (Decode.field "path" Decode.string)
                (Decode.field "kind" Decode.string)
    in
    Decode.map3 Place (Decode.field "path" Decode.string) (Decode.field "folders" (Decode.list folder)) (Decode.field "claude" claude)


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
                    case sheet.stage of
                        Arrived arrival ->
                            ( Open { sheet | stage = Arrived { arrival | folder = text, attempt = Choosing } }, [] )

                        _ ->
                            ( Open { sheet | target = text, stage = Picking Nothing }, [] )

                Looked ->
                    case sheet.stage of
                        Arrived arrival ->
                            ( Open { sheet | stage = Arrived { arrival | place = Loading } }, [ look arrival.target arrival.folder ] )

                        _ ->
                            ( model, [] )

                Entered path ->
                    case sheet.stage of
                        Arrived arrival ->
                            opening sheet { arrival | folder = path }

                        _ ->
                            ( model, [] )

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

                        Arrived arrival ->
                            case arrival.attempt of
                                Launching ->
                                    ( model, [] )

                                _ ->
                                    opening sheet arrival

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

                        Arrived _ ->
                            ( Closed, [ Joined ] )

                Cancel ->
                    case sheet.stage of
                        Picking _ ->
                            ( Closed, [] )

                        Connecting connecting ->
                            ( Open { sheet | stage = Picking Nothing }, [ call "disconnect" "node" "disconnect" [ ( "host", Encode.string connecting.target ) ] ] )

                        Arrived arrival ->
                            case arrival.attempt of
                                Launching ->
                                    ( Open { sheet | stage = Arrived { arrival | attempt = Choosing } }, [] )

                                _ ->
                                    ( Open { sheet | stage = Picking Nothing, connected = List.filter ((/=) arrival.target) sheet.connected }, [ call "disconnect" "node" "disconnect" [ ( "host", Encode.string arrival.target ) ] ] )

                Ask ->
                    ( Closed, [ AskAgent ] )


answered : String -> Result String Decode.Value -> Model -> ( Model, List Order )
answered key result model =
    case model of
        Closed ->
            ( model, [] )

        Open sheet ->
            case ( key, result ) of
                ( "ssh:hosts", Ok value ) ->
                    ( Open { sheet | hosts = Result.withDefault (Broken "TeaIDE could not read ~/.ssh/config.") (Result.map Loaded (Decode.decodeValue hostsDecoder value)) }, [] )

                ( "ssh:hosts", Err text ) ->
                    ( Open { sheet | hosts = Broken text }, [] )

                ( "ssh:joined", Ok value ) ->
                    let
                        machines =
                            Result.withDefault [] (Decode.decodeValue machinesDecoder value)
                    in
                    ( Open
                        { sheet
                            | connected = connectedOf machines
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

                                    _ ->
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
                                    ( Open { sheet | stage = Arrived { target = connecting.target, folder = "~", place = Loading, attempt = Choosing } }, [ look connecting.target "~" ] )

                                else
                                    ( model, [] )

                            ( Connecting connecting, Err text ) ->
                                if "ssh:connect:" ++ connecting.target == key then
                                    ( Open { sheet | stage = Picking (Just text) }, [] )

                                else
                                    ( model, [] )

                            _ ->
                                ( model, [] )

                    else if String.startsWith "ssh:look:" key then
                        case sheet.stage of
                            Arrived arrival ->
                                if key == "ssh:look:" ++ arrival.target then
                                    ( Open
                                        { sheet
                                            | stage =
                                                Arrived
                                                    (case Result.andThen (Result.mapError Decode.errorToString << Decode.decodeValue placeDecoder) result of
                                                        Ok place ->
                                                            { arrival | place = Loaded place, folder = place.path }

                                                        Err text ->
                                                            { arrival | place = Broken text }
                                                    )
                                        }
                                    , []
                                    )

                                else
                                    ( model, [] )

                            _ ->
                                ( model, [] )

                    else if String.startsWith "ssh:open:" key then
                        case ( sheet.stage, Result.andThen (Result.mapError Decode.errorToString << Decode.decodeValue (Decode.at [ "project", "url" ] Decode.string)) result ) of
                            ( Arrived arrival, answered ) ->
                                case ( arrival.attempt, answered ) of
                                    ( Launching, Ok url ) ->
                                        ( Closed, [ Joined, Visit url ] )

                                    ( Launching, Err text ) ->
                                        ( Open { sheet | stage = Arrived { arrival | attempt = Refused text } }, [] )

                                    _ ->
                                        ( model, [] )

                            _ ->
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

                detail host =
                    addressOf host ++ Maybe.withDefault "" (Maybe.map (\through -> " · through " ++ through) host.through)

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
                            Maybe.withDefault connecting.target (Maybe.map addressOf host)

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

                Arrived arrival ->
                    let
                        there =
                            "Claude Code on " ++ arrival.target

                        named =
                            Maybe.withDefault arrival.folder (List.head (List.reverse (List.filter ((/=) "") (String.split "/" arrival.folder))))

                        claudeRow place =
                            Ui.Sheet.standing
                                (case place.claude of
                                    SignedIn account ->
                                        { icon = "chat", title = there, detail = Maybe.withDefault "signed in" (Maybe.map ((++) "signed in as ") account), aside = "Ready", chosen = Ui.Sheet.Done }

                                    SignedOut ->
                                        { icon = "chat", title = there, detail = "run claude there once to sign in", aside = "Not signed in", chosen = Ui.Sheet.Ahead }

                                    NotInstalled ->
                                        { icon = "chat", title = there, detail = "chats with Claude need it there", aside = "Not installed", chosen = Ui.Sheet.Ahead }

                                    Unsure ->
                                        { icon = "chat", title = there, detail = "it did not say whose sign-in it holds", aside = "", chosen = Ui.Sheet.Ahead }
                                )

                        folderRow found =
                            Ui.Sheet.row
                                { icon = "folder"
                                , title = found.name
                                , detail = found.detail
                                , aside = ""
                                , chosen =
                                    if found.path == arrival.folder then
                                        Ui.Sheet.Chosen

                                    else
                                        Ui.Sheet.Unchosen
                                , onPress = toMsg (Typed found.path)
                                , onOpen = toMsg (Entered found.path)
                                }

                        inside =
                            case arrival.place of
                                Loading ->
                                    [ Ui.Sheet.steps [ { step = Ui.Sheet.Now, text = "Reading the folders on " ++ arrival.target, aside = "" } ] ]

                                Broken _ ->
                                    []

                                Loaded place ->
                                    [ Ui.Sheet.group ("Folders in " ++ place.path) (List.map folderRow place.folders)
                                    , Ui.Sheet.group "Agents there use" [ claudeRow place ]
                                    ]
                    in
                    case arrival.attempt of
                        Launching ->
                            Ui.Sheet.waiting
                                { icon = "virtual-machine"
                                , title = "Opening " ++ named ++ " on " ++ arrival.target
                                , said = named ++ " is starting on " ++ arrival.target ++ "."
                                , close = toMsg Close
                                , keys = [ ( Ui.Sheet.Escape, toMsg Cancel ) ]
                                , body =
                                    [ Ui.Sheet.steps
                                        [ { step = Ui.Sheet.Done, text = "Connected to " ++ arrival.target, aside = "" }
                                        , { step = Ui.Sheet.Now, text = "Starting TeaIDE in " ++ named, aside = "" }
                                        , { step = Ui.Sheet.Ahead, text = "Opening its window", aside = "" }
                                        ]
                                    ]
                                , help = "Its window opens by itself when it is ready."
                                , cancel = toMsg Cancel
                                }

                        _ ->
                            Ui.Sheet.arrived
                                { icon = "virtual-machine"
                                , title = "Connected to " ++ arrival.target
                                , said = arrival.target ++ " is ready. Pick a folder; it opens in a window of its own."
                                , close = toMsg Close
                                , keys = [ ( Ui.Sheet.Escape, toMsg Close ), ( Ui.Sheet.Enter, toMsg Connect ), ( Ui.Sheet.Tab, toMsg Looked ) ]
                                , body = Ui.Sheet.field { id = "ssh-folder", label = "Folder on " ++ arrival.target, value = arrival.folder, placeholder = "~/project", onInput = toMsg << Typed } :: inside
                                , help =
                                    case ( arrival.attempt, arrival.place ) of
                                        ( Refused why, _ ) ->
                                            why

                                        ( _, Broken why ) ->
                                            why

                                        _ ->
                                            "Files, commands, chats and Claude in that window are " ++ arrival.target ++ "'s. This window stays on this computer."
                                , leave = { label = "Disconnect", onPress = toMsg Cancel }
                                , primary = { label = "Open in a new window", onPress = toMsg Connect }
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
                                                                    , fact "Through" (Maybe.map (\through -> through ++ Maybe.withDefault "" (Maybe.map (\jump -> " (" ++ addressOf jump ++ ")") (named through))) host.through)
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
