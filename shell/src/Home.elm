module Home exposing (Listing(..), Model, Msg(..), Order(..), Refusal, answered, empty, keys, known, listed, opened, projects, prompt, refresh, setup, update, workspacePrompt)

{-| The start surface's parts that know this machine: with no project open, the prompt that opens, clones or connects; in any window, the recent projects, the ways to start and the machines.
-}

import Asked exposing (Asked(..), Wish(..))

import Dict exposing (Dict)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import ModelSetup
import Prompt
import Protocol exposing (Command(..))
import Widget
import Ui.Notification


type Load a
    = Loading
    | Loaded a
    | Broken String


type Branch
    = OnBranch String
    | Detached String
    | Unborn String
    | NoRepository


type Activity
    = Never
    | Last Float


{-| What waits for the person in a project: a question, a change to review, a call to allow, a merge conflict.
-}
type Waits
    = Question
    | Diff
    | Consent
    | Conflict


type alias Project =
    { id : String
    , path : String
    , name : String
    , branch : Branch
    , activity : Activity
    , running : Int
    , waiting : List ( Waits, String )
    , model : ModelSetup.Setup
    }


type alias Here =
    { machine : String, home : String, startedIn : Maybe String, version : Maybe String, missing : List Missing }


{-| A tool this machine lacks, and what it is needed for.
-}
type alias Missing =
    { tool : String, for : String }


type alias Host =
    { id : String, name : String, state : String }


type alias Remote =
    { id : String, path : String }


type FolderKind
    = PlainFolder
    | Repository
    | TeaideProject


type alias Folder =
    { name : String, path : String, kind : FolderKind }


{-| What the field asks for: anything, a folder to open, a repository to clone, or a host to connect to.
-}
type Asking
    = Anything
    | AFolder
    | ARepository
    | AHost


type Trust
    = KnownHosts
    | AcceptNew


type Tab
    = SameTab
    | NewTab


type Item
    = OpenRecent Project
    | OpenStartedIn String
    | Begin Asking
    | OpenFolder String
    | OpenFound String
    | CloneFrom String String
    | ConnectTo String Trust
    | OnHost Host
    | OpenRemote Host Remote


{-| A row's second line: where the thing is, or what waits there for the person.
-}
type Line
    = Path String
    | Waiting String String


type Busy
    = Idle
    | Working String


type alias Problem =
    { text : String, retry : Maybe Item }


{-| Where the recent projects show with the prompt empty: as its completions, or in a list of their own under it (the
Projects start), where the completions would repeat them.
-}
type Listing
    = RecentsOnFocus
    | RecentsBelow


{-| Whether the person has moved through the rows with the arrows since the field last changed: a field with nothing
typed after its last / or @ points at no row until they do, so Enter on it opens nothing nobody chose.
-}
type Walk
    = Resting
    | Walking


type alias Model =
    { here : Load Here
    , projects : Load (List Project)
    , now : Float
    , hosts : List Host
    , query : String
    , asking : Asking
    , active : Int
    , walk : Walk
    , listing : Listing
    , folders : Dict String (Load (List Folder))
    , remote : Maybe ( Host, Load (List Remote) )
    , busy : Busy
    , problem : Maybe Problem
    , destination : Maybe String
    }


type Msg
    = Typed String
    | Moved Int
    | Ran Tab
    | Completed
    | Escaped
    | Chose Int Tab
    | Retried
    | Asked Asking
    | Visited Host
    | Focus
    | LaunchApp String
    | Picked Item Tab


{-| What the launcher asks of the shell: a call to the core, a project's address here or in a new tab, the field's focus or text.
-}
type Order
    = Call Command
    | Go String
    | GoNewTab String
    | FocusField
    | SetField String


{-| Why a call was refused: the core's code when it gave one, and words for the person.
-}
type alias Refusal =
    { code : String, text : String }


empty : Model
empty =
    { here = Loading
    , projects = Loading
    , now = 0
    , hosts = []
    , query = ""
    , asking = Anything
    , active = 0
    , walk = Resting
    , listing = RecentsOnFocus
    , folders = Dict.empty
    , remote = Nothing
    , busy = Idle
    , problem = Nothing
    , destination = Nothing
    }


call : String -> String -> List ( String, Encode.Value ) -> Order
call key tool fields =
    Call (ToolCall { call = "home:" ++ key, integration = "node", tool = tool, arguments = Encode.object fields })


opened : List Order
opened =
    refresh ++ [ FocusField ]


refresh : List Order
refresh =
    [ call "here" "here" [], call "recent" "recent" [], call "hosts" "hosts" [] ]


keys : Decode.Decoder Msg
keys =
    Decode.map4
        (\key held shifted alted -> { key = String.toLower key, held = held, shifted = shifted, alted = alted })
        (Decode.field "key" Decode.string)
        (Decode.map2 (||) (Decode.field "metaKey" Decode.bool) (Decode.field "ctrlKey" Decode.bool))
        (Decode.field "shiftKey" Decode.bool)
        (Decode.field "altKey" Decode.bool)
        |> Decode.andThen
            (\press ->
                case ( press.key, ( press.held, press.shifted, press.alted ) ) of
                    ( "p", ( True, False, False ) ) ->
                        Decode.succeed Focus

                    ( "o", ( True, False, False ) ) ->
                        Decode.succeed (Asked AFolder)

                    ( "g", ( True, True, False ) ) ->
                        Decode.succeed (Asked ARepository)

                    ( "s", ( True, True, False ) ) ->
                        Decode.succeed (Asked AHost)

                    _ ->
                        Decode.fail press.key
            )


home : Model -> String
home model =
    case model.here of
        Loaded here ->
            here.home

        Loading ->
            ""

        Broken _ ->
            ""


known : Model -> { home : String, now : Float, recents : List { name : String, path : String } }
known model =
    { home = home model
    , now = model.now
    , recents =
        case model.projects of
            Loaded projects ->
                List.map (\project -> { name = project.name, path = project.path }) projects

            Loading ->
                []

            Broken _ ->
                []
    }


shown : Model -> String -> String
shown model path =
    let
        prefix =
            home model
    in
    if not (String.isEmpty prefix) && (path == prefix || String.startsWith (prefix ++ "/") path) then
        "~" ++ String.dropLeft (String.length prefix) path

    else
        path


