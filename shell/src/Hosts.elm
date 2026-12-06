module Hosts exposing (Model, Msg, Order(..), Showing(..), answered, empty, located, opened, refreshed, shown, skeleton, update, view)

import Dict exposing (Dict)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property, style)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol exposing (Command(..))
import Skeleton
import Widget


type Load a
    = Loading
    | Loaded a
    | Broken String


type alias Host =
    { id : String, name : String, state : String, problem : Maybe String }


type alias Project =
    { id : String, path : String, state : String, url : Maybe String }


type alias Change =
    { status : String, path : String }


type alias Agent =
    { id : String, task : String, state : String }


type alias Thread =
    { id : String, title : String }


type Role
    = Checkout
    | OfGoal { goal : String, text : String, ended : String, agents : List Agent }
    | OfAgent { goal : String, agent : Agent }
    | Elsewhere


type alias Worktree =
    { path : String, relative : String, branch : String, role : Role, changes : List Change, threads : Maybe (List Thread) }


type Selection
    = Nowhere
    | OnHost String
    | OnProject String String
    | OnWorktree String String String


type Trust
    = KnownHosts
    | AcceptNew


{-| What agents may do in a machine's folder: read it, or write it too, through the person's review.
-}
type Access
    = ReadsOnly
    | WritesReviewed


{-| A machine connected from this project's core (`machines.list`): where it stands, its folder and its mount.
-}
type alias Machine =
    { called : String, host : String, standing : Standing, mount : Maybe String, path : String, access : Access }


{-| How a machine's link stands, with why when it is down or never came up.
-}
type Standing
    = Joining
    | Joined
    | Dropped String
    | Refused String Remedy


{-| What the card may offer for a refused connection: only an unknown host key is trusted, and only on purpose.
-}
type Remedy
    = TrustNewKey
    | NoRemedy


{-| A place the person's own ssh knows (`machines.known`): an called, how it reads, and the host it jumps through.
-}
type alias Place =
    { called : String, label : String, jump : Maybe String }


{-| What the Projects view is opened on: the form that connects a machine, or one machine's card.
-}
type Showing
    = ConnectForm
    | MachineCard String


type alias Model =
    { here : Maybe { project : String, path : String, name : String }
    , hosts : Load (List Host)
    , projects : Dict String (Load (List Project))
    , worktrees : Dict String (Load (List Worktree))
    , selected : Selection
    , target : String
    , path : String
    , jump : String
    , trust : Trust
    , access : Access
    , machines : List Machine
    , known : List Place
    , notice : Maybe String
    , terminals : Dict String String
    }


type Msg
    = Refresh
    | Pick Selection
    | Typed String
    | TypedPath String
    | TypedJump String
    | Chose Place
    | Trusted Trust
    | Granted Access
    | Connect
    | Disconnect String
    | Unmount String
    | TrustNew Machine
    | OpenProject String String
    | OpenTerminal String
    | Edit String
    | ShowThread String String String


type Order
    = Navigate String
    | OpenInCode String
    | OpenThread String


empty : Model
empty =
    { here = Nothing
    , hosts = Loading
    , projects = Dict.empty
    , worktrees = Dict.empty
    , selected = Nowhere
    , target = ""
    , path = ""
    , jump = ""
    , trust = KnownHosts
    , access = ReadsOnly
    , machines = []
    , known = []
    , notice = Nothing
    , terminals = Dict.empty
    }


call : String -> String -> List ( String, Encode.Value ) -> Command
call key tool fields =
    ToolCall { call = "hosts:" ++ key, integration = "node", tool = tool, arguments = Encode.object fields }


on : String -> List ( String, Encode.Value )
on host =
    if host == "local" then
        []

    else
        [ ( "host", Encode.string host ) ]


worktreesOf : String -> String -> Command
worktreesOf host project =
    call ("worktrees:" ++ host ++ ":" ++ project) "worktrees" (( "project", Encode.string project ) :: on host)


machinesCall : String -> String -> String -> List ( String, Encode.Value ) -> Command
machinesCall integration key tool fields =
    ToolCall { call = "hosts:" ++ key, integration = integration, tool = tool, arguments = Encode.object fields }


opened : Model -> ( Model, List Command )
opened model =
    ( model, located ++ [ call "hosts" "hosts" [], machinesCall "machines" "machines" "list" [], machinesCall "machines" "known" "known" [] ] )


located : List Command
located =
    [ call "here" "here" [] ]


refreshed : List Command
refreshed =
    [ call "hosts" "hosts" [], machinesCall "machines" "machines" "list" [] ]


shown : Showing -> Model -> ( Model, List Command )
shown showing model =
    let
        ( fresh, commands ) =
            opened model
    in
    case showing of
        ConnectForm ->
            ( { fresh | selected = Nowhere, notice = Just "Pick a place your ssh knows, or type a host." }, commands )

        MachineCard called ->
            ( { fresh | selected = OnHost called, notice = Nothing }, commands ++ [ call ("projects:" ++ called) "projects" (on called) ] )


