module Hosts exposing (Model, Msg, Order(..), answered, empty, opened, skeleton, update, view)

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


type alias Model =
    { here : Maybe { project : String, path : String }
    , hosts : Load (List Host)
    , projects : Dict String (Load (List Project))
    , worktrees : Dict String (Load (List Worktree))
    , selected : Selection
    , target : String
    , trust : Trust
    , notice : Maybe String
    , terminals : Dict String String
    }


type Msg
    = Refresh
    | Pick Selection
    | Typed String
    | Trusted Trust
    | Connect
    | Disconnect String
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
    , trust = KnownHosts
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


opened : Model -> ( Model, List Command )
opened model =
    ( model, [ call "here" "here" [], call "hosts" "hosts" [] ] )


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

        Trusted trust ->
            ( { model | trust = trust }, [], Nothing )

        Connect ->
            if String.isEmpty (String.trim model.target) then
                ( { model | notice = Just "Type a host: user@host, user@host:port or an alias from your ssh config." }, [], Nothing )

            else
                ( { model | notice = Just ("Connecting to " ++ String.trim model.target ++ "…") }
                , [ call "connect"
                        "connect"
                        [ ( "target", Encode.string (String.trim model.target) )
                        , ( "accept_new"
                          , Encode.string
                                (case model.trust of
                                    AcceptNew ->
                                        "yes"

                                    KnownHosts ->
                                        "no"
                                )
                          )
                        ]
                  ]
                , Nothing
                )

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
            decoded (Decode.map2 (\project path -> { project = project, path = path }) (field "project") (field "path"))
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

        connectForm =
            Html.div [ class "cds--stack-vertical cds--stack-scale-5", id "hosts-connect" ]
                [ heading "Connect a host"
                , Html.p [ class "cds--type-body-compact-01 tone-muted" ]
                    [ Html.text "TeaIDE runs your own ssh: your keys, agent, config and known_hosts. It installs or updates TeaIDE there, starts its daemon, and agents keep running when the connection drops." ]
                , Html.node "cds-text-input"
                    [ id "hosts-target"
                    , attribute "label" "Host"
                    , attribute "placeholder" "user@host, user@host:2222 or an ssh config alias"
                    , property "value" (Encode.string model.target)
                    , Html.Events.on "input" (Decode.map Typed (Decode.at [ "target", "value" ] Decode.string))
                    ]
                    []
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

        detail =
            case model.selected of
                Nowhere ->
                    connectForm

                OnHost host ->
                    case findHost host of
                        Nothing ->
                            connectForm

                        Just found ->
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