expanded : Model -> String -> String
expanded model path =
    if path == "~" || String.startsWith "~/" path then
        home model ++ String.dropLeft 1 path

    else
        path


folderOf : String -> String
folderOf path =
    if String.endsWith "/" path then
        path

    else
        String.join "/" (List.reverse (List.drop 1 (List.reverse (String.split "/" path)))) ++ "/"


leaf : String -> String
leaf path =
    Maybe.withDefault "" (List.head (List.reverse (String.split "/" path)))


looksLike : String -> Asking
looksLike text =
    case Asked.read text of
        GitUrl _ ->
            ARepository

        FolderPath _ ->
            AFolder

        SshTarget _ ->
            AHost

        Mention _ ->
            Anything

        Words _ _ ->
            Anything


typedPath : Model -> String
typedPath model =
    case Asked.read model.query of
        FolderPath path ->
            path

        _ ->
            String.trim model.query


roots : Model -> List String
roots model =
    case home model of
        "" ->
            []

        prefix ->
            List.map (\root -> prefix ++ "/" ++ root ++ "/") [ "Work", "Home", "code", "src", "Projects", "Developer" ]


beginLabel : Asking -> String
beginLabel asking =
    case asking of
        AFolder ->
            "Open a folder…"

        ARepository ->
            "Clone a repository…"

        AHost ->
            "Connect to a host over SSH…"

        Anything ->
            ""


groups : Model -> List ( String, List Item )
groups model =
    let
        query =
            String.trim model.query

        lower =
            String.toLower query

        recents =
            case model.projects of
                Loaded projects ->
                    projects

                Loading ->
                    []

                Broken _ ->
                    []

        cloneInto url =
            let
                last =
                    leaf (String.replace ":" "/" (String.trim url))

                parent =
                    Maybe.withDefault (home model ++ "/") (Maybe.map (\latest -> folderOf latest.path) (List.head recents))
            in
            parent
                ++ (if String.endsWith ".git" last then
                        String.dropRight 4 last

                    else
                        last
                   )

        starts =
            [ Begin AFolder, Begin ARepository, Begin AHost ]

        startedIn =
            case model.here of
                Loaded here ->
                    Maybe.andThen
                        (\path ->
                            if List.any (\project -> project.path == path) recents then
                                Nothing

                            else
                                Just ( "This folder", [ OpenStartedIn path ] )
                        )
                        here.startedIn

                Loading ->
                    Nothing

                Broken _ ->
                    Nothing

        remoteHosts =
            List.filter (\host -> host.id /= "local") model.hosts

        remoteGroup =
            case model.remote of
                Just ( host, Loaded found ) ->
                    [ ( "On " ++ host.name, List.map (OpenRemote host) found ) ]

                _ ->
                    []

        folderGroup =
            let
                path =
                    expanded model
                        (if String.isEmpty query then
                            "~/"

                         else
                            typedPath model
                        )

                completions =
                    folderMatches model path

                exact =
                    if String.endsWith "/" path && String.length path > 1 && path /= home model ++ "/" then
                        [ OpenFolder (String.dropRight 1 path) ]

                    else
                        []
            in
            [ ( "Folders", exact ++ List.map (\folder -> OpenFolder folder.path) (List.take shownFolders completions) ) ]

        matching project =
            String.contains lower (String.toLower project.name) || String.contains lower (String.toLower (shown model project.path))

        ranked name nameOf candidates =
            let
                wanted =
                    String.toLower (String.trim name)

                distance a b =
                    List.foldl
                        (\( row, char ) previous ->
                            List.reverse
                                (Tuple.first
                                    (List.foldl
                                        (\( ( diagonal, above ), other ) ( cells, left ) ->
                                            let
                                                cost =
                                                    if char == other then
                                                        0

                                                    else
                                                        1

                                                cell =
                                                    min (min (left + 1) (above + 1)) (diagonal + cost)
                                            in
                                            ( cell :: cells, cell )
                                        )
                                        ( [ row ], row )
                                        (List.map2 Tuple.pair (List.map2 Tuple.pair previous (List.drop 1 previous)) (String.toList b))
                                    )
                                )
                        )
                        (List.range 0 (String.length b))
                        (List.indexedMap (\at char -> ( at + 1, char )) (String.toList a))
                        |> List.reverse
                        |> List.head
                        |> Maybe.withDefault (String.length b)

                allowed =
                    if String.length wanted < 3 then
                        0

                    else if String.length wanted < 6 then
                        1

                    else
                        2

                closeness candidate =
                    let
                        low =
                            String.toLower (nameOf candidate)
                    in
                    if low == wanted then
                        Just 0

                    else if String.startsWith wanted low then
                        Just 1

                    else if String.contains wanted low then
                        Just 2

                    else
                        let
                            whole =
                                distance wanted low

                            start =
                                distance wanted (String.left (String.length wanted) low)
                        in
                        if whole <= allowed then
                            Just (3 + whole)

                        else if start <= allowed then
                            Just (4 + start)

                        else
                            Nothing
            in
            List.map Tuple.second
                (List.sortBy Tuple.first
                    (List.filterMap (\candidate -> Maybe.map (\score -> ( score, candidate )) (closeness candidate)) candidates)
                )
    in
    List.filter (\( _, entries ) -> not (List.isEmpty entries))
        (case ( model.asking, looksLike query ) of
            ( AFolder, _ ) ->
                folderGroup

            ( Anything, AFolder ) ->
                folderGroup

            ( ARepository, _ ) ->
                if String.isEmpty query then
                    []

                else
                    [ ( "Git URL", [ CloneFrom query (cloneInto query) ] ) ]

            ( Anything, ARepository ) ->
                case Asked.read query of
                    GitUrl url ->
                        [ ( "Git URL", [ CloneFrom url (cloneInto url) ] ) ]

                    _ ->
                        []

            ( AHost, _ ) ->
                if String.isEmpty query then
                    ( "Hosts", List.map OnHost remoteHosts ) :: remoteGroup

                else
                    ( "Host", [ ConnectTo query KnownHosts ] ) :: remoteGroup

            ( Anything, AHost ) ->
                case Asked.read query of
                    SshTarget target ->
                        [ ( "Host", [ ConnectTo target KnownHosts ] ) ]

                    _ ->
                        []

            ( Anything, Anything ) ->
                case Asked.read query of
                    Mention name ->
                        [ ( "Recent projects", List.map OpenRecent (ranked name .name recents) ) ]

                    Words wish name ->
                        if not (String.isEmpty name) then
                            let
                                found =
                                    List.filter (\folder -> not (List.any (\project -> project.path == folder.path) recents))
                                        (List.concatMap (\root -> Maybe.withDefault [] (Maybe.map loadedFolders (Dict.get root model.folders))) (roots model))

                                named =
                                    [ ( "Recent projects", List.map OpenRecent (ranked name .name recents) )
                                    , ( "In your folders", List.map (\folder -> OpenFound folder.path) (List.take shownFolders (ranked name .name found)) )
                                    ]

                                hostsNamed =
                                    ( "Hosts", List.map OnHost (ranked name .name remoteHosts) )
                            in
                            case wish of
                                ToConnect ->
                                    hostsNamed :: named

                                ToClone ->
                                    ( "Start", [ Begin ARepository ] ) :: named

                                ToOpen ->
                                    named ++ [ hostsNamed ]

                                Unsaid ->
                                    named ++ [ hostsNamed ]

                        else if String.isEmpty query then
                            Maybe.withDefault [] (Maybe.map List.singleton startedIn)
                                ++ (case model.listing of
                                        RecentsOnFocus ->
                                            [ ( "Recent projects", List.map OpenRecent (List.take 5 recents) ) ]

                                        RecentsBelow ->
                                            []
                                   )
                                ++ remoteGroup

                        else
                            [ ( "Recent projects", List.map OpenRecent (List.filter matching recents) )
                            , ( "Start"
                              , List.filter
                                    (\item ->
                                        case item of
                                            Begin asking ->
                                                String.contains lower (String.toLower (beginLabel asking))

                                            _ ->
                                                False
                                    )
                                    starts
                              )
                            , ( "Hosts", List.map OnHost (List.filter (\host -> String.contains lower (String.toLower host.name)) remoteHosts) )
                            ]

                    _ ->
                        []
        )