connecting : String -> Trust -> Model -> Command
connecting host trust model =
    machinesCall "machine"
        "mconnect"
        "connect"
        ([ ( "host", Encode.string host )
         , ( "accept_new"
           , Encode.string
                (case trust of
                    AcceptNew ->
                        "yes"

                    KnownHosts ->
                        "no"
                )
           )
         , ( "access"
           , Encode.string
                (case model.access of
                    ReadsOnly ->
                        "reads"

                    WritesReviewed ->
                        "writes"
                )
           )
         ]
            ++ List.filterMap
                (\( key, value ) ->
                    if String.isEmpty (String.trim value) then
                        Nothing

                    else
                        Just ( key, Encode.string (String.trim value) )
                )
                [ ( "path", model.path ), ( "jump", model.jump ) ]
        )


update : Msg -> Model -> ( Model, List Command, Maybe Order )
update msg model =
    case msg of
        Refresh ->
            let
                ( fresh, commands ) =
                    opened model
            in
            ( fresh, commands, Nothing )

        Pick selection ->
            ( { model | selected = selection }
            , case selection of
                OnProject host project ->
                    [ worktreesOf host project ]

                OnWorktree host project _ ->
                    case Dict.get (host ++ "/" ++ project) model.worktrees of
                        Just (Loaded _) ->
                            []

                        _ ->
                            [ worktreesOf host project ]

                OnHost host ->
                    [ call ("projects:" ++ host) "projects" (on host) ]

                Nowhere ->
                    []
            , Nothing
            )

        Typed text ->
            ( { model | target = text }, [], Nothing )

        TypedPath text ->
            ( { model | path = text }, [], Nothing )

        TypedJump text ->
            ( { model | jump = text }, [], Nothing )

        Chose place ->
            ( { model | target = place.called, jump = Maybe.withDefault "" place.jump }, [], Nothing )

        Trusted trust ->
            ( { model | trust = trust }, [], Nothing )

        Granted access ->
            ( { model | access = access }, [], Nothing )

        Connect ->
            if String.isEmpty (String.trim model.target) then
                ( { model | notice = Just "Type a host: user@host, user@host:port or an called from your ssh config." }, [], Nothing )

            else
                ( { model | notice = Just ("Connecting to " ++ String.trim model.target ++ "…") }
                , [ connecting (String.trim model.target) model.trust model ]
                , Nothing
                )

        TrustNew machine ->
            ( { model | notice = Just ("Trusting " ++ machine.called ++ "'s new host key and connecting…"), target = machine.called, path = machine.path }
            , [ connecting machine.called AcceptNew { model | path = machine.path, access = machine.access } ]
            , Nothing
            )

        Unmount called ->
            ( { model | notice = Just ("Disconnecting " ++ called ++ "…") }, [ machinesCall "machine" ("mdisconnect:" ++ called) "disconnect" [ ( "machine", Encode.string called ) ] ], Nothing )

        Disconnect host ->
            ( { model | notice = Just ("Disconnecting " ++ host ++ "…") }, [ call ("disconnect:" ++ host) "disconnect" [ ( "host", Encode.string host ) ] ], Nothing )

        OpenProject host folder ->
            ( model, [ call ("open:" ++ host) "open" (( "folder", Encode.string folder ) :: on host) ], Nothing )

        OpenTerminal relative ->
            ( model
            , [ ToolCall
                    { call = "hosts:terminal:" ++ relative
                    , integration = "terminal"
                    , tool = "pty_open"
                    , arguments =
                        Encode.object
                            [ ( "cwd"
                              , Encode.string
                                    (if String.isEmpty relative then
                                        "."

                                     else
                                        relative
                                    )
                              )
                            ]
                    }
              ]
            , Nothing
            )

        Edit path ->
            ( model, [], Just (OpenInCode path) )

        ShowThread host project thread ->
            if host == "local" && Maybe.map .project model.here == Just project then
                ( model, [], Just (OpenThread thread) )

            else
                case Dict.get host model.projects of
                    Just (Loaded projects) ->
                        case List.head (List.filter (\known -> known.id == project) projects) of
                            Just found ->
                                ( { model | notice = Just "The thread opens in its own project's window." }, [ call ("open:" ++ host) "open" (( "folder", Encode.string found.path ) :: on host) ], Nothing )

                            Nothing ->
                                ( model, [], Nothing )

                    _ ->
                        ( model, [], Nothing )


field : String -> Decode.Decoder String
field key =
    Decode.oneOf [ Decode.field key Decode.string, Decode.succeed "" ]


hostDecoder : Decode.Decoder Host
hostDecoder =
    Decode.map4 Host
        (Decode.field "id" Decode.string)
        (Decode.oneOf [ Decode.field "name" Decode.string, Decode.field "id" Decode.string ])
        (field "state")
        (Decode.maybe (Decode.field "error" (Decode.oneOf [ Decode.field "code" Decode.string, Decode.map (Encode.encode 0) Decode.value ])))


