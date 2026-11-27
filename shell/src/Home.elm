module Home exposing (Model, Msg, Order(..), Refusal, answered, empty, keys, opened, refresh, update, view)

{-| The launcher, shown when TeaIDE runs with no project: one field, the recent projects, the ways to start, the model.
-}

import Dict exposing (Dict)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property)
import Html.Events
import Html.Keyed
import Json.Decode as Decode
import Json.Encode as Encode
import ModelSetup
import Protocol exposing (Command(..))
import Widget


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
    { machine : String, home : String, startedIn : Maybe String }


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


type alias Model =
    { here : Load Here
    , projects : Load (List Project)
    , now : Float
    , hosts : List Host
    , query : String
    , asking : Asking
    , active : Int
    , folders : Dict String (Load (List Folder))
    , remote : Maybe ( Host, Load (List Remote) )
    , busy : Busy
    , problem : Maybe Problem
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
    , folders = Dict.empty
    , remote = Nothing
    , busy = Idle
    , problem = Nothing
    }


call : String -> String -> List ( String, Encode.Value ) -> Order
call key tool fields =
    Call (ToolCall { call = "home:" ++ key, integration = "node", tool = tool, arguments = Encode.object fields })


opened : List Order
opened =
    [ call "here" "here" [], call "recent" "recent" [], call "hosts" "hosts" [], FocusField ]


refresh : List Order
refresh =
    [ call "recent" "recent" [], call "hosts" "hosts" [] ]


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
                    ( "k", ( True, False, False ) ) ->
                        Decode.succeed Focus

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
    let
        trimmed =
            String.trim text
    in
    if List.any (\prefix -> String.startsWith prefix trimmed) [ "https://", "http://", "ssh://", "git@", "file://" ] || String.endsWith ".git" trimmed then
        ARepository

    else if List.any (\prefix -> String.startsWith prefix trimmed) [ "/", "~", "./", "../" ] then
        AFolder

    else if String.contains "@" trimmed && not (String.contains " " trimmed) then
        AHost

    else
        Anything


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
                            query
                        )

                start =
                    String.toLower (leaf path)

                completions =
                    case Dict.get (folderOf path) model.folders of
                        Just (Loaded folders) ->
                            List.filter (\folder -> String.startsWith start (String.toLower folder.name)) folders

                        _ ->
                            []

                exact =
                    if String.endsWith "/" path && String.length path > 1 then
                        [ OpenFolder (String.dropRight 1 path) ]

                    else
                        []
            in
            [ ( "Folders", exact ++ List.map (\folder -> OpenFolder folder.path) (List.take 40 completions) ) ]

        matching project =
            String.contains lower (String.toLower project.name) || String.contains lower (String.toLower (shown model project.path))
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
                    [ ( "Clone", [ CloneFrom query (cloneInto query) ] ) ]

            ( Anything, ARepository ) ->
                [ ( "Clone", [ CloneFrom query (cloneInto query) ] ) ]

            ( AHost, _ ) ->
                if String.isEmpty query then
                    ( "Hosts", List.map OnHost remoteHosts ) :: remoteGroup

                else
                    ( "Connect", [ ConnectTo query KnownHosts ] ) :: remoteGroup

            ( Anything, AHost ) ->
                [ ( "Connect", [ ConnectTo query KnownHosts ] ) ]

            ( Anything, Anything ) ->
                if String.isEmpty query then
                    Maybe.withDefault [] (Maybe.map List.singleton startedIn) ++ [ ( "Recent", List.map OpenRecent recents ) ] ++ remoteGroup

                else
                    [ ( "Recent", List.map OpenRecent (List.filter matching recents) )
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
        )


items : Model -> List Item
items model =
    List.concatMap Tuple.second (groups model)