items : Model -> List Item
items model =
    List.concatMap Tuple.second (groups model)


shownFolders : Int
shownFolders =
    8


loadedFolders : Load (List Folder) -> List Folder
loadedFolders load =
    case load of
        Loaded folders ->
            folders

        Loading ->
            []

        Broken _ ->
            []


folderMatches : Model -> String -> List Folder
folderMatches model path =
    case Dict.get (folderOf path) model.folders of
        Just (Loaded folders) ->
            List.sortBy
                (\folder ->
                    if folder.name == leaf path then
                        0

                    else
                        1
                )
                (List.filter (\folder -> String.startsWith (String.toLower (leaf path)) (String.toLower folder.name)) folders)

        _ ->
            []


activeItem : Model -> Maybe Item
activeItem model =
    let
        typed =
            case Asked.read model.query of
                Mention name ->
                    name

                FolderPath path ->
                    leaf path

                GitUrl url ->
                    url

                SshTarget target ->
                    target

                Words _ words ->
                    words
    in
    case ( model.walk, String.isEmpty typed ) of
        ( Resting, True ) ->
            Nothing

        _ ->
            List.head (List.drop model.active (items model))


listed : Listing -> Model -> Model
listed listing model =
    { model | listing = listing }


foldersFor : Model -> ( Model, List Order )
foldersFor model =
    let
        typed =
            String.trim model.query

        dir =
            folderOf
                (expanded model
                    (if String.isEmpty typed then
                        "~/"

                     else
                        typedPath model
                    )
                )

        wanted =
            case ( model.asking, Asked.read typed, home model ) of
                ( _, _, "" ) ->
                    []

                ( AFolder, _, _ ) ->
                    [ dir ]

                ( Anything, FolderPath _, _ ) ->
                    [ dir ]

                ( Anything, Words _ name, _ ) ->
                    if String.isEmpty name then
                        []

                    else
                        roots model

                _ ->
                    []

        missing =
            List.filter (\folder -> not (Dict.member folder model.folders)) wanted
    in
    ( { model | folders = List.foldl (\folder -> Dict.insert folder Loading) model.folders missing }
    , List.map (\folder -> call ("folders:" ++ folder) "folders" [ ( "path", Encode.string folder ) ]) missing
    )


run : Tab -> Item -> Model -> ( Model, List Order )
run tab item model =
    let
        tabbed =
            case tab of
                SameTab ->
                    "same"

                NewTab ->
                    "new"

        opening name folder =
            ( { model | busy = Working ("Opening " ++ name ++ "…"), problem = Nothing }, [ call ("open:" ++ tabbed) "open" [ ( "folder", Encode.string folder ) ] ] )
    in
    case item of
        OpenRecent project ->
            opening project.name project.path

        OpenStartedIn path ->
            opening (leaf path) path

        OpenFolder path ->
            opening (shown model path) path

        OpenFound path ->
            opening (leaf path) path

        Begin asking ->
            foldersFor
                { model
                    | asking = asking
                    , active = 0
                    , problem = Nothing
                    , query =
                        case ( asking, model.projects ) of
                            ( AFolder, Loaded (latest :: _) ) ->
                                shown model (folderOf latest.path)

                            ( AFolder, _ ) ->
                                "~/"

                            _ ->
                                ""
                }
                |> (\( next, orders ) -> ( next, SetField next.query :: FocusField :: orders ))

        CloneFrom url folder ->
            ( { model | busy = Working ("Cloning into " ++ shown model folder ++ "…"), problem = Nothing }
            , [ call "clone" "clone" [ ( "url", Encode.string url ), ( "folder", Encode.string folder ) ] ]
            )

        ConnectTo target trust ->
            ( { model | busy = Working ("Connecting to " ++ target ++ "…"), problem = Nothing }
            , [ call ("connect:" ++ target)
                    "connect"
                    [ ( "target", Encode.string target )
                    , ( "accept_new"
                      , Encode.string
                            (case trust of
                                AcceptNew ->
                                    "yes"

                                KnownHosts ->
                                    "no"
                            )
                      )
                    ]
              ]
            )

        OnHost host ->
            ( { model | remote = Just ( host, Loading ), asking = AHost, query = "", active = 0 }
            , [ SetField "", call ("projects:" ++ host.id) "projects" [ ( "host", Encode.string host.id ) ] ]
            )

        OpenRemote host remote ->
            ( { model | busy = Working ("Opening " ++ leaf remote.path ++ " on " ++ host.name ++ "…"), problem = Nothing }
            , [ call ("open:" ++ tabbed) "open" [ ( "folder", Encode.string remote.path ), ( "host", Encode.string host.id ) ] ]
            )