machineDecoder : Decode.Decoder Machine
machineDecoder =
    let
        why =
            Decode.oneOf [ Decode.field "why" Decode.string, Decode.succeed "" ]

        standing state =
            case state of
                "connecting" ->
                    Decode.succeed Joining

                "connected" ->
                    Decode.succeed Joined

                "offline" ->
                    Decode.map Dropped why

                _ ->
                    Decode.map2 Refused
                        why
                        (Decode.map
                            (\code ->
                                if code == Just "host_key_unknown" then
                                    TrustNewKey

                                else
                                    NoRemedy
                            )
                            (Decode.maybe (Decode.at [ "failure", "code" ] Decode.string))
                        )
    in
    Decode.map6 Machine
        (field "alias")
        (field "host")
        (Decode.andThen standing (field "state"))
        (Decode.maybe (Decode.field "mount" Decode.string))
        (field "path")
        (Decode.map
            (\access ->
                if access == "writes" then
                    WritesReviewed

                else
                    ReadsOnly
            )
            (field "access")
        )


placeDecoder : Decode.Decoder Place
placeDecoder =
    Decode.map3 Place (field "alias") (field "label") (Decode.maybe (Decode.field "jump" Decode.string))


projectDecoder : Decode.Decoder Project
projectDecoder =
    Decode.map4 Project
        (Decode.field "id" Decode.string)
        (field "path")
        (field "state")
        (Decode.maybe (Decode.field "url" Decode.string))


agentDecoder : Decode.Decoder Agent
agentDecoder =
    Decode.map3 Agent (field "id") (field "task") (field "state")


worktreeDecoder : Decode.Decoder Worktree
worktreeDecoder =
    let
        role kind =
            case kind of
                "main" ->
                    Decode.succeed Checkout

                "goal" ->
                    Decode.map4 (\goal text ended agents -> OfGoal { goal = goal, text = text, ended = ended, agents = agents })
                        (Decode.oneOf [ Decode.at [ "goal", "id" ] Decode.string, Decode.succeed "" ])
                        (Decode.oneOf [ Decode.at [ "goal", "text" ] Decode.string, Decode.succeed "" ])
                        (Decode.oneOf [ Decode.at [ "goal", "ended" ] Decode.string, Decode.succeed "" ])
                        (Decode.oneOf [ Decode.field "agents" (Decode.list agentDecoder), Decode.succeed [] ])

                "agent" ->
                    Decode.map2 (\goal agent -> OfAgent { goal = goal, agent = agent })
                        (Decode.oneOf [ Decode.at [ "goal", "id" ] Decode.string, Decode.succeed "" ])
                        (Decode.oneOf [ Decode.field "agent" agentDecoder, Decode.succeed { id = "", task = "", state = "" } ])

                _ ->
                    Decode.succeed Elsewhere

        thread =
            Decode.map2 Thread
                (Decode.oneOf [ Decode.field "id" Decode.string, Decode.field "thread" Decode.string ])
                (Decode.oneOf [ Decode.field "title" Decode.string, Decode.field "text" Decode.string, Decode.field "id" Decode.string ])

        threads =
            Decode.oneOf [ Decode.field "threads" (Decode.nullable (Decode.list thread)), Decode.succeed Nothing ]
    in
    Decode.map6 Worktree
        (field "path")
        (field "relative")
        (field "branch")
        (Decode.field "kind" Decode.string |> Decode.andThen role)
        (Decode.oneOf [ Decode.field "changes" (Decode.list (Decode.map2 Change (field "status") (field "path"))), Decode.succeed [] ])
        threads