activeItem : Model -> Maybe Item
activeItem model =
    List.head (List.drop model.active (items model))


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
                        typed
                    )
                )

        asksFolder =
            case ( model.asking, looksLike typed ) of
                ( AFolder, _ ) ->
                    Just dir

                ( Anything, AFolder ) ->
                    Just dir

                _ ->
                    Nothing
    in
    case ( asksFolder, Dict.get dir model.folders, home model ) of
        ( Just _, Nothing, "" ) ->
            ( model, [] )

        ( Just wanted, Nothing, _ ) ->
            ( { model | folders = Dict.insert wanted Loading model.folders }, [ call ("folders:" ++ wanted) "folders" [ ( "path", Encode.string wanted ) ] ] )

        _ ->
            ( model, [] )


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
        Typed text ->
            foldersFor { model | query = text, active = 0, problem = Nothing }

        Moved by ->
            case List.length (items model) of
                0 ->
                    ( model, [] )

                count ->
                    ( { model | active = modBy count (model.active + by) }, [] )

        Ran tab ->
            Maybe.withDefault ( model, [] ) (Maybe.map (\item -> run tab item model) (activeItem model))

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
                ( { model | asking = Anything, remote = Nothing, active = 0, problem = Nothing }, [ SetField "", FocusField ] )

            else
                ( { model | query = "", active = 0, problem = Nothing }, [ SetField "", FocusField ] )

        Visited host ->
            run SameTab (OnHost host) model

        Asked asking ->
            run SameTab (Begin asking) model

        Focus ->
            ( model, [ FocusField ] )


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
                    ( { model | busy = Idle }
                    , (case tab of
                        SameTab ->
                            Go url

                        NewTab ->
                            GoNewTab url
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
            ( { model | here = loaded (Decode.map3 Here (text "machine") (text "home") (Decode.maybe (Decode.field "started_in" Decode.string))) }, [] )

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


view : Model -> Html Msg
view model =
    let
        rowLabel item =
            case item of
                OpenRecent project ->
                    let
                        parent =
                            shown model (String.dropRight 1 (folderOf project.path))

                        parts =
                            String.split "/" parent
                    in
                    ( project.name
                    , if String.length parent > 40 && List.length parts > 3 then
                        "…/" ++ String.join "/" (List.drop (List.length parts - 3) parts)

                      else
                        parent
                    )

                OpenStartedIn path ->
                    ( "Open " ++ leaf path, shown model path )

                Begin asking ->
                    ( beginLabel asking, "" )

                OpenFolder path ->
                    ( leaf path, "" )

                CloneFrom url folder ->
                    ( "Clone " ++ url, "into " ++ shown model folder )

                ConnectTo target trust ->
                    case trust of
                        KnownHosts ->
                            ( "Connect to " ++ target, "over SSH, with your keys" )

                        AcceptNew ->
                            ( "Trust the host's key and connect", target )

                OnHost host ->
                    ( host.name, host.state )

                OpenRemote host remote ->
                    ( leaf remote.path, host.name ++ ":" ++ remote.path )

        placeholder =
            case model.asking of
                Anything ->
                    "Project, folder, git URL or user@host"

                AFolder ->
                    "A folder to open, such as ~/dev/project"

                ARepository ->
                    "The repository's URL, such as https://github.com/owner/name"

                AHost ->
                    "user@host, user@host:port or a host from ~/.ssh/config"

        hint =
            case model.asking of
                Anything ->
                    []

                AFolder ->
                    [ Html.p [ class "hm-hint cds--type-label-01" ] [ Html.text "Tab completes a folder, Enter opens it. A folder that is not a git repository yet can become one inside." ] ]

                ARepository ->
                    [ Html.p [ class "hm-hint cds--type-label-01" ] [ Html.text "Your own git and credentials clone it; it opens as a project when done." ] ]

                AHost ->
                    [ Html.p [ class "hm-hint cds--type-label-01" ] [ Html.text "Your ssh keys and config are used; TeaIDE installs itself on the host and its agents run there." ] ]

        held =
            Decode.map2 (||) (Decode.field "metaKey" Decode.bool) (Decode.field "ctrlKey" Decode.bool)

        tabOf found =
            if found then
                NewTab

            else
                SameTab

        field =
            Html.node "cds-search"
                [ id "home-query"
                , attribute "size" "lg"
                , attribute "label-text" "Open a project"
                , attribute "placeholder" placeholder
                , attribute "close-button-label-text" "Clear"
                , attribute "autocomplete" "off"
                , Html.Events.on "cds-search-input" (Decode.map Typed (Decode.at [ "detail", "value" ] Decode.string))
                , Html.Events.preventDefaultOn "keydown"
                    (Decode.map2 Tuple.pair (Decode.field "key" Decode.string) held
                        |> Decode.andThen
                            (\( key, chord ) ->
                                case key of
                                    "ArrowDown" ->
                                        Decode.succeed ( Moved 1, True )

                                    "ArrowUp" ->
                                        Decode.succeed ( Moved -1, True )

                                    "Enter" ->
                                        Decode.succeed ( Ran (tabOf chord), True )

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
                []

        chord list =
            List.map (\key -> Html.kbd [ class "wb-key cds--type-label-01" ] [ Html.text key ]) list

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

        two glyph title facts line =
            [ Widget.icon glyph [ class "hm-icon" ]
            , Html.span [ class "hm-main" ]
                [ Html.span [ class "hm-name cds--type-body-compact-01" ] [ Html.text title ]
                , case line of
                    Path "" ->
                        Html.text ""

                    Path text ->
                        Html.span [ class "hm-sub cds--type-label-01", attribute "title" text ] [ Html.text text ]

                    Waiting counted text ->
                        Html.span [ class "hm-sub hm-sub--waiting cds--type-label-01" ]
                            [ Widget.icon "task" [ class "hm-icon" ]
                            , Html.span [ class "hm-waits" ] [ Html.text counted ]
                            , Html.span [ class "hm-said" ] [ Html.text text ]
                            ]
                ]
            , Html.span [ class "hm-facts cds--type-label-01" ] facts
            ]

        rowBody item =
            let
                ( title, sub ) =
                    rowLabel item
            in
            case item of
                OpenRecent project ->
                    ( "recent:" ++ project.path
                    , two "folder"
                        title
                        [ if project.running > 0 then
                            Html.span [ class "hm-fact hm-fact--running", attribute "title" (String.fromInt project.running ++ " agents running") ] [ Widget.icon "in-progress" [ class "hm-icon hm-icon--running" ], Html.span [] [ Html.text (String.fromInt project.running ++ " running") ] ]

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
                                        "no repository"
                                )
                            ]
                        , Html.span [ class "hm-fact hm-when" ] [ Html.text (ago project.activity) ]
                        ]
                        (case project.waiting of
                            [] ->
                                Path sub

                            ( _, first ) :: _ ->
                                Waiting (summary project.waiting) first
                        )
                    )

                OpenStartedIn path ->
                    ( "here:" ++ path, two "folder--open" title [ Html.span [ class "hm-fact" ] [ Html.text "where teaide started" ] ] (Path sub) )

                Begin asking ->
                    ( "begin:" ++ title
                    , [ Widget.icon
                            (case asking of
                                AFolder ->
                                    "folder--open"

                                ARepository ->
                                    "download"

                                AHost ->
                                    "virtual-machine"

                                Anything ->
                                    "search"
                            )
                            [ class "hm-icon" ]
                      , Html.span [ class "hm-main" ] [ Html.span [ class "hm-name cds--type-body-compact-01" ] [ Html.text title ] ]
                      , Html.span [ class "hm-chord" ]
                            (chord
                                (case asking of
                                    AFolder ->
                                        [ "⌘", "O" ]

                                    ARepository ->
                                        [ "⇧", "⌘", "G" ]

                                    AHost ->
                                        [ "⇧", "⌘", "S" ]

                                    Anything ->
                                        []
                                )
                            )
                      ]
                    )

                OpenFolder path ->
                    ( "folder:" ++ path
                    , two "folder"
                        title
                        [ Html.span [ class "hm-fact" ]
                            [ Html.text
                                (case List.head (List.filter (\folder -> folder.path == path) (List.concatMap loadedFolders (Dict.values model.folders))) of
                                    Just folder ->
                                        case folder.kind of
                                            TeaideProject ->
                                                "TeaIDE project"

                                            Repository ->
                                                "git repository"

                                            PlainFolder ->
                                                ""

                                    Nothing ->
                                        "this folder"
                                )
                            ]
                        ]
                        (Path sub)
                    )

                CloneFrom url _ ->
                    ( "clone:" ++ url, two "download" title [] (Path sub) )

                ConnectTo target _ ->
                    ( "connect:" ++ target, two "virtual-machine" title [] (Path sub) )

                OnHost host ->
                    ( "host:" ++ host.id, two "virtual-machine" title [] (Path sub) )

                OpenRemote host remote ->
                    ( "remote:" ++ host.id ++ ":" ++ remote.id, two "folder" title [] (Path sub) )

        loadedFolders load =
            case load of
                Loaded folders ->
                    folders

                Loading ->
                    []

                Broken _ ->
                    []

        row index item =
            let
                ( key, body ) =
                    rowBody item

                selected =
                    if index == model.active then
                        "true"

                    else
                        "false"
            in
            ( key
            , Html.div
                [ class
                    (if index == model.active then
                        "hm-row hm-row--active"

                     else
                        "hm-row"
                    )
                , id ("home-item-" ++ String.fromInt index)
                , attribute "role" "option"
                , attribute "aria-selected" selected
                , attribute "data-key" key
                , Html.Events.on "click" (Decode.map (\chosen -> Chose index (tabOf chosen)) held)
                ]
                body
            )

        all =
            groups model

        ( _, sections ) =
            List.foldl
                (\( title, entries ) ( offset, built ) ->
                    ( offset + List.length entries
                    , built
                        ++ [ Html.section [ class "hm-group", attribute "role" "group", attribute "aria-label" title ]
                                [ Html.h2 [ class "hm-group-label cds--type-label-01" ] [ Html.text title ]
                                , Html.Keyed.node "div" [ class "hm-rows" ] (List.indexedMap (\at item -> row (offset + at) item) entries)
                                ]
                           ]
                    )
                )
                ( 0, [] )
                all

        loading =
            case ( model.projects, model.asking, String.isEmpty model.query ) of
                ( Loading, Anything, True ) ->
                    [ Html.section [ class "hm-group", attribute "aria-label" "Recent", attribute "aria-busy" "true" ]
                        [ Html.h2 [ class "hm-group-label cds--type-label-01" ] [ Html.text "Recent" ]
                        , Html.div [ class "hm-rows" ] (List.map (\_ -> Html.div [ class "hm-row hm-row--skeleton" ] [ Html.span [ class "cds--skeleton__text" ] [] ]) [ 1, 2, 3 ])
                        ]
                    ]

                _ ->
                    []

        nothing =
            case ( all, model.asking, String.isEmpty (String.trim model.query) ) of
                ( [], ARepository, True ) ->
                    []

                ( [], AHost, True ) ->
                    [ Html.p [ class "hm-none cds--type-body-compact-01" ] [ Html.text "No host yet. Type one to connect." ] ]

                ( [], _, False ) ->
                    [ Html.p [ class "hm-none cds--type-body-compact-01" ] [ Html.text "Nothing matches. A path, a repository URL or user@host opens, clones or connects instead." ] ]

                _ ->
                    []

        status =
            case ( model.busy, model.problem ) of
                ( Working text, _ ) ->
                    [ Html.div [ class "hm-status", attribute "role" "status" ] [ Html.node "cds-inline-loading" [ attribute "status" "active" ] [ Html.text text ] ] ]

                ( Idle, Just problem ) ->
                    [ Html.node "cds-inline-notification"
                        [ class "hm-problem"
                        , attribute "kind" "error"
                        , attribute "low-contrast" ""
                        , attribute "hide-close-button" ""
                        , attribute "title" problem.text
                        ]
                        (Maybe.withDefault []
                            (Maybe.map
                                (\item ->
                                    [ Html.node "cds-button"
                                        [ attribute "slot" "action", attribute "kind" "ghost", attribute "size" "sm", Html.Events.onClick Retried ]
                                        [ Html.text (Tuple.first (rowLabel item)) ]
                                    ]
                                )
                                problem.retry
                            )
                        )
                    ]

                ( Idle, Nothing ) ->
                    []

        recents =
            case model.projects of
                Loaded projects ->
                    projects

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
                        , attribute "title" (label ++ " (" ++ key ++ ")")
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

        firstEver =
            case ( model.projects, model.asking, String.isEmpty model.query ) of
                ( Loaded [], Anything, True ) ->
                    [ Html.div [ class "hm-first" ]
                        [ Html.h1 [ class "hm-first-title cds--type-heading-03" ] [ Html.text "No projects yet" ]
                        , Html.p [ class "hm-first-body cds--type-body-01" ]
                            [ Html.text "Open a folder with code, clone a repository, or connect to another machine over SSH." ]
                        ]
                    , Html.section [ class "hm-group hm-how", attribute "aria-label" "How a project works here" ]
                        [ Html.h2 [ class "hm-group-label cds--type-label-01" ] [ Html.text "How a project works here" ]
                        , Html.ul [ class "hm-how-list" ]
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
                    ]

                _ ->
                    []

        legend key text =
            Html.span [ class "hm-key" ] (chord key ++ [ Html.text text ])
    in
    Html.div [ class "hm", id "home" ]
        [ Html.header [ class "hm-top" ] [ Html.span [ class "hm-brand cds--type-heading-compact-01" ] [ Html.text "TeaIDE" ] ]
        , Html.div [ class "hm-frame" ]
            [ Html.div [ class "hm-body" ]
                [ Html.main_ [ class "hm-column", attribute "aria-label" "Open a project" ]
                    ([ Html.div [ class "hm-field" ] [ field ] ]
                        ++ hint
                        ++ status
                        ++ firstEver
                        ++ [ Html.div [ class "hm-list", attribute "role" "listbox", attribute "aria-label" "Projects and actions" ] (loading ++ sections ++ nothing)
                   , Html.p [ class "hm-announce", attribute "aria-live" "polite" ]
                        [ Html.text
                            (Maybe.withDefault ""
                                (Maybe.map (\item -> String.join ", " (List.filter (not << String.isEmpty) [ Tuple.first (rowLabel item), Tuple.second (rowLabel item) ]) ++ ", " ++ String.fromInt (model.active + 1) ++ " of " ++ String.fromInt (List.length (items model)))
                                    (activeItem model)
                                )
                            )
                        ]
                   ]
                        ++ (case items model of
                                [] ->
                                    []

                                _ ->
                                    [ Html.footer [ class "hm-keys cds--type-label-01" ]
                                        [ legend [ "↑", "↓" ] "choose"
                                        , legend [ "↵" ] "open"
                                        , legend [ "⌘", "↵" ] "in a new tab"
                                        , legend [ "esc" ] "clear"
                                        ]
                                    ]
                           )
                    )
                , Html.aside [ class "hm-aside" ] [ startSection, modelSection, machines ]
                ]
            ]
        ]