update : Msg -> Model -> ( Model, List Order )
update msg model =
    case msg of
        LaunchApp app ->
            case model.busy of
                Idle ->
                    ( { model | destination = Just app }, [ FocusField ] )

                Working _ ->
                    ( model, [] )

        Typed text ->
            foldersFor { model | query = text, active = 0, walk = Resting, problem = Nothing }

        Moved by ->
            case List.length (items model) of
                0 ->
                    ( model, [] )

                count ->
                    case activeItem model of
                        Nothing ->
                            ( { model
                                | walk = Walking
                                , active =
                                    if by > 0 then
                                        0

                                    else
                                        count - 1
                              }
                            , []
                            )

                        Just _ ->
                            ( { model | active = modBy count (model.active + by), walk = Walking }, [] )

        Ran tab ->
            case ( activeItem model, String.trim model.query ) of
                ( Just item, _ ) ->
                    run tab item model

                ( Nothing, "" ) ->
                    ( model, [] )

                ( Nothing, words ) ->
                    ( model, [ Call (ToolCall { call = "home:summon", integration = "agents", tool = "summon", arguments = Encode.object [ ( "text", Encode.string words ) ] }) ] )

        Chose index tab ->
            Maybe.withDefault ( model, [] ) (Maybe.map (\item -> run tab item { model | active = index }) (List.head (List.drop index (items model))))

        Retried ->
            Maybe.withDefault ( model, [] ) (Maybe.map (\item -> run SameTab item model) (Maybe.andThen .retry model.problem))

        Completed ->
            case activeItem model of
                Just (OpenFolder path) ->
                    foldersFor { model | query = shown model path ++ "/", asking = AFolder, active = 0 }
                        |> Tuple.mapSecond ((::) (SetField (shown model path ++ "/")))

                _ ->
                    ( model, [] )

        Escaped ->
            if String.isEmpty model.query then
                ( { model | asking = Anything, remote = Nothing, active = 0, walk = Resting, problem = Nothing, destination = Nothing }, [ SetField "", FocusField ] )

            else
                ( { model | query = "", active = 0, walk = Resting, problem = Nothing }, [ SetField "", FocusField ] )

        Visited host ->
            run SameTab (OnHost host) model

        Asked asking ->
            run SameTab (Begin asking) model

        Focus ->
            ( model, [ FocusField ] )

        Picked item tab ->
            run tab item model


answered : String -> Result Refusal Decode.Value -> Model -> ( Model, List Order )
answered key outcome model =
    let
        rest =
            String.dropLeft (String.length "home:") key

        failed refusal retry =
            ( { model | busy = Idle, problem = Just { text = refusal.text, retry = retry } }, [] )

        went tab value =
            case Decode.decodeValue (Decode.oneOf [ Decode.field "url" Decode.string, Decode.at [ "project", "url" ] Decode.string ]) value of
                Ok url ->
                    let
                        target =
                            url ++ Maybe.withDefault "" (Maybe.map (\app -> "&home-app=" ++ app) model.destination)
                    in
                    ( { model | busy = Idle }
                    , (case tab of
                        SameTab ->
                            Go target

                        NewTab ->
                            GoNewTab target
                      )
                        :: refresh
                    )

                Err _ ->
                    ( { model | busy = Idle, problem = Just { text = "The project opened, but its core gave no address yet. Try again in a moment.", retry = Nothing } }, refresh )

        loaded decoder =
            case outcome of
                Ok value ->
                    Result.withDefault (Broken "The core's answer could not be read.") (Result.map Loaded (Decode.decodeValue decoder value))

                Err refusal ->
                    Broken refusal.text

        text field =
            Decode.oneOf [ Decode.field field Decode.string, Decode.succeed "" ]

        project =
            Decode.map7
                (\( id, path ) name branch activity running waiting setup ->
                    { id = id, path = path, name = name, branch = branch, activity = activity, running = running, waiting = waiting, model = setup }
                )
                (Decode.map2 Tuple.pair (Decode.field "id" Decode.string) (Decode.field "path" Decode.string))
                (Decode.field "name" Decode.string)
                (Decode.oneOf
                    [ Decode.field "branch"
                        (Decode.oneOf
                            [ Decode.map OnBranch (Decode.field "on" Decode.string)
                            , Decode.map Detached (Decode.field "detached" Decode.string)
                            , Decode.map Unborn (Decode.field "unborn" Decode.string)
                            , Decode.succeed NoRepository
                            ]
                        )
                    , Decode.succeed NoRepository
                    ]
                )
                (Decode.oneOf [ Decode.map Last (Decode.field "active" Decode.float), Decode.succeed Never ])
                (Decode.oneOf [ Decode.field "running" Decode.int, Decode.succeed 0 ])
                (Decode.oneOf
                    [ Decode.field "waiting"
                        (Decode.list
                            (Decode.map2 Tuple.pair
                                (Decode.map
                                    (\kind ->
                                        case kind of
                                            "question" ->
                                                Question

                                            "consent" ->
                                                Consent

                                            "conflict" ->
                                                Conflict

                                            _ ->
                                                Diff
                                    )
                                    (text "kind")
                                )
                                (text "title")
                            )
                        )
                    , Decode.succeed []
                    ]
                )
                (Decode.oneOf [ Decode.field "model" ModelSetup.decoder, Decode.succeed ModelSetup.Unset ])
    in
    case ( rest, outcome ) of
        ( "here", _ ) ->
            ( { model
                | here =
                    loaded
                        (Decode.map5 Here
                            (text "machine")
                            (text "home")
                            (Decode.maybe (Decode.field "started_in" Decode.string))
                            (Decode.maybe (text "version"))
                            (Decode.oneOf [ Decode.field "missing" (Decode.list (Decode.map2 Missing (text "tool") (text "for"))), Decode.succeed [] ])
                        )
              }
            , []
            )

        ( "summon", Ok _ ) ->
            ( { model | query = "", active = 0, walk = Resting, problem = Nothing }, [ SetField "" ] )

        ( "summon", Err _ ) ->
            ( model, [] )

        ( "recent", Ok value ) ->
            ( { model
                | projects = loaded (Decode.field "projects" (Decode.list project))
                , now = Result.withDefault model.now (Decode.decodeValue (Decode.field "now" Decode.float) value)
              }
            , []
            )

        ( "recent", Err refusal ) ->
            ( { model | projects = Broken refusal.text }, [] )

        ( "hosts", Ok value ) ->
            ( { model | hosts = Result.withDefault model.hosts (Decode.decodeValue (Decode.field "hosts" (Decode.list (Decode.map3 Host (Decode.field "id" Decode.string) (Decode.oneOf [ Decode.field "name" Decode.string, Decode.field "id" Decode.string ]) (text "state")))) value) }, [] )

        ( "hosts", Err _ ) ->
            ( model, [] )

        ( "clone", Ok value ) ->
            went SameTab value

        ( "clone", Err refusal ) ->
            failed refusal Nothing

        ( "open:new", Ok value ) ->
            went NewTab value

        ( "open:same", Ok value ) ->
            went SameTab value

        ( _, Ok _ ) ->
            if String.startsWith "folders:" rest then
                ( { model
                    | folders =
                        Dict.insert (String.dropLeft (String.length "folders:") rest)
                            (loaded
                                (Decode.field "folders"
                                    (Decode.list
                                        (Decode.map3 Folder
                                            (Decode.field "name" Decode.string)
                                            (Decode.field "path" Decode.string)
                                            (Decode.map
                                                (\kind ->
                                                    case kind of
                                                        "project" ->
                                                            TeaideProject

                                                        "repository" ->
                                                            Repository

                                                        _ ->
                                                            PlainFolder
                                                )
                                                (text "kind")
                                            )
                                        )
                                    )
                                )
                            )
                            model.folders
                  }
                , []
                )

            else if String.startsWith "projects:" rest then
                ( { model | remote = Maybe.map (\( host, _ ) -> ( host, loaded (Decode.field "projects" (Decode.list (Decode.map2 Remote (Decode.field "id" Decode.string) (text "path")))) )) model.remote }, [] )

            else if String.startsWith "connect:" rest then
                ( { model | busy = Idle, asking = AHost, query = "", active = 0 }, SetField "" :: refresh )

            else
                ( model, [] )

        ( _, Err refusal ) ->
            if String.startsWith "connect:" rest && refusal.code == "host_key_unknown" then
                failed { refusal | text = "TeaIDE has not seen this host's key before. Check its fingerprint with whoever runs the host, then trust it." }
                    (Just (ConnectTo (String.dropLeft (String.length "connect:") rest) AcceptNew))

            else if String.startsWith "folders:" rest then
                ( { model | folders = Dict.insert (String.dropLeft (String.length "folders:") rest) (Broken refusal.text) model.folders }, [] )

            else if String.startsWith "projects:" rest then
                ( { model | remote = Maybe.map (\( host, _ ) -> ( host, Broken refusal.text )) model.remote }, [] )

            else
                failed refusal Nothing