answered : String -> Result String Decode.Value -> Model -> ( Model, List Command, Maybe Order )
answered key outcome model =
    let
        parts =
            String.split ":" (String.dropLeft 6 key)

        problem text =
            ( { model | notice = Just text }, [], Nothing )

        decoded decoder found =
            case outcome of
                Ok value ->
                    case Decode.decodeValue decoder value of
                        Ok result ->
                            found result

                        Err error ->
                            problem (Decode.errorToString error)

                Err text ->
                    problem text
    in
    case parts of
        [ "here" ] ->
            decoded (Decode.map3 (\project path name -> { project = project, path = path, name = name }) (field "project") (field "path") (field "name"))
                (\here -> ( { model | here = Just here }, [], Nothing ))

        [ "hosts" ] ->
            case outcome of
                Ok value ->
                    case Decode.decodeValue (Decode.field "hosts" (Decode.list hostDecoder)) value of
                        Ok hosts ->
                            ( { model | hosts = Loaded hosts }
                            , List.filterMap
                                (\host ->
                                    if host.state == "connected" then
                                        Just (call ("projects:" ++ host.id) "projects" (on host.id))

                                    else
                                        Nothing
                                )
                                hosts
                            , Nothing
                            )

                        Err error ->
                            ( { model | hosts = Broken (Decode.errorToString error) }, [], Nothing )

                Err text ->
                    ( { model | hosts = Broken text }, [], Nothing )

        [ "projects", host ] ->
            ( { model
                | projects =
                    Dict.insert host
                        (case outcome of
                            Ok value ->
                                Result.withDefault (Broken "unreadable") (Result.map Loaded (Decode.decodeValue (Decode.field "projects" (Decode.list projectDecoder)) value))

                            Err text ->
                                Broken text
                        )
                        model.projects
              }
            , []
            , Nothing
            )

        [ "worktrees", host, project ] ->
            ( { model
                | worktrees =
                    Dict.insert (host ++ "/" ++ project)
                        (case outcome of
                            Ok value ->
                                case Decode.decodeValue (Decode.field "worktrees" (Decode.list worktreeDecoder)) value of
                                    Ok worktrees ->
                                        Loaded worktrees

                                    Err error ->
                                        Broken (Decode.errorToString error)

                            Err text ->
                                Broken text
                        )
                        model.worktrees
              }
            , []
            , Nothing
            )

        [ "connect" ] ->
            case outcome of
                Ok _ ->
                    ( { model | notice = Just ("Connected to " ++ String.trim model.target ++ "."), target = "" }, [ call "hosts" "hosts" [] ], Nothing )

                Err text ->
                    problem text

        [ "machines" ] ->
            decoded (Decode.field "machines" (Decode.list machineDecoder)) (\machines -> ( { model | machines = machines }, [], Nothing ))

        [ "known" ] ->
            decoded (Decode.field "known" (Decode.list placeDecoder)) (\known -> ( { model | known = known }, [], Nothing ))

        [ "mconnect" ] ->
            case outcome of
                Ok value ->
                    let
                        called =
                            Result.withDefault (String.trim model.target) (Decode.decodeValue (Decode.field "alias" Decode.string) value)
                    in
                    ( { model | notice = Nothing, target = "", path = "", jump = "", selected = OnHost called }, refreshed ++ [ call ("projects:" ++ called) "projects" (on called) ], Nothing )

                Err text ->
                    ( { model | notice = Just text }, refreshed, Nothing )

        [ "mdisconnect", called ] ->
            ( { model | notice = Just ("Disconnected " ++ called ++ ". Its daemon and agents keep running there."), selected = Nowhere }, refreshed, Nothing )

        [ "disconnect", host ] ->
            ( { model | notice = Just ("Disconnected " ++ host ++ ". Its daemon and agents keep running there.") }, [ call "hosts" "hosts" [] ], Nothing )

        [ "open", host ] ->
            decoded (Decode.at [ "project", "url" ] Decode.string)
                (\url -> ( { model | notice = Nothing }, [ call ("projects:" ++ host) "projects" (on host) ], Just (Navigate url) ))

        "terminal" :: rest ->
            decoded (Decode.field "id" Decode.string)
                (\session -> ( { model | terminals = Dict.insert (String.join ":" rest) session model.terminals }, [], Nothing ))

        _ ->
            ( model, [], Nothing )


