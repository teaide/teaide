module Protocol exposing (..)

{-| Generated from protocol/schema; do not edit. -}

import Json.Decode as Decode
import Json.Encode as Encode

type SessionId
    = SessionId String

sessionIdToString : SessionId -> String
sessionIdToString (SessionId value) =
    value

type GoalId
    = GoalId String

goalIdToString : GoalId -> String
goalIdToString (GoalId value) =
    value

type AgentId
    = AgentId String

agentIdToString : AgentId -> String
agentIdToString (AgentId value) =
    value

type DiffId
    = DiffId String

diffIdToString : DiffId -> String
diffIdToString (DiffId value) =
    value

type DecisionId
    = DecisionId String

decisionIdToString : DecisionId -> String
decisionIdToString (DecisionId value) =
    value

type WidgetId
    = WidgetId String

widgetIdToString : WidgetId -> String
widgetIdToString (WidgetId value) =
    value

type alias Hunk =
    { file : String, before : String, after : String }

hunkDecoder : Decode.Decoder Hunk
hunkDecoder =
    Decode.map3
        (\file before after ->  { file = file, before = before, after = after })
        (Decode.field "file" Decode.string)
        (Decode.field "before" Decode.string)
        (Decode.field "after" Decode.string)

type Author
    = ByAgent AgentId
    | ByPerson

authorDecoder : Decode.Decoder Author
authorDecoder =
    Decode.field "tag" Decode.string
        |> Decode.andThen
            (\tag ->
                case tag of
                    "agent" ->
                        Decode.map ByAgent (Decode.field "value" (Decode.map AgentId Decode.string))

                    "person" ->
                        Decode.succeed ByPerson

                    _ ->
                        Decode.fail ("unknown author " ++ tag)
            )

type WidgetRejection
    = NameInvalid
    | NameTaken
    | WidgetExists
    | NoIntegration
    | NotConnected
    | NoTool
    | NoSource
    | Unwritable

widgetRejectionDecoder : Decode.Decoder WidgetRejection
widgetRejectionDecoder =
    Decode.field "tag" Decode.string
        |> Decode.andThen
            (\tag ->
                case tag of
                    "name_invalid" ->
                        Decode.succeed NameInvalid

                    "name_taken" ->
                        Decode.succeed NameTaken

                    "exists" ->
                        Decode.succeed WidgetExists

                    "no_integration" ->
                        Decode.succeed NoIntegration

                    "not_connected" ->
                        Decode.succeed NotConnected

                    "no_tool" ->
                        Decode.succeed NoTool

                    "no_source" ->
                        Decode.succeed NoSource

                    "unwritable" ->
                        Decode.succeed Unwritable

                    _ ->
                        Decode.fail ("unknown widget_rejection " ++ tag)
            )

type alias Event =
    { seq : Int, ts : Float, session : SessionId, body : Body }

type Body
    = GoalCreated { goal : GoalId, text : String }
    | AgentSpawned { agent : AgentId, goal : GoalId, parent : Maybe AgentId, task : String }
    | AgentStep { agent : AgentId, step : Int, description : String }
    | AgentFinished { agent : AgentId, summary : String }
    | AgentFailed { agent : AgentId, reason : String }
    | BudgetTick { agent : AgentId, inputTokens : Int, outputTokens : Int }
    | DiffStaged { diff : DiffId, author : Author, claim : String, hunks : List Hunk }
    | DiffAccepted { diff : DiffId }
    | DiffReturned { diff : DiffId, note : String }
    | DecisionAsked { decision : DecisionId, agent : AgentId, question : String, options : List String }
    | DecisionAnswered { decision : DecisionId, choice : String }
    | WidgetInstalled { widget : WidgetId, title : String, source : String }
    | WidgetFailed { widget : WidgetId, report : String }
    | WidgetTree { widget : WidgetId, tree : Decode.Value }
    | WidgetPatch { widget : WidgetId, version : Int, edits : Decode.Value }
    | Unknown String

type Command
    = InputSubmit { text : String }
    | LogSince { seq : Int }
    | DiffAccept { diff : DiffId }
    | DiffReturn { diff : DiffId, note : String }
    | DecisionAnswer { decision : DecisionId, choice : String }
    | FileList { query : String }
    | FileOpen { path : String }
    | FileSave { path : String, base : String, text : String }
    | FileExternal { path : String }
    | WidgetEvent { widget : WidgetId, path : Decode.Value, text : Maybe String }
    | ToolCall { call : String, integration : String, tool : String, arguments : Decode.Value }
    | WidgetCreate { name : Maybe String, integration : String, tool : String, arguments : Decode.Value }
    | WidgetCreateFromBus { name : Maybe String, source : String }