rowLabel : Model -> Item -> ( String, Maybe Prompt.Detail )
rowLabel model item =
    let
        named url =
            let
                parts =
                    String.split "/"
                        (String.replace ":"
                            "/"
                            (if String.endsWith ".git" url then
                                String.dropRight 4 url

                             else
                                url
                            )
                        )
            in
            String.join "/" (List.drop (List.length parts - 2) parts)

        lastTwo path =
            let
                parts =
                    String.split "/" path
            in
            if List.length parts > 3 then
                "…/" ++ String.join "/" (List.drop (List.length parts - 2) parts)

            else
                path
    in
    case item of
        OpenRecent project ->
            ( project.name, Just (Prompt.Place (lastTwo (shown model (String.dropRight 1 (folderOf project.path))))) )

        OpenStartedIn path ->
            ( "Open " ++ leaf path, Just (Prompt.Said "where TeaIDE started") )

        Begin asking ->
            ( beginLabel asking, Nothing )

        OpenFolder path ->
            ( leaf path
            , Maybe.andThen
                (\folder ->
                    case folder.kind of
                        TeaideProject ->
                            Just (Prompt.Said "TeaIDE project")

                        Repository ->
                            Just (Prompt.Said "git repository")

                        PlainFolder ->
                            Nothing
                )
                (List.head (List.filter (\folder -> folder.path == path) (List.concatMap loadedFolders (Dict.values model.folders))))
            )

        OpenFound path ->
            ( leaf path, Just (Prompt.Place (shown model path)) )

        CloneFrom url folder ->
            ( "Clone " ++ named url
            , Just (Prompt.Place (lastTwo (shown model folder)))
            )

        ConnectTo target trust ->
            case trust of
                KnownHosts ->
                    ( "Connect to " ++ target, Just (Prompt.Said "over SSH, with your keys") )

                AcceptNew ->
                    ( "Trust the host's key and connect", Just (Prompt.Place target) )

        OnHost host ->
            ( host.name, Just (Prompt.Said host.state) )

        OpenRemote host remote ->
            ( leaf remote.path, Just (Prompt.Place (host.name ++ ":" ++ lastTwo remote.path)) )


detailText : Maybe Prompt.Detail -> String
detailText detail =
    case detail of
        Just (Prompt.Place text) ->
            text

        Just (Prompt.Said text) ->
            text

        Nothing ->
            ""


held : Decode.Decoder Bool
held =
    Decode.map2 (||) (Decode.field "metaKey" Decode.bool) (Decode.field "ctrlKey" Decode.bool)


tabOf : Bool -> Tab
tabOf found =
    if found then
        NewTab

    else
        SameTab


prompt : Model -> Html Msg
prompt model =
    Prompt.view (projectPrompt model)


workspacePrompt : Model -> Html Msg
workspacePrompt model =
    let
        config = projectPrompt model
    in
    Prompt.workspace
        { config
            | placeholder =
                case model.asking of
                    Anything ->
                        Maybe.withDefault "Open a project…" (Maybe.map (\app -> "Choose a project for " ++ app) model.destination)

                    _ ->
                        config.placeholder
        }