view : Model -> Html Msg
view model =
    let
        picked selection pick attributes =
            Html.Events.stopPropagationOn "click" (Decode.succeed ( Pick selection, True ))
                :: (case pick of
                        Widget.Picked ->
                            attribute "selected" "" :: attributes

                        Widget.Unpicked ->
                            attributes
                   )

        selectedHost =
            case model.selected of
                OnHost host ->
                    Just host

                _ ->
                    Nothing

        stateOf word =
            case word of
                "running" ->
                    Widget.Done

                "connected" ->
                    Widget.Done

                "done" ->
                    Widget.Done

                "starting" ->
                    Widget.Running

                "connecting" ->
                    Widget.Running

                "reconnecting" ->
                    Widget.NeedsYou

                "needs-you" ->
                    Widget.NeedsYou

                "failed" ->
                    Widget.Failed

                "no_daemon" ->
                    Widget.Failed

                "" ->
                    Widget.Running

                _ ->
                    Widget.Stopped

        lastPart path =
            Maybe.withDefault path (List.head (List.reverse (List.filter (not << String.isEmpty) (String.split "/" path))))

        worktreeLabel worktree =
            case worktree.role of
                Checkout ->
                    "Main checkout · " ++ worktree.branch

                OfGoal goal ->
                    goal.goal ++ " · " ++ worktree.branch

                OfAgent agent ->
                    agent.agent.id ++ " · " ++ worktree.branch

                Elsewhere ->
                    lastPart worktree.path ++ " · " ++ worktree.branch

        worktreeNodes host project =
            let
                selectedPath =
                    case model.selected of
                        OnWorktree at owner path ->
                            if at == host && owner == project.id then
                                Just path

                            else
                                Nothing

                        _ ->
                            Nothing
            in
            case Dict.get (host ++ "/" ++ project.id) model.worktrees of
                Just (Loaded worktrees) ->
                    List.map
                        (\worktree ->
                            Html.node "cds-tree-node"
                                (picked (OnWorktree host project.id worktree.path)
                                    (if selectedPath == Just worktree.path then
                                        Widget.Picked

                                     else
                                        Widget.Unpicked
                                    )
                                    [ attribute "label" (worktreeLabel worktree), attribute "data-kind" "worktree", attribute "data-path" worktree.relative ]
                                )
                                (List.map
                                    (\thread ->
                                        Html.node "cds-tree-node"
                                            [ attribute "label" ("Thread · " ++ thread.title)
                                            , attribute "data-kind" "thread"
                                            , attribute "data-thread" thread.id
                                            , Html.Events.stopPropagationOn "click" (Decode.succeed ( ShowThread host project.id thread.id, True ))
                                            ]
                                            []
                                    )
                                    (Maybe.withDefault [] worktree.threads)
                                    ++ (case worktree.role of
                                            OfGoal goal ->
                                                List.map (\agent -> Html.node "cds-tree-node" [ attribute "label" (agent.id ++ " · " ++ agent.task), attribute "data-kind" "agent" ] []) goal.agents

                                            _ ->
                                                []
                                       )
                                )
                        )
                        worktrees

                Just Loading ->
                    [ Html.node "cds-tree-node" [ attribute "label" "Reading worktrees…", attribute "disabled" "" ] [] ]

                Just (Broken text) ->
                    [ Html.node "cds-tree-node" [ attribute "label" ("Worktrees unavailable: " ++ text), attribute "disabled" "" ] [] ]

                Nothing ->
                    [ Html.node "cds-tree-node" [ attribute "label" "Select the project to list its worktrees", attribute "disabled" "" ] [] ]

        projectNodes host =
            let
                selectedProject =
                    case model.selected of
                        OnProject at project ->
                            if at == host then
                                Just project

                            else
                                Nothing

                        _ ->
                            Nothing
            in
            case Dict.get host model.projects of
                Just (Loaded []) ->
                    [ Html.node "cds-tree-node" [ attribute "label" "No projects open", attribute "disabled" "" ] [] ]

                Just (Loaded projects) ->
                    List.map
                        (\project ->
                            Html.node "cds-tree-node"
                                (picked (OnProject host project.id)
                                    (if selectedProject == Just project.id then
                                        Widget.Picked

                                     else
                                        Widget.Unpicked
                                    )
                                    ([ attribute "label" (lastPart project.path ++ " · " ++ project.id), attribute "data-kind" "project", attribute "data-project" project.id ]
                                        ++ (if Dict.member (host ++ "/" ++ project.id) model.worktrees then
                                                [ attribute "is-expanded" "" ]

                                            else
                                                []
                                           )
                                    )
                                )
                                (worktreeNodes host project)
                        )
                        projects

                Just (Broken text) ->
                    [ Html.node "cds-tree-node" [ attribute "label" ("Projects unavailable: " ++ text), attribute "disabled" "" ] [] ]

                _ ->
                    [ Html.node "cds-tree-node" [ attribute "label" "Reading projects…", attribute "disabled" "" ] [] ]

        tree =
            case model.hosts of
                Loaded hosts ->
                    Html.node "cds-tree-view"
                        [ attribute "label" "Hosts, projects and worktrees", attribute "hide-label" "", attribute "size" "sm", id "hosts-tree" ]
                        (List.map
                            (\host ->
                                Html.node "cds-tree-node"
                                    (picked (OnHost host.id)
                                        (if selectedHost == Just host.id then
                                            Widget.Picked

                                         else
                                            Widget.Unpicked
                                        )
                                        [ attribute "label" (host.name ++ " · " ++ host.state), attribute "is-expanded" "", attribute "data-kind" "host", attribute "data-host" host.id ])
                                    (projectNodes host.id)
                            )
                            hosts
                        )

                Loading ->
                    Html.node "cds-inline-loading" [ attribute "status" "active" ] [ Html.text "Reading hosts…" ]

                Broken text ->
                    Html.p [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text text ]

        button kind label identity msg =
            Html.node "cds-button" [ attribute "kind" kind, attribute "size" "sm", id identity, Html.Events.onClick msg ] [ Html.text label ]

        table identity columns rows =
            Html.node "cds-table"
                [ attribute "size" "sm", id identity ]
                [ Html.node "cds-table-head" [] [ Html.node "cds-table-header-row" [] (List.map (\name -> Html.node "cds-table-header-cell" [] [ Html.text name ]) columns) ]
                , Html.node "cds-table-body" [] (List.map (\cells -> Html.node "cds-table-row" [] (List.map (\cell -> Html.node "cds-table-cell" [] [ cell ]) cells)) rows)
                ]

        facts pairs =
            Html.node "cds-structured-list"
                [ attribute "condensed" "" ]
                [ Html.node "cds-structured-list-body"
                    []
                    (List.map
                        (\( name, value ) ->
                            Html.node "cds-structured-list-row"
                                []
                                [ Html.node "cds-structured-list-cell" [] [ Html.text name ]
                                , Html.node "cds-structured-list-cell" [] [ value ]
                                ]
                        )
                        pairs
                    )
                ]

        heading text =
            Html.h2 [ class "cds--type-heading-03" ] [ Html.text text ]

        findHost host =
            case model.hosts of
                Loaded hosts ->
                    List.head (List.filter (\known -> known.id == host) hosts)

                _ ->
                    Nothing

        findProject host project =
            case Dict.get host model.projects of
                Just (Loaded projects) ->
                    List.head (List.filter (\known -> known.id == project) projects)

                _ ->
                    Nothing

        worktreeAt host project path =
            case Dict.get (host ++ "/" ++ project) model.worktrees of
                Just (Loaded worktrees) ->
                    List.head (List.filter (\worktree -> worktree.path == path) worktrees)

                _ ->
                    Nothing

        mine host project =
            host == "local" && Maybe.map .project model.here == Just project

        input identity label placeholder value typed =
            Html.node "cds-text-input"
                [ id identity, attribute "size" "md"
                , attribute "label" label
                , attribute "placeholder" placeholder
                , property "value" (Encode.string value)
                , Html.Events.on "input" (Decode.map typed (Decode.at [ "target", "value" ] Decode.string))
                ]
                []

        connectForm =
            Html.div [ class "cds--stack-vertical cds--stack-scale-5", id "hosts-connect" ]
                [ heading "Connect to a machine over SSH"
                , Html.p [ class "cds--type-body-compact-01 tone-muted" ]
                    [ Html.text "TeaIDE runs your own ssh: your keys, agent, config and known_hosts, never a password. It installs or updates TeaIDE there, mounts the folder for agents, and they keep running when the connection drops." ]
                , if List.isEmpty model.known then
                    Html.text ""

                  else
                    Html.div [ class "cds--stack-vertical cds--stack-scale-3", id "hosts-known" ]
                        [ Html.p [ class "cds--type-label-01 tone-muted" ] [ Html.text "Places your ssh knows" ]
                        , Html.div [ style "display" "flex", style "flex-wrap" "wrap", style "gap" "var(--cds-spacing-03)" ]
                            (List.map
                                (\place ->
                                    Html.node "cds-button"
                                        [ attribute "kind" "tertiary", attribute "size" "sm", attribute "data-alias" place.called, Html.Events.onClick (Chose place) ]
                                        [ Html.text place.label ]
                                )
                                model.known
                            )
                        ]
                , input "hosts-target" "Host or ssh alias" "user@host, user@host:2222 or an ssh config alias" model.target Typed
                , input "hosts-path" "Folder there" "~/api; the home folder when left empty" model.path TypedPath
                , input "hosts-jump" "Jump host (optional)" "bastion, or user@bastion:2222" model.jump TypedJump
                , Html.node "cds-checkbox"
                    ([ id "hosts-writes"
                     , Html.Events.on "cds-checkbox-changed"
                        (Decode.map
                            (\checked ->
                                Granted
                                    (if checked then
                                        WritesReviewed

                                     else
                                        ReadsOnly
                                    )
                            )
                            (Decode.at [ "detail", "checked" ] Decode.bool)
                        )
                     ]
                        ++ (case model.access of
                                WritesReviewed ->
                                    [ attribute "checked" "" ]

                                ReadsOnly ->
                                    []
                           )
                    )
                    [ Html.text "Agents may change files there, each change through your review" ]
                , Html.node "cds-checkbox"
                    ([ id "hosts-accept-new"
                     , Html.Events.on "cds-checkbox-changed"
                        (Decode.map
                            (\checked ->
                                Trusted
                                    (if checked then
                                        AcceptNew

                                     else
                                        KnownHosts
                                    )
                            )
                            (Decode.at [ "detail", "checked" ] Decode.bool)
                        )
                     ]
                        ++ (case model.trust of
                                AcceptNew ->
                                    [ attribute "checked" "" ]

                                KnownHosts ->
                                    []
                           )
                    )
                    [ Html.text "Trust its host key if it is new (ssh accept-new)" ]
                , button "primary" "Connect" "hosts-connect-button" Connect
                ]

        hostDetail host found =
            Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                (heading found.name
                    :: facts
                        ([ ( "State", Widget.statusTag (stateOf found.state) found.state ), ( "Id", Html.text found.id ) ]
                            ++ Maybe.withDefault [] (Maybe.map (\text -> [ ( "Error", Html.text text ) ]) found.problem)
                        )
                    :: (if host == "local" then
                            [ connectForm ]

                        else
                            [ button "danger--tertiary" "Disconnect" "hosts-disconnect" (Disconnect host) ]
                       )
                )

        machineCard machine =
            let
                ( word, status, said ) =
                    case machine.standing of
                        Joining ->
                            ( "connecting", Widget.Running, "connecting" )

                        Joined ->
                            ( "connected", Widget.Done, "connected" )

                        Dropped why ->
                            ( "offline", Widget.NeedsYou, "offline: " ++ why )

                        Refused why _ ->
                            ( "failed", Widget.Failed, "not connected: " ++ why )
            in
            Html.div [ class "cds--stack-vertical cds--stack-scale-5", id "machine-card", attribute "data-machine" machine.called, attribute "data-state" word ]
                [ heading machine.called
                , facts
                    ([ ( "State", Html.span [ id "machine-state" ] [ Widget.statusTag status word, Html.text (" " ++ said) ] )
                     , ( "Folder", Html.code [] [ Html.text machine.path ] )
                     ]
                        ++ Maybe.withDefault []
                            (Maybe.map
                                (\mount ->
                                    [ ( "Mounted as"
                                      , Html.span []
                                            [ Html.code [] [ Html.text mount ]
                                            , Html.text
                                                (case machine.access of
                                                    WritesReviewed ->
                                                        " · agents read it and change it through your review"

                                                    ReadsOnly ->
                                                        " · agents read it"
                                                )
                                            ]
                                      )
                                    ]
                                )
                                machine.mount
                            )
                        ++ [ ( "Projects there"
                             , case Maybe.withDefault (Dict.get machine.host model.projects) (Maybe.map Just (Dict.get machine.called model.projects)) of
                                Just (Loaded (first :: rest)) ->
                                    Html.ul [] (List.map (\project -> Html.li [] [ Html.code [] [ Html.text project.path ] ]) (first :: rest))

                                Just (Loaded []) ->
                                    Html.text "none open"

                                _ ->
                                    Html.text "…"
                             )
                           ]
                    )
                , Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                    ((case machine.standing of
                        Refused _ TrustNewKey ->
                            [ button "primary" "Trust the new key and connect" "machine-trust-new" (TrustNew machine) ]

                        _ ->
                            []
                     )
                        ++ [ button "danger--tertiary" "Disconnect" "machine-disconnect" (Unmount machine.called) ]
                    )
                ]

        detail =
            case model.selected of
                Nowhere ->
                    connectForm

                OnHost host ->
                    case ( List.head (List.filter (\machine -> machine.called == host || machine.host == host) model.machines), findHost host ) of
                        ( Just machine, _ ) ->
                            machineCard machine

                        ( Nothing, Just found ) ->
                            hostDetail host found

                        ( Nothing, Nothing ) ->
                            connectForm

                OnProject host project ->
                    Html.div [ class "cds--stack-vertical cds--stack-scale-5" ]
                        (case findProject host project of
                            Nothing ->
                                [ heading project ]

                            Just found ->
                                [ heading (lastPart found.path)
                                , facts
                                    [ ( "Folder", Html.code [] [ Html.text found.path ] )
                                    , ( "State", Widget.statusTag (stateOf found.state) found.state )
                                    , ( "Host", Html.text host )
                                    ]
                                , if mine host project then
                                    Html.p [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text "This is the project open in this window." ]

                                  else
                                    button "primary" "Open in a new tab" "hosts-open-project" (OpenProject host found.path)
                                , case Dict.get (host ++ "/" ++ project) model.worktrees of
                                    Just (Loaded worktrees) ->
                                        table "hosts-worktrees"
                                            [ "Worktree", "Branch", "For", "Changes" ]
                                            (List.map
                                                (\worktree ->
                                                    [ Html.a [ attribute "href" "#", Html.Events.preventDefaultOn "click" (Decode.succeed ( Pick (OnWorktree host project worktree.path), True )) ]
                                                        [ Html.text
                                                            (if String.isEmpty worktree.relative then
                                                                "."

                                                             else
                                                                worktree.relative
                                                            )
                                                        ]
                                                    , Html.code [] [ Html.text worktree.branch ]
                                                    , Html.text (worktreeLabel worktree)
                                                    , Html.text (String.fromInt (List.length worktree.changes))
                                                    ]
                                                )
                                                worktrees
                                            )

                                    _ ->
                                        Html.node "cds-inline-loading" [ attribute "status" "active" ] [ Html.text "Reading worktrees…" ]
                                ]
                        )

                OnWorktree host project path ->
                    case worktreeAt host project path of
                        Nothing ->
                            Html.node "cds-inline-loading" [ attribute "status" "active" ] [ Html.text "Reading the worktree…" ]

                        Just worktree ->
                            Html.div [ class "cds--stack-vertical cds--stack-scale-5", id "hosts-worktree" ]
                                ([ heading (worktreeLabel worktree)
                                 , facts
                                    ([ ( "Branch", Html.code [] [ Html.text worktree.branch ] ), ( "Folder", Html.code [] [ Html.text worktree.path ] ) ]
                                        ++ (case worktree.role of
                                                OfGoal goal ->
                                                    [ ( "Goal", Html.text (goal.goal ++ ": " ++ goal.text) )
                                                    , ( "State"
                                                      , Widget.statusTag (stateOf goal.ended)
                                                            (if String.isEmpty goal.ended then
                                                                "running"

                                                             else
                                                                goal.ended
                                                            )
                                                      )
                                                    ]

                                                OfAgent agent ->
                                                    [ ( "Agent", Html.text (agent.agent.id ++ ": " ++ agent.agent.task) ), ( "Goal", Html.text agent.goal ), ( "State", Widget.statusTag (stateOf agent.agent.state) agent.agent.state ) ]

                                                _ ->
                                                    []
                                           )
                                    )
                                 ]
                                    ++ (if mine host project then
                                            [ Html.div [ class "cds--stack-horizontal cds--stack-scale-3" ]
                                                [ button "tertiary" "Open a terminal here" "hosts-terminal" (OpenTerminal worktree.relative) ]
                                            , case Dict.get worktree.relative model.terminals of
                                                Just session ->
                                                    Html.div [ style "height" "18rem" ] [ Html.node "x-terminal" [ attribute "place" ("worktree:" ++ worktree.relative), property "session" (Encode.string session) ] [] ]

                                                Nothing ->
                                                    Html.text ""
                                            ]

                                        else
                                            [ Html.p [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text "Open this project to edit its files and run terminals in this worktree." ] ]
                                       )
                                    ++ [ Html.h3 [ class "cds--type-heading-02" ] [ Html.text "Changes" ]
                                       , if List.isEmpty worktree.changes then
                                            Html.p [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text "No changes against the main checkout." ]

                                         else
                                            table "hosts-changes"
                                                [ "Status", "File" ]
                                                (List.map
                                                    (\change ->
                                                        [ Html.code [] [ Html.text change.status ]
                                                        , if mine host project then
                                                            Html.a
                                                                [ attribute "href" "#"
                                                                , Html.Events.preventDefaultOn "click"
                                                                    (Decode.succeed
                                                                        ( Edit
                                                                            (if String.isEmpty worktree.relative then
                                                                                change.path

                                                                             else
                                                                                worktree.relative ++ "/" ++ change.path
                                                                            )
                                                                        , True
                                                                        )
                                                                    )
                                                                ]
                                                                [ Html.text change.path ]

                                                          else
                                                            Html.text change.path
                                                        ]
                                                    )
                                                    worktree.changes
                                                )
                                       , Html.h3 [ class "cds--type-heading-02" ] [ Html.text "Threads" ]
                                       , case worktree.threads of
                                            Just (first :: rest) ->
                                                table "hosts-threads"
                                                    [ "Thread", "Id" ]
                                                    (List.map
                                                        (\thread ->
                                                            [ Html.a
                                                                [ attribute "href" "#"
                                                                , attribute "data-thread" thread.id
                                                                , Html.Events.preventDefaultOn "click" (Decode.succeed ( ShowThread host project thread.id, True ))
                                                                ]
                                                                [ Html.text
                                                                    (if String.isEmpty thread.title then
                                                                        "Untitled thread"

                                                                     else
                                                                        thread.title
                                                                    )
                                                                ]
                                                            , Html.code [] [ Html.text thread.id ]
                                                            ]
                                                        )
                                                        (first :: rest)
                                                    )

                                            Just [] ->
                                                Html.p [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text "No threads started in or linked to this worktree yet." ]

                                            Nothing ->
                                                Html.p [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text "This project's core offers no threads." ]
                                       ]
                                )
    in
    page [ id "hosts" ]
        { aside = Maybe.withDefault [] (Maybe.map (\text -> [ Html.p [ class "cds--type-body-compact-01", id "hosts-notice" ] [ Html.text text ] ]) model.notice)
        , actions = [ button "ghost" "Refresh" "hosts-refresh" Refresh ]
        , tree = tree
        , detail = detail
        }


page : List (Html.Attribute msg) -> { aside : List (Html msg), actions : List (Html msg), tree : Html msg, detail : Html msg } -> Html msg
page attributes parts =
    Html.div (class "w-page" :: attributes)
        [ Widget.pageHeader
            { title = "Projects"
            , description = "Every machine you work on, its projects, and each project's worktrees: the main checkout and one per goal and agent."
            , aside = parts.aside
            , actions = parts.actions
            }
        , Html.div [ style "display" "flex", style "flex-wrap" "wrap", style "gap" "var(--cds-spacing-07)", style "padding" "var(--cds-spacing-05)" ]
            [ Html.div [ style "flex" "1 1 16rem", style "max-width" "26rem", style "min-width" "0" ] [ parts.tree ]
            , Html.div [ style "flex" "3 1 28rem", style "min-width" "0" ] [ parts.detail ]
            ]
        ]


skeleton : Html msg
skeleton =
    page [ id "hosts-loading", attribute "aria-busy" "true" ]
        { aside = []
        , actions = []
        , tree = Skeleton.rows 6
        , detail = Html.div [ class "cds--stack-vertical cds--stack-scale-5" ] [ Skeleton.title Skeleton.Half, Skeleton.lines 5 ]
        }