type Reply
    = Notice { text : String }
    | FileListed { query : String, paths : List String }
    | FileOpened { path : String, text : String, version : String }
    | ToolAnswered { call : String, result : Decode.Value }
    | ToolRefused { call : String, reason : String }
    | WidgetCreated { widget : WidgetId }
    | WidgetRejected { reason : WidgetRejection }

type Inbound
    = Logged Event
    | Replied Reply

inboundDecoder : Decode.Decoder Inbound
inboundDecoder =
    Decode.oneOf
        [ Decode.map Logged (Decode.field "event" eventDecoder)
        , Decode.map Replied (Decode.field "reply" (Decode.field "kind" Decode.string |> Decode.andThen (\kind -> Decode.field "payload" (replyDecoder kind))))
        ]

eventDecoder : Decode.Decoder Event
eventDecoder =
    Decode.map4 Event
        (Decode.field "seq" Decode.int)
        (Decode.field "ts" Decode.float)
        (Decode.field "session" (Decode.map SessionId Decode.string))
        (Decode.field "kind" Decode.string |> Decode.andThen (\kind -> Decode.field "payload" (bodyDecoder kind)))

bodyDecoder : String -> Decode.Decoder Body
bodyDecoder kind =
    case kind of
        "goal.created" ->
            Decode.map2
                (\goal text -> GoalCreated { goal = goal, text = text })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "text" Decode.string)
        "agent.spawned" ->
            Decode.map4
                (\agent goal parent task -> AgentSpawned { agent = agent, goal = goal, parent = parent, task = task })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "parent" (Decode.nullable (Decode.map AgentId Decode.string)))
                (Decode.field "task" Decode.string)
        "agent.step" ->
            Decode.map3
                (\agent step description -> AgentStep { agent = agent, step = step, description = description })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "step" Decode.int)
                (Decode.field "description" Decode.string)
        "agent.finished" ->
            Decode.map2
                (\agent summary -> AgentFinished { agent = agent, summary = summary })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "summary" Decode.string)
        "agent.failed" ->
            Decode.map2
                (\agent reason -> AgentFailed { agent = agent, reason = reason })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "reason" Decode.string)
        "budget.tick" ->
            Decode.map3
                (\agent inputTokens outputTokens -> BudgetTick { agent = agent, inputTokens = inputTokens, outputTokens = outputTokens })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "input_tokens" Decode.int)
                (Decode.field "output_tokens" Decode.int)
        "diff.staged" ->
            Decode.map4
                (\diff author claim hunks -> DiffStaged { diff = diff, author = author, claim = claim, hunks = hunks })
                (Decode.field "diff" (Decode.map DiffId Decode.string))
                (Decode.field "author" authorDecoder)
                (Decode.field "claim" Decode.string)
                (Decode.field "hunks" (Decode.list hunkDecoder))
        "diff.accepted" ->
            Decode.map
                (\diff -> DiffAccepted { diff = diff })
                (Decode.field "diff" (Decode.map DiffId Decode.string))
        "diff.returned" ->
            Decode.map2
                (\diff note -> DiffReturned { diff = diff, note = note })
                (Decode.field "diff" (Decode.map DiffId Decode.string))
                (Decode.field "note" Decode.string)
        "decision.asked" ->
            Decode.map4
                (\decision agent question options -> DecisionAsked { decision = decision, agent = agent, question = question, options = options })
                (Decode.field "decision" (Decode.map DecisionId Decode.string))
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "question" Decode.string)
                (Decode.field "options" (Decode.list Decode.string))
        "decision.answered" ->
            Decode.map2
                (\decision choice -> DecisionAnswered { decision = decision, choice = choice })
                (Decode.field "decision" (Decode.map DecisionId Decode.string))
                (Decode.field "choice" Decode.string)
        "widget.installed" ->
            Decode.map3
                (\widget title source -> WidgetInstalled { widget = widget, title = title, source = source })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "title" Decode.string)
                (Decode.field "source" Decode.string)
        "widget.failed" ->
            Decode.map2
                (\widget report -> WidgetFailed { widget = widget, report = report })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "report" Decode.string)
        "widget.tree" ->
            Decode.map2
                (\widget tree -> WidgetTree { widget = widget, tree = tree })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "tree" Decode.value)
        "widget.patch" ->
            Decode.map3
                (\widget version edits -> WidgetPatch { widget = widget, version = version, edits = edits })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "version" Decode.int)
                (Decode.field "edits" Decode.value)
        _ ->
            Decode.succeed (Unknown kind)