projectPrompt : Model -> Prompt.Config Msg
projectPrompt model =
    let
        glyph item =
            case item of
                OpenRecent _ ->
                    "folder"

                OpenStartedIn _ ->
                    "folder--open"

                Begin AFolder ->
                    "folder--open"

                Begin ARepository ->
                    "download"

                Begin AHost ->
                    "virtual-machine"

                Begin Anything ->
                    "search"

                OpenFolder _ ->
                    "folder"

                OpenFound _ ->
                    "folder"

                CloneFrom _ _ ->
                    "download"

                ConnectTo _ _ ->
                    "virtual-machine"

                OnHost _ ->
                    "virtual-machine"

                OpenRemote _ _ ->
                    "folder"

        chordOf item =
            case item of
                Begin AFolder ->
                    [ "⌘", "O" ]

                Begin ARepository ->
                    [ "⇧", "⌘", "G" ]

                Begin AHost ->
                    [ "⇧", "⌘", "S" ]

                _ ->
                    []

        ( _, grouped ) =
            List.foldl
                (\( label, entries ) ( offset, built ) ->
                    ( offset + List.length entries
                    , built
                        ++ [ { label = label
                             , rows =
                                List.indexedMap
                                    (\at item ->
                                        let
                                            ( title, detail ) =
                                                rowLabel model item
                                        in
                                        { index = offset + at, key = title ++ ":" ++ detailText detail, icon = glyph item, title = title, detail = detail, chord = chordOf item, chosen = Chose (offset + at) SameTab }
                                    )
                                    entries
                             }
                           ]
                    )
                )
                ( 0, [] )
                (groups model)

        tool label shape asking key =
            Html.node "cds-icon-button"
                [ attribute "kind" "ghost", attribute "size" "sm", attribute "align" "bottom", attribute "data-start" key, Html.Events.onClick (Asked asking) ]
                [ Widget.icon shape [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text label ] ]

        hint =
            case model.asking of
                Anything ->
                    []

                AFolder ->
                    [ "Tab completes a folder, Enter opens it. A folder without git can become a repository once it is open." ]

                ARepository ->
                    [ "Your own git and credentials clone it; it opens as a project when done." ]

                AHost ->
                    [ "Your SSH keys and config are used; TeaIDE installs itself on the host and its agents run there." ]

        unread =
            List.filterMap
                (\( dir, load ) ->
                    case ( load, List.member dir (roots model) ) of
                        ( Broken reason, False ) ->
                            Just ("Could not read " ++ shown model dir ++ ": " ++ reason)

                        _ ->
                            Nothing
                )
                (Dict.toList model.folders)
                ++ (case model.projects of
                        Broken reason ->
                            [ "Could not read the recent projects: " ++ reason ]

                        _ ->
                            []
                   )

        more =
            let
                path =
                    expanded model
                        (if String.isEmpty (String.trim model.query) then
                            "~/"

                         else
                            typedPath model
                        )

                count =
                    List.length (folderMatches model path)
            in
            case ( model.asking, looksLike model.query, count > shownFolders ) of
                ( AFolder, _, True ) ->
                    [ String.fromInt shownFolders ++ " of " ++ String.fromInt count ++ " folders; type a name to narrow them." ]

                ( Anything, AFolder, True ) ->
                    [ String.fromInt shownFolders ++ " of " ++ String.fromInt count ++ " folders; type a name to narrow them." ]

                _ ->
                    []

        nothing =
            case ( ( groups model, unread ), model.asking, String.isEmpty (String.trim model.query) ) of
                ( ( _, _ :: _ ), _, _ ) ->
                    unread

                ( ( [], [] ), AHost, True ) ->
                    [ "No host yet. Type one to connect." ]

                ( ( [], [] ), _, False ) ->
                    let
                        can =
                            "Type a path such as ~/Work/app, a recent project's name, a git URL to clone, or user@host to connect."

                        places =
                            String.join ", " (List.map (\root -> shown model (String.dropRight 1 root)) (roots model))
                    in
                    case Asked.read model.query of
                        Words ToClone _ ->
                            [ "To clone, give a git URL: https://…, git@host:owner/repo.git or github.com/owner/repo." ]

                        Words ToConnect _ ->
                            [ "To connect, give user@host, such as me@build-box." ]

                        Words _ "" ->
                            [ "Say what to open. " ++ can ]

                        Words _ name ->
                            [ "No recent project, and no folder in " ++ places ++ ", is called “" ++ name ++ "”. " ++ can ]

                        Mention name ->
                            [ "No recent project is called “" ++ name ++ "”. " ++ can ]

                        FolderPath path ->
                            [ "Nothing in " ++ shown model (folderOf (expanded model path)) ++ " starts with “" ++ leaf path ++ "”. " ++ can ]

                        _ ->
                            [ can ]

                _ ->
                    []

        status =
            case ( model.busy, model.problem ) of
                ( Working text, _ ) ->
                    [ Html.div [ class "sp-status", attribute "role" "status" ] [ Html.node "cds-inline-loading" [ attribute "status" "active" ] [ Html.text text ] ] ]

                ( Idle, Just problem ) ->
                    [ Html.node "cds-inline-notification"
                        [ class "sp-problem"
                        , attribute "kind" "error"
                        , attribute "low-contrast" ""
                        , attribute "hide-close-button" ""
                        ]
                        (Ui.Notification.title problem.text
                            :: Maybe.withDefault []
                            (Maybe.map
                                (\item ->
                                    [ Html.node "cds-button"
                                        [ attribute "slot" "action", attribute "kind" "ghost", attribute "size" "sm", Html.Events.onClick Retried ]
                                        [ Html.text (Tuple.first (rowLabel model item)) ]
                                    ]
                                )
                                problem.retry
                            )
                        )
                    ]

                ( Idle, Nothing ) ->
                    []
    in
    { heading = "Open a project"
        , label = "Open a project"
        , placeholder =
            case model.asking of
                Anything ->
                    case model.projects of
                        Loaded (_ :: _) ->
                            "A project's name, a folder path or a git URL"

                        _ ->
                            "Paste a folder path or a git URL"

                AFolder ->
                    "A folder to open, such as ~/dev/project"

                ARepository ->
                    "The repository's URL, such as https://github.com/owner/name"

                AHost ->
                    "user@host, user@host:port or a host from ~/.ssh/config"
        , field =
            [ Html.Events.on "input" (Decode.map Typed (Decode.at [ "target", "value" ] Decode.string))
            , Html.Events.preventDefaultOn "keydown"
                (Decode.map2 Tuple.pair (Decode.field "key" Decode.string) held
                    |> Decode.andThen
                        (\( key, chorded ) ->
                            case key of
                                "ArrowDown" ->
                                    Decode.succeed ( Moved 1, True )

                                "ArrowUp" ->
                                    Decode.succeed ( Moved -1, True )

                                "Enter" ->
                                    Decode.succeed ( Ran (tabOf chorded), True )

                                "Tab" ->
                                    case activeItem model of
                                        Just (OpenFolder _) ->
                                            Decode.succeed ( Completed, True )

                                        _ ->
                                            Decode.fail key

                                _ ->
                                    Decode.fail key
                        )
                )
            , Html.Events.on "keyup"
                (Decode.field "key" Decode.string
                    |> Decode.andThen
                        (\key ->
                            if key == "Escape" then
                                Decode.succeed Escaped

                            else
                                Decode.fail key
                        )
                )
            ]
        , context = []
        , tools =
            [ tool "Open a folder (⌘O)" "folder--open" AFolder "folder"
            , tool "Clone a repository (⇧⌘G)" "download" ARepository "clone"
            , tool "Connect over SSH (⇧⌘S)" "virtual-machine" AHost "connect"
            ]
        , send =
            [ Html.node "cds-icon-button"
                ([ attribute "kind" "primary", attribute "size" "sm", attribute "align" "bottom-right", attribute "id" "start-open", Html.Events.onClick (Ran SameTab) ]
                    ++ (case activeItem model of
                            Just _ ->
                                []

                            Nothing ->
                                [ attribute "disabled" "" ]
                       )
                )
                [ Widget.icon "arrow--right" [ attribute "slot" "icon" ], Html.span [ attribute "slot" "tooltip-content" ] [ Html.text "Open (Enter)" ] ]
            ]
        , completions =
            { groups = grouped
            , active = Maybe.map (\_ -> model.active) (activeItem model)
            , showing =
                case ( model.asking, String.isEmpty (String.trim model.query) ) of
                    ( Anything, True ) ->
                        Prompt.OnFocus

                    _ ->
                        Prompt.Steadily
            }
        , after =
            List.map (\text -> Html.p [ class "sp-hint cds--type-label-01" ] [ Html.text text ]) (more ++ hint ++ nothing)
                ++ status
                ++ (case model.here of
                        Loaded here ->
                            [ Html.footer [ class "sp-foot cds--type-label-01" ]
                                (Maybe.withDefault [] (Maybe.map (\version -> [ Html.span [ class "sp-foot-version" ] [ Html.text ("TeaIDE " ++ version) ] ]) here.version)
                                    ++ (case here.missing of
                                            [] ->
                                                []

                                            missing ->
                                                [ Html.span [ class "sp-foot-missing" ]
                                                    [ Html.text ("Not found on this machine: " ++ String.join ", " (List.map (\gap -> gap.tool ++ " (" ++ gap.for ++ ")") missing)) ]
                                                ]
                                       )
                                )
                            ]

                        _ ->
                            []
                   )
        , state = [ Widget.icon "branch" [ class "sp-state-icon" ], Html.span [ class "sp-state-text" ] [ Html.text "Agents work on a branch; you review the diff" ] ]
        , keys = [ ( [ "⌘", "O" ], "Open a folder" ), ( [ "⌘", "K" ], "Commands" ) ]
        }


projects : Model -> Html Msg
projects model =
    let
        ago activity =
            case activity of
                Never ->
                    "not opened yet"

                Last time ->
                    let
                        seconds =
                            max 0 (round (model.now - time))

                        count unit amount =
                            String.fromInt amount
                                ++ " "
                                ++ unit
                                ++ (if amount == 1 then
                                        ""

                                    else
                                        "s"
                                   )
                                ++ " ago"
                    in
                    if seconds < 60 then
                        "just now"

                    else if seconds < 3600 then
                        String.fromInt (seconds // 60) ++ " min ago"

                    else if seconds < 86400 then
                        String.fromInt (seconds // 3600) ++ " h ago"

                    else if seconds < 172800 then
                        "yesterday"

                    else if seconds < 1209600 then
                        count "day" (seconds // 86400)

                    else if seconds < 5184000 then
                        count "week" (seconds // 604800)

                    else
                        count "month" (seconds // 2592000)

        summary waiting =
            let
                named kind one many =
                    case List.length (List.filter (\( found, _ ) -> found == kind) waiting) of
                        0 ->
                            []

                        1 ->
                            [ "1 " ++ one ]

                        count ->
                            [ String.fromInt count ++ " " ++ many ]
            in
            String.join " · "
                (named Question "question" "questions"
                    ++ named Diff "change to review" "changes to review"
                    ++ named Consent "call to allow" "calls to allow"
                    ++ named Conflict "conflict" "conflicts"
                )

        row project =
            let
                ( title, detail ) =
                    rowLabel model (OpenRecent project)

                sub =
                    detailText detail
            in
            ( "recent:" ++ project.path
            , Html.button
                [ class "hm-row"
                , attribute "type" "button"
                , attribute "data-key" ("recent:" ++ project.path)
                , Html.Events.on "click" (Decode.map (\chorded -> Picked (OpenRecent project) (tabOf chorded)) held)
                ]
                [ Widget.icon "folder" [ class "hm-icon" ]
                , Html.span [ class "hm-main" ]
                    [ Html.span [ class "hm-name cds--type-body-compact-01" ] [ Html.text title ]
                    , case project.waiting of
                        [] ->
                            Html.span [ class "hm-sub cds--type-code-01" ] [ Html.text sub ]

                        ( _, first ) :: _ ->
                            Html.span [ class "hm-sub hm-sub--waiting cds--type-label-01" ]
                                [ Widget.icon "task" [ class "hm-icon" ]
                                , Html.span [ class "hm-waits" ] [ Html.text (summary project.waiting) ]
                                , Html.span [ class "hm-said" ] [ Html.text first ]
                                ]
                    ]
                , Html.span [ class "hm-facts cds--type-label-01" ]
                    [ if project.running > 0 then
                        Html.span [ class "hm-fact hm-fact--running" ] [ Widget.icon "in-progress" [ class "hm-icon hm-icon--running" ], Html.span [] [ Html.text (String.fromInt project.running ++ " running") ] ]

                      else
                        Html.span [ class "hm-fact" ] []
                    , Html.span [ class "hm-fact hm-branch cds--type-code-01" ]
                        [ Html.text
                            (case project.branch of
                                OnBranch name ->
                                    name

                                Detached commit ->
                                    commit

                                Unborn name ->
                                    name ++ ", no commit"

                                NoRepository ->
                                    "no git yet"
                            )
                        ]
                    , Html.span [ class "hm-fact hm-when" ] [ Html.text (ago project.activity) ]
                    ]
                ]
            )

        heading =
            Html.h2 [ class "hm-group-label cds--type-label-01" ] [ Html.text "Recent projects" ]
    in
    Html.section [ class "hm-projects", attribute "aria-label" "Recent projects" ]
        (case model.projects of
            Loading ->
                [ heading
                , Html.div [ class "hm-rows", attribute "aria-busy" "true" ] (List.map (\_ -> Html.div [ class "hm-row hm-row--skeleton" ] [ Html.span [ class "cds--skeleton__text" ] [] ]) [ 1, 2, 3 ])
                ]

            Broken reason ->
                [ heading, Html.p [ class "hm-none cds--type-body-compact-01" ] [ Html.text ("The projects did not load: " ++ reason) ] ]

            Loaded [] ->
                [ Html.div [ class "hm-first" ]
                    [ Html.h2 [ class "hm-first-title cds--type-heading-compact-01" ] [ Html.text "No projects yet" ]
                    , Html.p [ class "hm-first-body cds--type-body-01" ] [ Html.text "Open a folder with code, clone a repository, or connect to another machine over SSH." ]
                    ]
                , Html.ul [ class "hm-how-list", attribute "aria-label" "How a project works here" ]
                    (List.map
                        (\( glyph, title, detail ) ->
                            Html.li [ class "hm-side-row hm-how-row" ]
                                [ Widget.icon glyph [ class "hm-icon" ]
                                , Html.span [ class "hm-main" ]
                                    [ Html.span [ class "hm-name cds--type-body-compact-01" ] [ Html.text title ]
                                    , Html.span [ class "hm-sub hm-sub--wrap cds--type-label-01" ] [ Html.text detail ]
                                    ]
                                ]
                        )
                        [ ( "bot", "You give a goal", "Agents plan it and work on it in branches of their own, never in your checkout." )
                        , ( "chat", "They ask when the choice is yours", "Questions and calls to outside services wait for your answer." )
                        , ( "compare", "You review what changed", "Each change comes back as a diff with what was checked. Accept it, or return it with a note." )
                        ]
                    )
                ]

            Loaded found ->
                [ heading, Html.Keyed.node "div" [ class "hm-rows" ] (List.map row found) ]
        )


setup : Model -> Html Msg
setup model =
    let
        recents =
            case model.projects of
                Loaded found ->
                    found

                Loading ->
                    []

                Broken _ ->
                    []

        modelSection =
            let
                focused =
                    case activeItem model of
                        Just (OpenRecent project) ->
                            Just project

                        _ ->
                            List.head recents

                ( title, detail ) =
                    Maybe.withDefault ( "Chosen per project", "Each project names the model its agents use; you set it up once you open one." )
                        (Maybe.map
                            (\project ->
                                ( ModelSetup.name project.model
                                , ModelSetup.detail project.model
                                    ++ Maybe.withDefault "" (Maybe.map (\_ -> " Open the project to set it up.") (ModelSetup.blocker project.model))
                                )
                            )
                            focused
                        )
            in
            Html.section [ class "hm-side", attribute "aria-label" "Model" ]
                [ Html.h2 [ class "hm-side-label cds--type-label-01" ] [ Html.text (Maybe.withDefault "Model" (Maybe.map (\project -> "Model · " ++ project.name) focused)) ]
                , Html.div [ class "hm-side-row" ]
                    [ Widget.icon "machine-learning-model" [ class "hm-icon" ]
                    , Html.span [ class "hm-main" ]
                        [ Html.span [ class "hm-name cds--type-body-compact-01" ] [ Html.text title ]
                        , Html.span [ class "hm-sub hm-sub--wrap cds--type-label-01" ] [ Html.text detail ]
                        ]
                    ]
                ]

        startSection =
            let
                action kind label glyph asking key named =
                    Html.node "cds-button"
                        [ attribute "kind" kind
                        , attribute "size" "md"
                        , attribute "data-start" named
                        , Html.Events.onClick (Asked asking)
                        ]
                        [ Html.text label, Widget.icon glyph [ attribute "slot" "icon" ] ]
            in
            Html.section [ class "hm-side hm-start", attribute "aria-label" "Start" ]
                [ Html.h2 [ class "hm-side-label cds--type-label-01" ] [ Html.text "Start" ]
                , action "primary" "Open a folder" "folder--open" AFolder "⌘O" "folder"
                , action "tertiary" "Clone a repository" "download" ARepository "⇧⌘G" "clone"
                , action "tertiary" "Connect over SSH" "virtual-machine" AHost "⇧⌘S" "connect"
                ]

        machines =
            Html.section [ class "hm-side", attribute "aria-label" "Machines" ]
                (Html.h2 [ class "hm-side-label cds--type-label-01" ] [ Html.text "Machines" ]
                    :: Html.div [ class "hm-side-row" ]
                        [ Widget.icon "laptop" [ class "hm-icon" ]
                        , Html.span [ class "hm-main" ]
                            [ Html.span [ class "hm-name cds--type-body-compact-01" ]
                                [ Html.text
                                    (case model.here of
                                        Loaded here ->
                                            here.machine

                                        _ ->
                                            "This machine"
                                    )
                                ]
                            , Html.span [ class "hm-sub cds--type-label-01" ]
                                [ Html.text
                                    (case List.length recents of
                                        0 ->
                                            "No project yet"

                                        1 ->
                                            "1 project"

                                        count ->
                                            String.fromInt count ++ " projects"
                                    )
                                ]
                            ]
                        ]
                    :: List.map
                        (\host ->
                            Html.button [ class "hm-side-row hm-side-button", attribute "type" "button", Html.Events.onClick (Visited host) ]
                                [ Widget.icon "virtual-machine" [ class "hm-icon" ]
                                , Html.span [ class "hm-main" ]
                                    [ Html.span [ class "hm-name cds--type-body-compact-01" ] [ Html.text host.name ]
                                    , Html.span [ class "hm-sub cds--type-label-01" ] [ Html.text host.state ]
                                    ]
                                ]
                        )
                        (List.filter (\host -> host.id /= "local") model.hosts)
                )
    in
    Html.div [ class "hm-setup" ] [ startSection, modelSection, machines ]