replyDecoder : String -> Decode.Decoder Reply
replyDecoder kind =
    case kind of
        "notice" ->
            Decode.map
                (\text -> Notice { text = text })
                (Decode.field "text" Decode.string)
        "file.listed" ->
            Decode.map2
                (\query paths -> FileListed { query = query, paths = paths })
                (Decode.field "query" Decode.string)
                (Decode.field "paths" (Decode.list Decode.string))
        "file.opened" ->
            Decode.map3
                (\path text version -> FileOpened { path = path, text = text, version = version })
                (Decode.field "path" Decode.string)
                (Decode.field "text" Decode.string)
                (Decode.field "version" Decode.string)
        "tool.answered" ->
            Decode.map2
                (\call result -> ToolAnswered { call = call, result = result })
                (Decode.field "call" Decode.string)
                (Decode.field "result" Decode.value)
        "tool.refused" ->
            Decode.map2
                (\call reason -> ToolRefused { call = call, reason = reason })
                (Decode.field "call" Decode.string)
                (Decode.field "reason" Decode.string)
        "widget.created" ->
            Decode.map
                (\widget -> WidgetCreated { widget = widget })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
        "widget.rejected" ->
            Decode.map
                (\reason -> WidgetRejected { reason = reason })
                (Decode.field "reason" widgetRejectionDecoder)
        _ ->
            Decode.fail ("unknown reply " ++ kind)

encodeCommand : Command -> Encode.Value
encodeCommand command =
    case command of
        InputSubmit payload ->
            Encode.object
                [ ( "kind", Encode.string "input.submit" )
                , ( "payload", Encode.object [ ( "text", Encode.string payload.text ) ] )
                ]
        LogSince payload ->
            Encode.object
                [ ( "kind", Encode.string "log.since" )
                , ( "payload", Encode.object [ ( "seq", Encode.int payload.seq ) ] )
                ]
        DiffAccept payload ->
            Encode.object
                [ ( "kind", Encode.string "diff.accept" )
                , ( "payload", Encode.object [ ( "diff", Encode.string (diffIdToString payload.diff) ) ] )
                ]
        DiffReturn payload ->
            Encode.object
                [ ( "kind", Encode.string "diff.return" )
                , ( "payload", Encode.object [ ( "diff", Encode.string (diffIdToString payload.diff) ), ( "note", Encode.string payload.note ) ] )
                ]
        DecisionAnswer payload ->
            Encode.object
                [ ( "kind", Encode.string "decision.answer" )
                , ( "payload", Encode.object [ ( "decision", Encode.string (decisionIdToString payload.decision) ), ( "choice", Encode.string payload.choice ) ] )
                ]
        FileList payload ->
            Encode.object
                [ ( "kind", Encode.string "file.list" )
                , ( "payload", Encode.object [ ( "query", Encode.string payload.query ) ] )
                ]
        FileOpen payload ->
            Encode.object
                [ ( "kind", Encode.string "file.open" )
                , ( "payload", Encode.object [ ( "path", Encode.string payload.path ) ] )
                ]
        FileSave payload ->
            Encode.object
                [ ( "kind", Encode.string "file.save" )
                , ( "payload", Encode.object [ ( "path", Encode.string payload.path ), ( "base", Encode.string payload.base ), ( "text", Encode.string payload.text ) ] )
                ]
        FileExternal payload ->
            Encode.object
                [ ( "kind", Encode.string "file.external" )
                , ( "payload", Encode.object [ ( "path", Encode.string payload.path ) ] )
                ]
        WidgetEvent payload ->
            Encode.object
                [ ( "kind", Encode.string "widget.event" )
                , ( "payload", Encode.object [ ( "widget", Encode.string (widgetIdToString payload.widget) ), ( "path", payload.path ), ( "text", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string present) payload.text)) ) ] )
                ]
        ToolCall payload ->
            Encode.object
                [ ( "kind", Encode.string "tool.call" )
                , ( "payload", Encode.object [ ( "call", Encode.string payload.call ), ( "integration", Encode.string payload.integration ), ( "tool", Encode.string payload.tool ), ( "arguments", payload.arguments ) ] )
                ]
        WidgetCreate payload ->
            Encode.object
                [ ( "kind", Encode.string "widget.create" )
                , ( "payload", Encode.object [ ( "name", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string present) payload.name)) ), ( "integration", Encode.string payload.integration ), ( "tool", Encode.string payload.tool ), ( "arguments", payload.arguments ) ] )
                ]
        WidgetCreateFromBus payload ->
            Encode.object
                [ ( "kind", Encode.string "widget.create_from_bus" )
                , ( "payload", Encode.object [ ( "name", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string present) payload.name)) ), ( "source", Encode.string payload.source ) ] )
                ]
