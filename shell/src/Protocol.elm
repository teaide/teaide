module Protocol exposing (..)

{-| Generated from protocol/schema; do not edit. -}

import Json.Decode as Decode
import Json.Encode as Encode

{-| The name of the constructor a value is written with: `"quiet"`, or the first of `["cover", {…}]`. -}
constructorDecoder : Decode.Decoder String
constructorDecoder =
    Decode.oneOf [ Decode.string, Decode.index 0 Decode.string ]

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

type PersonId
    = PersonId String

personIdToString : PersonId -> String
personIdToString (PersonId value) =
    value

type CommentId
    = CommentId String

commentIdToString : CommentId -> String
commentIdToString (CommentId value) =
    value

type ConsentId
    = ConsentId String

consentIdToString : ConsentId -> String
consentIdToString (ConsentId value) =
    value

type ScheduleId
    = ScheduleId String

scheduleIdToString : ScheduleId -> String
scheduleIdToString (ScheduleId value) =
    value

type QuestionId
    = QuestionId String

questionIdToString : QuestionId -> String
questionIdToString (QuestionId value) =
    value

type ConversationId
    = ConversationId String

conversationIdToString : ConversationId -> String
conversationIdToString (ConversationId value) =
    value

type DeviceId
    = DeviceId String

deviceIdToString : DeviceId -> String
deviceIdToString (DeviceId value) =
    value

type ProposalId
    = ProposalId String

proposalIdToString : ProposalId -> String
proposalIdToString (ProposalId value) =
    value

type PullId
    = PullId String

pullIdToString : PullId -> String
pullIdToString (PullId value) =
    value

type AccessId
    = AccessId String

accessIdToString : AccessId -> String
accessIdToString (AccessId value) =
    value

type ShotId
    = ShotId String

shotIdToString : ShotId -> String
shotIdToString (ShotId value) =
    value

type InterjectionId
    = InterjectionId String

interjectionIdToString : InterjectionId -> String
interjectionIdToString (InterjectionId value) =
    value

type ClipId
    = ClipId String

clipIdToString : ClipId -> String
clipIdToString (ClipId value) =
    value

type GroomId
    = GroomId String

groomIdToString : GroomId -> String
groomIdToString (GroomId value) =
    value

type RemarkId
    = RemarkId String

remarkIdToString : RemarkId -> String
remarkIdToString (RemarkId value) =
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

type alias PlanStep =
    { title : String, stage : PlanStage }

planStepDecoder : Decode.Decoder PlanStep
planStepDecoder =
    Decode.map2
        (\title stage ->  { title = title, stage = stage })
        (Decode.field "title" Decode.string)
        (Decode.field "stage" planStageDecoder)

type alias PlanLine =
    { title : String, progress : PlanProgress }

planLineDecoder : Decode.Decoder PlanLine
planLineDecoder =
    Decode.map2
        (\title progress ->  { title = title, progress = progress })
        (Decode.field "title" Decode.string)
        (Decode.field "progress" planProgressDecoder)

type alias GroomSide =
    { name : String, brand : String }

groomSideDecoder : Decode.Decoder GroomSide
groomSideDecoder =
    Decode.map2
        (\name brand ->  { name = name, brand = brand })
        (Decode.field "name" Decode.string)
        (Decode.field "brand" Decode.string)

type alias GroomLine =
    { by : GroomSeat, text : String }

groomLineDecoder : Decode.Decoder GroomLine
groomLineDecoder =
    Decode.map2
        (\by text ->  { by = by, text = text })
        (Decode.field "by" groomSeatDecoder)
        (Decode.field "text" Decode.string)

type alias GroomExchange =
    { lines : List GroomLine }

groomExchangeDecoder : Decode.Decoder GroomExchange
groomExchangeDecoder =
    Decode.map
        (\lines ->  { lines = lines })
        (Decode.field "lines" (Decode.list groomLineDecoder))

type alias GroomOption =
    { title : String, reason : String, by : List GroomSeat }

groomOptionDecoder : Decode.Decoder GroomOption
groomOptionDecoder =
    Decode.map3
        (\title reason by ->  { title = title, reason = reason, by = by })
        (Decode.field "title" Decode.string)
        (Decode.field "reason" Decode.string)
        (Decode.field "by" (Decode.list groomSeatDecoder))

type alias GroomQuestion =
    { question : String, options : List GroomOption }

groomQuestionDecoder : Decode.Decoder GroomQuestion
groomQuestionDecoder =
    Decode.map2
        (\question options ->  { question = question, options = options })
        (Decode.field "question" Decode.string)
        (Decode.field "options" (Decode.list groomOptionDecoder))

type alias GroomTalk =
    { said : String, questions : List GroomQuestion, settled : List GroomExchange }

groomTalkDecoder : Decode.Decoder GroomTalk
groomTalkDecoder =
    Decode.map3
        (\said questions settled ->  { said = said, questions = questions, settled = settled })
        (Decode.field "said" Decode.string)
        (Decode.field "questions" (Decode.list groomQuestionDecoder))
        (Decode.field "settled" (Decode.list groomExchangeDecoder))

type alias GroomStepLine =
    { text : String, place : Maybe Citation }

groomStepLineDecoder : Decode.Decoder GroomStepLine
groomStepLineDecoder =
    Decode.map2
        (\text place ->  { text = text, place = place })
        (Decode.field "text" Decode.string)
        (Decode.oneOf [ Decode.field "place" (Decode.nullable citationDecoder), Decode.succeed Nothing ])

type alias GroomTask =
    { title : String, goal : String, within : List String, without : List String, steps : List GroomStepLine, doneWhen : List String }

groomTaskDecoder : Decode.Decoder GroomTask
groomTaskDecoder =
    Decode.map6
        (\title goal within without steps doneWhen ->  { title = title, goal = goal, within = within, without = without, steps = steps, doneWhen = doneWhen })
        (Decode.field "title" Decode.string)
        (Decode.field "goal" Decode.string)
        (Decode.field "within" (Decode.list Decode.string))
        (Decode.field "without" (Decode.list Decode.string))
        (Decode.field "steps" (Decode.list groomStepLineDecoder))
        (Decode.field "done_when" (Decode.list Decode.string))

type alias Groom =
    { groom : GroomId, conversation : ConversationId, turn : String, after : String, words : String, first : GroomSide, second : GroomSide, partner : ConfiguredModel, stage : GroomStage }

groomDecoder : Decode.Decoder Groom
groomDecoder =
    (Decode.succeed
        (\groom conversation turn after words first second partner stage ->  { groom = groom, conversation = conversation, turn = turn, after = after, words = words, first = first, second = second, partner = partner, stage = stage })
        |> Decode.map2 (|>) (Decode.field "groom" (Decode.map GroomId Decode.string))
        |> Decode.map2 (|>) (Decode.field "conversation" (Decode.map ConversationId Decode.string))
        |> Decode.map2 (|>) (Decode.field "turn" Decode.string)
        |> Decode.map2 (|>) (Decode.field "after" Decode.string)
        |> Decode.map2 (|>) (Decode.field "words" Decode.string)
        |> Decode.map2 (|>) (Decode.field "first" groomSideDecoder)
        |> Decode.map2 (|>) (Decode.field "second" groomSideDecoder)
        |> Decode.map2 (|>) (Decode.field "partner" configuredModelDecoder)
        |> Decode.map2 (|>) (Decode.field "stage" groomStageDecoder)
    )

type alias Blob =
    { bytes : Int, digest : String }

blobDecoder : Decode.Decoder Blob
blobDecoder =
    Decode.map2
        (\bytes digest ->  { bytes = bytes, digest = digest })
        (Decode.field "bytes" Decode.int)
        (Decode.field "digest" Decode.string)

type alias PhoneAsk =
    { pairing : String, name : String, code : String, expires : Float }

phoneAskDecoder : Decode.Decoder PhoneAsk
phoneAskDecoder =
    Decode.map4
        (\pairing name code expires ->  { pairing = pairing, name = name, code = code, expires = expires })
        (Decode.field "pairing" Decode.string)
        (Decode.field "name" Decode.string)
        (Decode.field "code" Decode.string)
        (Decode.field "expires" Decode.float)

type alias InvitedChat =
    { title : String, branch : Maybe String }

invitedChatDecoder : Decode.Decoder InvitedChat
invitedChatDecoder =
    Decode.map2
        (\title branch ->  { title = title, branch = branch })
        (Decode.field "title" Decode.string)
        (Decode.oneOf [ Decode.field "branch" (Decode.nullable Decode.string), Decode.succeed Nothing ])

type alias SecretFound =
    { kind : SecretKind, place : SecretPlace }

secretFoundDecoder : Decode.Decoder SecretFound
secretFoundDecoder =
    Decode.map2
        (\kind place ->  { kind = kind, place = place })
        (Decode.field "kind" secretKindDecoder)
        (Decode.field "place" secretPlaceDecoder)

type alias Invitation =
    { host : String, project : String, folder : String, expires : Int, scope : InviteScope, chat : Maybe InvitedChat }

invitationDecoder : Decode.Decoder Invitation
invitationDecoder =
    Decode.map6
        (\host project folder expires scope chat ->  { host = host, project = project, folder = folder, expires = expires, scope = scope, chat = chat })
        (Decode.field "host" Decode.string)
        (Decode.field "project" Decode.string)
        (Decode.field "folder" Decode.string)
        (Decode.field "expires" Decode.int)
        (Decode.field "scope" inviteScopeDecoder)
        (Decode.oneOf [ Decode.field "chat" (Decode.nullable invitedChatDecoder), Decode.succeed Nothing ])

type alias UnshownFile =
    { file : String, reason : Unshown, before : Maybe Blob, after : Maybe Blob }

unshownFileDecoder : Decode.Decoder UnshownFile
unshownFileDecoder =
    Decode.map4
        (\file reason before after ->  { file = file, reason = reason, before = before, after = after })
        (Decode.field "file" Decode.string)
        (Decode.field "reason" unshownDecoder)
        (Decode.oneOf [ Decode.field "before" (Decode.nullable blobDecoder), Decode.succeed Nothing ])
        (Decode.oneOf [ Decode.field "after" (Decode.nullable blobDecoder), Decode.succeed Nothing ])

type alias Steerer =
    { person : String, name : String }

steererDecoder : Decode.Decoder Steerer
steererDecoder =
    Decode.map2
        (\person name ->  { person = person, name = name })
        (Decode.field "person" Decode.string)
        (Decode.field "name" Decode.string)

type alias Steering =
    { by : List String }

steeringDecoder : Decode.Decoder Steering
steeringDecoder =
    Decode.map
        (\by ->  { by = by })
        (Decode.field "by" (Decode.list Decode.string))

type alias ContextItem =
    { source : ContextSource, fit : Fit, bytes : Int }

contextItemDecoder : Decode.Decoder ContextItem
contextItemDecoder =
    Decode.map3
        (\source fit bytes ->  { source = source, fit = fit, bytes = bytes })
        (Decode.field "source" contextSourceDecoder)
        (Decode.field "fit" fitDecoder)
        (Decode.field "bytes" Decode.int)

type alias RuleApplied =
    { path : String, scope : RuleScope, reason : RuleReason, fit : Fit }

ruleAppliedDecoder : Decode.Decoder RuleApplied
ruleAppliedDecoder =
    Decode.map4
        (\path scope reason fit ->  { path = path, scope = scope, reason = reason, fit = fit })
        (Decode.field "path" Decode.string)
        (Decode.field "scope" ruleScopeDecoder)
        (Decode.field "reason" ruleReasonDecoder)
        (Decode.field "fit" fitDecoder)

type alias Citation =
    { path : String, line : Maybe Int }

citationDecoder : Decode.Decoder Citation
citationDecoder =
    Decode.map2
        (\path line ->  { path = path, line = line })
        (Decode.field "path" Decode.string)
        (Decode.oneOf [ Decode.field "line" (Decode.nullable Decode.int), Decode.succeed Nothing ])

type alias DesignFinding =
    { check : DesignCheck, severity : DesignSeverity, summary : String, places : List String }

designFindingDecoder : Decode.Decoder DesignFinding
designFindingDecoder =
    Decode.map4
        (\check severity summary places ->  { check = check, severity = severity, summary = summary, places = places })
        (Decode.field "check" designCheckDecoder)
        (Decode.field "severity" designSeverityDecoder)
        (Decode.field "summary" Decode.string)
        (Decode.field "places" (Decode.list Decode.string))

type alias PaneSize =
    { pane : String, size : Int }

paneSizeDecoder : Decode.Decoder PaneSize
paneSizeDecoder =
    Decode.map2
        (\pane size ->  { pane = pane, size = size })
        (Decode.field "pane" Decode.string)
        (Decode.field "size" Decode.int)

type alias TabGroup =
    { tabs : List String, active : String }

tabGroupDecoder : Decode.Decoder TabGroup
tabGroupDecoder =
    Decode.map2
        (\tabs active ->  { tabs = tabs, active = active })
        (Decode.field "tabs" (Decode.list Decode.string))
        (Decode.field "active" Decode.string)

type alias SplitSizes =
    { split : String, panes : List PaneSize }

splitSizesDecoder : Decode.Decoder SplitSizes
splitSizesDecoder =
    Decode.map2
        (\split panes ->  { split = split, panes = panes })
        (Decode.field "split" Decode.string)
        (Decode.field "panes" (Decode.list paneSizeDecoder))

type alias PaneShown =
    { pane : String, fold : LayoutFold }

paneShownDecoder : Decode.Decoder PaneShown
paneShownDecoder =
    Decode.map2
        (\pane fold ->  { pane = pane, fold = fold })
        (Decode.field "pane" Decode.string)
        (Decode.field "fold" layoutFoldDecoder)

type alias StackPick =
    { host : String, item : String }

stackPickDecoder : Decode.Decoder StackPick
stackPickDecoder =
    Decode.map2
        (\host item ->  { host = host, item = item })
        (Decode.field "host" Decode.string)
        (Decode.field "item" Decode.string)

type alias ReviewMarks =
    { review : String, files : List String }

reviewMarksDecoder : Decode.Decoder ReviewMarks
reviewMarksDecoder =
    Decode.map2
        (\review files ->  { review = review, files = files })
        (Decode.field "review" Decode.string)
        (Decode.field "files" (Decode.list Decode.string))

type alias ViewPlace =
    { view : String, place : LayoutPlace }

viewPlaceDecoder : Decode.Decoder ViewPlace
viewPlaceDecoder =
    Decode.map2
        (\view place ->  { view = view, place = place })
        (Decode.field "view" Decode.string)
        (Decode.field "place" layoutPlaceDecoder)

type alias TileSpace =
    { space : Int, tiler : Tiler, axis : TileAxis, zoom : TileZoom, tiles : List String, focus : Int }

tileSpaceDecoder : Decode.Decoder TileSpace
tileSpaceDecoder =
    Decode.map6
        (\space tiler axis zoom tiles focus ->  { space = space, tiler = tiler, axis = axis, zoom = zoom, tiles = tiles, focus = focus })
        (Decode.field "space" Decode.int)
        (Decode.field "tiler" tilerDecoder)
        (Decode.field "axis" tileAxisDecoder)
        (Decode.field "zoom" tileZoomDecoder)
        (Decode.field "tiles" (Decode.list Decode.string))
        (Decode.field "focus" Decode.int)

type alias TileTiling =
    { spaces : List TileSpace, current : Int }

tileTilingDecoder : Decode.Decoder TileTiling
tileTilingDecoder =
    Decode.map2
        (\spaces current ->  { spaces = spaces, current = current })
        (Decode.field "spaces" (Decode.list tileSpaceDecoder))
        (Decode.field "current" Decode.int)

type alias StartTile =
    { key : String, size : TileSize }

startTileDecoder : Decode.Decoder StartTile
startTileDecoder =
    Decode.map2
        (\key size ->  { key = key, size = size })
        (Decode.field "key" Decode.string)
        (Decode.field "size" tileSizeDecoder)

type alias StartGroup =
    { name : String, tiles : List StartTile }

startGroupDecoder : Decode.Decoder StartGroup
startGroupDecoder =
    Decode.map2
        (\name tiles ->  { name = name, tiles = tiles })
        (Decode.field "name" Decode.string)
        (Decode.field "tiles" (Decode.list startTileDecoder))

type alias StartScreen =
    { groups : List StartGroup }

startScreenDecoder : Decode.Decoder StartScreen
startScreenDecoder =
    Decode.map
        (\groups ->  { groups = groups })
        (Decode.field "groups" (Decode.list startGroupDecoder))

type alias HomeEdits =
    { hidden : List String, added : List StartTile }

homeEditsDecoder : Decode.Decoder HomeEdits
homeEditsDecoder =
    Decode.map2
        (\hidden added ->  { hidden = hidden, added = added })
        (Decode.field "hidden" (Decode.list Decode.string))
        (Decode.field "added" (Decode.list startTileDecoder))

type alias ChatRow =
    { session : SessionRef, title : String, state : ChatState, lastModel : Maybe String, place : Maybe ChatLocation, filing : Maybe ChatFiling, origin : Maybe ChatOrigin, touched : Maybe Float }

chatRowDecoder : Decode.Decoder ChatRow
chatRowDecoder =
    Decode.map8
        (\session title state lastModel place filing origin touched ->  { session = session, title = title, state = state, lastModel = lastModel, place = place, filing = filing, origin = origin, touched = touched })
        (Decode.field "session" sessionRefDecoder)
        (Decode.field "title" Decode.string)
        (Decode.field "state" chatStateDecoder)
        (Decode.oneOf [ Decode.field "last_model" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        (Decode.oneOf [ Decode.field "place" (Decode.nullable chatLocationDecoder), Decode.succeed Nothing ])
        (Decode.oneOf [ Decode.field "filing" (Decode.nullable chatFilingDecoder), Decode.succeed Nothing ])
        (Decode.oneOf [ Decode.field "origin" (Decode.nullable chatOriginDecoder), Decode.succeed Nothing ])
        (Decode.oneOf [ Decode.field "touched" (Decode.nullable Decode.float), Decode.succeed Nothing ])

type alias WorkspaceChoice =
    { path : String, label : String }

workspaceChoiceDecoder : Decode.Decoder WorkspaceChoice
workspaceChoiceDecoder =
    Decode.map2
        (\path label ->  { path = path, label = label })
        (Decode.field "path" Decode.string)
        (Decode.field "label" Decode.string)

type alias Checkout =
    { path : String, head : CheckoutHead, kind : CheckoutKind, owner : CheckoutOwner }

checkoutDecoder : Decode.Decoder Checkout
checkoutDecoder =
    Decode.map4
        (\path head kind owner ->  { path = path, head = head, kind = kind, owner = owner })
        (Decode.field "path" Decode.string)
        (Decode.field "head" checkoutHeadDecoder)
        (Decode.field "kind" checkoutKindDecoder)
        (Decode.field "owner" checkoutOwnerDecoder)

type alias ChatProject =
    { key : String, name : String, folder : String, kind : ProjectKind, checkouts : List Checkout }

chatProjectDecoder : Decode.Decoder ChatProject
chatProjectDecoder =
    Decode.map5
        (\key name folder kind checkouts ->  { key = key, name = name, folder = folder, kind = kind, checkouts = checkouts })
        (Decode.field "key" Decode.string)
        (Decode.field "name" Decode.string)
        (Decode.field "folder" Decode.string)
        (Decode.field "kind" projectKindDecoder)
        (Decode.field "checkouts" (Decode.list checkoutDecoder))

type alias ChatLocation =
    { project : String, name : String, kind : ProjectKind, checkout : Checkout }

chatLocationDecoder : Decode.Decoder ChatLocation
chatLocationDecoder =
    Decode.map4
        (\project name kind checkout ->  { project = project, name = name, kind = kind, checkout = checkout })
        (Decode.field "project" Decode.string)
        (Decode.field "name" Decode.string)
        (Decode.field "kind" projectKindDecoder)
        (Decode.field "checkout" checkoutDecoder)

type alias QueuedChatMessage =
    { number : Int, text : String, by : Steerer }

queuedChatMessageDecoder : Decode.Decoder QueuedChatMessage
queuedChatMessageDecoder =
    Decode.map3
        (\number text by ->  { number = number, text = text, by = by })
        (Decode.field "number" Decode.int)
        (Decode.field "text" Decode.string)
        (Decode.field "by" steererDecoder)

type alias HelperBegun =
    { helper : QuestionId, name : String, task : String, model : String, brand : String }

helperBegunDecoder : Decode.Decoder HelperBegun
helperBegunDecoder =
    Decode.map5
        (\helper name task model brand ->  { helper = helper, name = name, task = task, model = model, brand = brand })
        (Decode.field "helper" (Decode.map QuestionId Decode.string))
        (Decode.field "name" Decode.string)
        (Decode.field "task" Decode.string)
        (Decode.field "model" Decode.string)
        (Decode.field "brand" Decode.string)

type alias ChatHelper =
    { helper : QuestionId, name : String, model : String, brand : String, standing : HelperStanding, since : Float, until : Maybe Float, did : List ChatAction }

chatHelperDecoder : Decode.Decoder ChatHelper
chatHelperDecoder =
    Decode.map8
        (\helper name model brand standing since until did ->  { helper = helper, name = name, model = model, brand = brand, standing = standing, since = since, until = until, did = did })
        (Decode.field "helper" (Decode.map QuestionId Decode.string))
        (Decode.field "name" Decode.string)
        (Decode.field "model" Decode.string)
        (Decode.field "brand" Decode.string)
        (Decode.field "standing" helperStandingDecoder)
        (Decode.field "since" Decode.float)
        (Decode.oneOf [ Decode.field "until" (Decode.nullable Decode.float), Decode.succeed Nothing ])
        (Decode.field "did" (Decode.list chatActionDecoder))

type alias LiveCommand =
    { key : String, line : String, why : Maybe String, seconds : Float, pulse : CommandPulse, output : Maybe String }

liveCommandDecoder : Decode.Decoder LiveCommand
liveCommandDecoder =
    Decode.map6
        (\key line why seconds pulse output ->  { key = key, line = line, why = why, seconds = seconds, pulse = pulse, output = output })
        (Decode.field "key" Decode.string)
        (Decode.field "line" Decode.string)
        (Decode.oneOf [ Decode.field "why" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        (Decode.field "seconds" Decode.float)
        (Decode.field "pulse" commandPulseDecoder)
        (Decode.oneOf [ Decode.field "output" (Decode.nullable Decode.string), Decode.succeed Nothing ])

type alias PresencePerson =
    { person : String, name : String, screen : Maybe String, item : Maybe String, typing : Maybe String }

presencePersonDecoder : Decode.Decoder PresencePerson
presencePersonDecoder =
    Decode.map5
        (\person name screen item typing ->  { person = person, name = name, screen = screen, item = item, typing = typing })
        (Decode.field "person" Decode.string)
        (Decode.field "name" Decode.string)
        (Decode.oneOf [ Decode.field "screen" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        (Decode.oneOf [ Decode.field "item" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        (Decode.oneOf [ Decode.field "typing" (Decode.nullable Decode.string), Decode.succeed Nothing ])

type alias SpendLine =
    { payer : Steerer, agent : String, tokens : Int, cost : Maybe Float }

spendLineDecoder : Decode.Decoder SpendLine
spendLineDecoder =
    Decode.map4
        (\payer agent tokens cost ->  { payer = payer, agent = agent, tokens = tokens, cost = cost })
        (Decode.field "payer" steererDecoder)
        (Decode.field "agent" Decode.string)
        (Decode.field "tokens" Decode.int)
        (Decode.oneOf [ Decode.field "cost" (Decode.nullable Decode.float), Decode.succeed Nothing ])

type alias ChatChange =
    { diff : DiffId, file : String, status : ChangeStatus, before : String, after : String, standing : ChangeStanding }

chatChangeDecoder : Decode.Decoder ChatChange
chatChangeDecoder =
    Decode.map6
        (\diff file status before after standing ->  { diff = diff, file = file, status = status, before = before, after = after, standing = standing })
        (Decode.field "diff" (Decode.map DiffId Decode.string))
        (Decode.field "file" Decode.string)
        (Decode.field "status" changeStatusDecoder)
        (Decode.field "before" Decode.string)
        (Decode.field "after" Decode.string)
        (Decode.field "standing" changeStandingDecoder)

type alias ChatChanges =
    { session : SessionRef, files : List ChatChange, review : EditsReview, pull : Maybe PullReview }

chatChangesDecoder : Decode.Decoder ChatChanges
chatChangesDecoder =
    Decode.map4
        (\session files review pull ->  { session = session, files = files, review = review, pull = pull })
        (Decode.field "session" sessionRefDecoder)
        (Decode.field "files" (Decode.list chatChangeDecoder))
        (Decode.field "review" editsReviewDecoder)
        (Decode.oneOf [ Decode.field "pull" (Decode.nullable pullReviewDecoder), Decode.succeed Nothing ])

type alias Pulled =
    { host : String, repository : String, number : Int, title : String, author : String, base : String, head : String, url : String, checks : PullChecks, from : String, commit : String, folder : String }

pulledDecoder : Decode.Decoder Pulled
pulledDecoder =
    (Decode.succeed
        (\host repository number title author base head url checks from commit folder ->  { host = host, repository = repository, number = number, title = title, author = author, base = base, head = head, url = url, checks = checks, from = from, commit = commit, folder = folder })
        |> Decode.map2 (|>) (Decode.field "host" Decode.string)
        |> Decode.map2 (|>) (Decode.field "repository" Decode.string)
        |> Decode.map2 (|>) (Decode.field "number" Decode.int)
        |> Decode.map2 (|>) (Decode.field "title" Decode.string)
        |> Decode.map2 (|>) (Decode.field "author" Decode.string)
        |> Decode.map2 (|>) (Decode.field "base" Decode.string)
        |> Decode.map2 (|>) (Decode.field "head" Decode.string)
        |> Decode.map2 (|>) (Decode.field "url" Decode.string)
        |> Decode.map2 (|>) (Decode.field "checks" pullChecksDecoder)
        |> Decode.map2 (|>) (Decode.field "from" Decode.string)
        |> Decode.map2 (|>) (Decode.field "commit" Decode.string)
        |> Decode.map2 (|>) (Decode.field "folder" Decode.string)
    )

type alias PullRemark =
    { remark : RemarkId, by : RemarkAuthor, path : String, line : PullLine, text : String, standing : RemarkStanding }

pullRemarkDecoder : Decode.Decoder PullRemark
pullRemarkDecoder =
    Decode.map6
        (\remark by path line text standing ->  { remark = remark, by = by, path = path, line = line, text = text, standing = standing })
        (Decode.field "remark" (Decode.map RemarkId Decode.string))
        (Decode.field "by" remarkAuthorDecoder)
        (Decode.field "path" Decode.string)
        (Decode.field "line" pullLineDecoder)
        (Decode.field "text" Decode.string)
        (Decode.field "standing" remarkStandingDecoder)

type alias PullReview =
    { pull : Pulled, files : List ChatChange, more : Int, remarks : List PullRemark, answer : ReviewAnswer, words : String, standing : Sending }

pullReviewDecoder : Decode.Decoder PullReview
pullReviewDecoder =
    Decode.map7
        (\pull files more remarks answer words standing ->  { pull = pull, files = files, more = more, remarks = remarks, answer = answer, words = words, standing = standing })
        (Decode.field "pull" pulledDecoder)
        (Decode.field "files" (Decode.list chatChangeDecoder))
        (Decode.field "more" Decode.int)
        (Decode.field "remarks" (Decode.list pullRemarkDecoder))
        (Decode.field "answer" reviewAnswerDecoder)
        (Decode.field "words" Decode.string)
        (Decode.field "standing" sendingDecoder)

type alias AppliedFile =
    { file : String, status : ChangeStatus }

appliedFileDecoder : Decode.Decoder AppliedFile
appliedFileDecoder =
    Decode.map2
        (\file status ->  { file = file, status = status })
        (Decode.field "file" Decode.string)
        (Decode.field "status" changeStatusDecoder)

type alias ChatTreeEntry =
    { path : String, name : String, depth : Int, kind : TreeEntryKind }

chatTreeEntryDecoder : Decode.Decoder ChatTreeEntry
chatTreeEntryDecoder =
    Decode.map4
        (\path name depth kind ->  { path = path, name = name, depth = depth, kind = kind })
        (Decode.field "path" Decode.string)
        (Decode.field "name" Decode.string)
        (Decode.field "depth" Decode.int)
        (Decode.field "kind" treeEntryKindDecoder)

type alias ChatTree =
    { entries : List ChatTreeEntry, more : Int }

chatTreeDecoder : Decode.Decoder ChatTree
chatTreeDecoder =
    Decode.map2
        (\entries more ->  { entries = entries, more = more })
        (Decode.field "entries" (Decode.list chatTreeEntryDecoder))
        (Decode.field "more" Decode.int)

type alias ChatFile =
    { path : String, text : String }

chatFileDecoder : Decode.Decoder ChatFile
chatFileDecoder =
    Decode.map2
        (\path text ->  { path = path, text = text })
        (Decode.field "path" Decode.string)
        (Decode.field "text" Decode.string)

type alias ChatHit =
    { file : String, line : Int, snippet : String }

chatHitDecoder : Decode.Decoder ChatHit
chatHitDecoder =
    Decode.map3
        (\file line snippet ->  { file = file, line = line, snippet = snippet })
        (Decode.field "file" Decode.string)
        (Decode.field "line" Decode.int)
        (Decode.field "snippet" Decode.string)

type alias ChatHits =
    { hits : List ChatHit, more : Int }

chatHitsDecoder : Decode.Decoder ChatHits
chatHitsDecoder =
    Decode.map2
        (\hits more ->  { hits = hits, more = more })
        (Decode.field "hits" (Decode.list chatHitDecoder))
        (Decode.field "more" Decode.int)

type alias ChatUpload =
    { name : String, media : String, data : String }

chatUploadDecoder : Decode.Decoder ChatUpload
chatUploadDecoder =
    Decode.map3
        (\name media data ->  { name = name, media = media, data = data })
        (Decode.field "name" Decode.string)
        (Decode.field "media" Decode.string)
        (Decode.field "data" Decode.string)

type alias ChatAttachment =
    { file : String, name : String, media : String, item : Maybe WaitingItem }

chatAttachmentDecoder : Decode.Decoder ChatAttachment
chatAttachmentDecoder =
    Decode.map4
        (\file name media item ->  { file = file, name = name, media = media, item = item })
        (Decode.field "file" Decode.string)
        (Decode.field "name" Decode.string)
        (Decode.field "media" Decode.string)
        (Decode.oneOf [ Decode.field "item" (Decode.nullable waitingItemDecoder), Decode.succeed Nothing ])

type alias WaitingItem =
    { key : String, kind : WaitingKind, source : WaitingSource, scope : String, title : String, meta : String, at : String, link : String, detail : List String }

waitingItemDecoder : Decode.Decoder WaitingItem
waitingItemDecoder =
    (Decode.succeed
        (\key kind source scope title meta at link detail ->  { key = key, kind = kind, source = source, scope = scope, title = title, meta = meta, at = at, link = link, detail = detail })
        |> Decode.map2 (|>) (Decode.field "key" Decode.string)
        |> Decode.map2 (|>) (Decode.field "kind" waitingKindDecoder)
        |> Decode.map2 (|>) (Decode.field "source" waitingSourceDecoder)
        |> Decode.map2 (|>) (Decode.field "scope" Decode.string)
        |> Decode.map2 (|>) (Decode.field "title" Decode.string)
        |> Decode.map2 (|>) (Decode.field "meta" Decode.string)
        |> Decode.map2 (|>) (Decode.field "at" Decode.string)
        |> Decode.map2 (|>) (Decode.field "link" Decode.string)
        |> Decode.map2 (|>) (Decode.field "detail" (Decode.list Decode.string))
    )

type alias AppAccessRow =
    { label : Maybe String, detail : String }

appAccessRowDecoder : Decode.Decoder AppAccessRow
appAccessRowDecoder =
    Decode.map2
        (\label detail ->  { label = label, detail = detail })
        (Decode.oneOf [ Decode.field "label" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        (Decode.field "detail" Decode.string)

type alias AppAccess =
    { rows : List AppAccessRow, excluded : List String }

appAccessDecoder : Decode.Decoder AppAccess
appAccessDecoder =
    Decode.map2
        (\rows excluded ->  { rows = rows, excluded = excluded })
        (Decode.field "rows" (Decode.list appAccessRowDecoder))
        (Decode.field "excluded" (Decode.list Decode.string))

type alias ChatConsent =
    { consent : ConsentId, asker : Asker, call : ConsentCall, steered : Maybe Steering, reach : Maybe CallReach, said : Maybe String, control : Maybe Decode.Value, binds : Maybe ShellGrant, since : Float }

chatConsentDecoder : Decode.Decoder ChatConsent
chatConsentDecoder =
    (Decode.succeed
        (\consent asker call steered reach said control binds since ->  { consent = consent, asker = asker, call = call, steered = steered, reach = reach, said = said, control = control, binds = binds, since = since })
        |> Decode.map2 (|>) (Decode.field "consent" (Decode.map ConsentId Decode.string))
        |> Decode.map2 (|>) (Decode.field "asker" askerDecoder)
        |> Decode.map2 (|>) (Decode.field "call" consentCallDecoder)
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "steered" (Decode.nullable steeringDecoder), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "reach" (Decode.nullable callReachDecoder), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "said" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "control" (Decode.nullable Decode.value), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "binds" (Decode.nullable shellGrantDecoder), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.field "since" Decode.float)
    )

type alias WidgetRevision =
    { widget : WidgetId, version : Int }

widgetRevisionDecoder : Decode.Decoder WidgetRevision
widgetRevisionDecoder =
    Decode.map2
        (\widget version ->  { widget = widget, version = version })
        (Decode.field "widget" (Decode.map WidgetId Decode.string))
        (Decode.field "version" Decode.int)

type alias ChatWidgetPreview =
    { question : QuestionId, title : String, revision : WidgetRevision }

chatWidgetPreviewDecoder : Decode.Decoder ChatWidgetPreview
chatWidgetPreviewDecoder =
    Decode.map3
        (\question title revision ->  { question = question, title = title, revision = revision })
        (Decode.field "question" (Decode.map QuestionId Decode.string))
        (Decode.field "title" Decode.string)
        (Decode.field "revision" widgetRevisionDecoder)

type alias ChatThread =
    { session : SessionRef, title : String, state : ChatState, entries : List ChatEntry, queued : Maybe (List QueuedChatMessage), consent : Maybe ChatConsent, preview : Maybe ChatWidgetPreview, place : Maybe ChatLocation, filing : Maybe ChatFiling, history : ChatHistory, room : Maybe Room }

chatThreadDecoder : Decode.Decoder ChatThread
chatThreadDecoder =
    (Decode.succeed
        (\session title state entries queued consent preview place filing history room ->  { session = session, title = title, state = state, entries = entries, queued = queued, consent = consent, preview = preview, place = place, filing = filing, history = history, room = room })
        |> Decode.map2 (|>) (Decode.field "session" sessionRefDecoder)
        |> Decode.map2 (|>) (Decode.field "title" Decode.string)
        |> Decode.map2 (|>) (Decode.field "state" chatStateDecoder)
        |> Decode.map2 (|>) (Decode.field "entries" (Decode.list chatEntryDecoder))
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "queued" (Decode.nullable (Decode.list queuedChatMessageDecoder)), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "consent" (Decode.nullable chatConsentDecoder), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "preview" (Decode.nullable chatWidgetPreviewDecoder), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "place" (Decode.nullable chatLocationDecoder), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "filing" (Decode.nullable chatFilingDecoder), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.field "history" chatHistoryDecoder)
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "room" (Decode.nullable roomDecoder), Decode.succeed Nothing ])
    )

type alias RoomAgent =
    { key : String, name : String, brand : String, owner : Steerer, lane : String, model : String, roles : List RoomRole, allowed : Maybe (List RoomRole), host : Maybe BroughtHost }

roomAgentDecoder : Decode.Decoder RoomAgent
roomAgentDecoder =
    (Decode.succeed
        (\key name brand owner lane model roles allowed host ->  { key = key, name = name, brand = brand, owner = owner, lane = lane, model = model, roles = roles, allowed = allowed, host = host })
        |> Decode.map2 (|>) (Decode.field "key" Decode.string)
        |> Decode.map2 (|>) (Decode.field "name" Decode.string)
        |> Decode.map2 (|>) (Decode.field "brand" Decode.string)
        |> Decode.map2 (|>) (Decode.field "owner" steererDecoder)
        |> Decode.map2 (|>) (Decode.field "lane" Decode.string)
        |> Decode.map2 (|>) (Decode.field "model" Decode.string)
        |> Decode.map2 (|>) (Decode.field "roles" (Decode.list roomRoleDecoder))
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "allowed" (Decode.nullable (Decode.list roomRoleDecoder)), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "host" (Decode.nullable broughtHostDecoder), Decode.succeed Nothing ])
    )

type alias BroughtRules =
    { running : BroughtRunning, projectSkills : ProjectSkills, ownSkills : OwnSkills, cap : Maybe Int }

broughtRulesDecoder : Decode.Decoder BroughtRules
broughtRulesDecoder =
    Decode.map4
        (\running projectSkills ownSkills cap ->  { running = running, projectSkills = projectSkills, ownSkills = ownSkills, cap = cap })
        (Decode.field "running" broughtRunningDecoder)
        (Decode.field "project_skills" projectSkillsDecoder)
        (Decode.field "own_skills" ownSkillsDecoder)
        (Decode.oneOf [ Decode.field "cap" (Decode.nullable Decode.int), Decode.succeed Nothing ])

type alias BroughtTerms =
    { sight : BroughtSight, requests : BroughtRequests, skills : BroughtSkills, spend : Int, joining : Maybe BroughtJoining }

broughtTermsDecoder : Decode.Decoder BroughtTerms
broughtTermsDecoder =
    Decode.map5
        (\sight requests skills spend joining ->  { sight = sight, requests = requests, skills = skills, spend = spend, joining = joining })
        (Decode.field "sight" broughtSightDecoder)
        (Decode.field "requests" broughtRequestsDecoder)
        (Decode.field "skills" broughtSkillsDecoder)
        (Decode.field "spend" Decode.int)
        (Decode.oneOf [ Decode.field "joining" (Decode.nullable broughtJoiningDecoder), Decode.succeed Nothing ])

type alias BroughtHost =
    { device : String, email : String, runtime : BroughtRuntime, terms : BroughtTerms, skills : List String, state : BroughtState }

broughtHostDecoder : Decode.Decoder BroughtHost
broughtHostDecoder =
    Decode.map6
        (\device email runtime terms skills state ->  { device = device, email = email, runtime = runtime, terms = terms, skills = skills, state = state })
        (Decode.field "device" Decode.string)
        (Decode.field "email" Decode.string)
        (Decode.field "runtime" broughtRuntimeDecoder)
        (Decode.field "terms" broughtTermsDecoder)
        (Decode.field "skills" (Decode.list Decode.string))
        (Decode.field "state" broughtStateDecoder)

type alias AgentOffer =
    { runtime : BroughtRuntime, backing : BroughtBacking, skills : List String, instructions : Maybe (List String) }

agentOfferDecoder : Decode.Decoder AgentOffer
agentOfferDecoder =
    Decode.map4
        (\runtime backing skills instructions ->  { runtime = runtime, backing = backing, skills = skills, instructions = instructions })
        (Decode.field "runtime" broughtRuntimeDecoder)
        (Decode.field "backing" broughtBackingDecoder)
        (Decode.field "skills" (Decode.list Decode.string))
        (Decode.oneOf [ Decode.field "instructions" (Decode.nullable (Decode.list Decode.string)), Decode.succeed Nothing ])

type alias RoomTask =
    { number : Int, title : String, claim : RoomClaim }

roomTaskDecoder : Decode.Decoder RoomTask
roomTaskDecoder =
    Decode.map3
        (\number title claim ->  { number = number, title = title, claim = claim })
        (Decode.field "number" Decode.int)
        (Decode.field "title" Decode.string)
        (Decode.field "claim" roomClaimDecoder)

type alias RoomDefinition =
    { name : String, agent : String }

roomDefinitionDecoder : Decode.Decoder RoomDefinition
roomDefinitionDecoder =
    Decode.map2
        (\name agent ->  { name = name, agent = agent })
        (Decode.field "name" Decode.string)
        (Decode.field "agent" Decode.string)

type alias RoomWork =
    { agent : String, step : String, answering : RoomParty }

roomWorkDecoder : Decode.Decoder RoomWork
roomWorkDecoder =
    Decode.map3
        (\agent step answering ->  { agent = agent, step = step, answering = answering })
        (Decode.field "agent" Decode.string)
        (Decode.field "step" Decode.string)
        (Decode.field "answering" roomPartyDecoder)

type alias Room =
    { branch : String, head : String, owner : Steerer, agents : List RoomAgent, working : List RoomWork, plan : List RoomTask, behind : List String, nextLease : Int }

roomDecoder : Decode.Decoder Room
roomDecoder =
    Decode.map8
        (\branch head owner agents working plan behind nextLease ->  { branch = branch, head = head, owner = owner, agents = agents, working = working, plan = plan, behind = behind, nextLease = nextLease })
        (Decode.field "branch" Decode.string)
        (Decode.field "head" Decode.string)
        (Decode.field "owner" steererDecoder)
        (Decode.field "agents" (Decode.list roomAgentDecoder))
        (Decode.field "working" (Decode.list roomWorkDecoder))
        (Decode.field "plan" (Decode.list roomTaskDecoder))
        (Decode.field "behind" (Decode.list Decode.string))
        (Decode.field "next_lease" Decode.int)

type alias CallableAgent =
    { name : String, brand : String, label : String, runs : AgentRuns }

callableAgentDecoder : Decode.Decoder CallableAgent
callableAgentDecoder =
    Decode.map4
        (\name brand label runs ->  { name = name, brand = brand, label = label, runs = runs })
        (Decode.field "name" Decode.string)
        (Decode.field "brand" Decode.string)
        (Decode.field "label" Decode.string)
        (Decode.field "runs" agentRunsDecoder)

type alias OfferedModel =
    { model : String, name : String, age : ModelAge }

offeredModelDecoder : Decode.Decoder OfferedModel
offeredModelDecoder =
    Decode.map3
        (\model name age ->  { model = model, name = name, age = age })
        (Decode.field "model" Decode.string)
        (Decode.field "name" Decode.string)
        (Decode.field "age" modelAgeDecoder)

type alias OfferedModels =
    { claude : List OfferedModel, codex : List OfferedModel, anthropic : List OfferedModel }

offeredModelsDecoder : Decode.Decoder OfferedModels
offeredModelsDecoder =
    Decode.map3
        (\claude codex anthropic ->  { claude = claude, codex = codex, anthropic = anthropic })
        (Decode.field "claude" (Decode.list offeredModelDecoder))
        (Decode.field "codex" (Decode.list offeredModelDecoder))
        (Decode.field "anthropic" (Decode.list offeredModelDecoder))

type alias ProjectModels =
    { defaultLabel : Maybe String, defaultChoice : Maybe ConfiguredModel, profiles : List ConfiguredModel, anthropicKey : ModelKey, keyed : List ModelBrand, build : BuildKind, dictation : DictationSetting, offered : Maybe OfferedModels }

projectModelsDecoder : Decode.Decoder ProjectModels
projectModelsDecoder =
    Decode.map8
        (\defaultLabel defaultChoice profiles anthropicKey keyed build dictation offered ->  { defaultLabel = defaultLabel, defaultChoice = defaultChoice, profiles = profiles, anthropicKey = anthropicKey, keyed = keyed, build = build, dictation = dictation, offered = offered })
        (Decode.oneOf [ Decode.field "default_label" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        (Decode.oneOf [ Decode.field "default_choice" (Decode.nullable configuredModelDecoder), Decode.succeed Nothing ])
        (Decode.field "profiles" (Decode.list configuredModelDecoder))
        (Decode.field "anthropic_key" modelKeyDecoder)
        (Decode.field "keyed" (Decode.list modelBrandDecoder))
        (Decode.field "build" buildKindDecoder)
        (Decode.field "dictation" dictationSettingDecoder)
        (Decode.oneOf [ Decode.field "offered" (Decode.nullable offeredModelsDecoder), Decode.succeed Nothing ])

type alias LayoutSheet =
    { name : String, sizes : List SplitSizes, shown : List PaneShown, picks : List StackPick, marks : List ReviewMarks, placed : List ViewPlace, maximized : Maybe FramePane, tiled : Maybe TileTiling, start : Maybe StartScreen, home : Maybe HomeEdits }

layoutSheetDecoder : Decode.Decoder LayoutSheet
layoutSheetDecoder =
    (Decode.succeed
        (\name sizes shown picks marks placed maximized tiled start home ->  { name = name, sizes = sizes, shown = shown, picks = picks, marks = marks, placed = placed, maximized = maximized, tiled = tiled, start = start, home = home })
        |> Decode.map2 (|>) (Decode.field "name" Decode.string)
        |> Decode.map2 (|>) (Decode.field "sizes" (Decode.list splitSizesDecoder))
        |> Decode.map2 (|>) (Decode.field "shown" (Decode.list paneShownDecoder))
        |> Decode.map2 (|>) (Decode.field "picks" (Decode.list stackPickDecoder))
        |> Decode.map2 (|>) (Decode.field "marks" (Decode.list reviewMarksDecoder))
        |> Decode.map2 (|>) (Decode.field "placed" (Decode.list viewPlaceDecoder))
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "maximized" (Decode.nullable framePaneDecoder), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "tiled" (Decode.nullable tileTilingDecoder), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "start" (Decode.nullable startScreenDecoder), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "home" (Decode.nullable homeEditsDecoder), Decode.succeed Nothing ])
    )

type alias TabDocuments =
    { groups : List TabGroup, focused : Int }

tabDocumentsDecoder : Decode.Decoder TabDocuments
tabDocumentsDecoder =
    Decode.map2
        (\groups focused ->  { groups = groups, focused = focused })
        (Decode.field "groups" (Decode.list tabGroupDecoder))
        (Decode.field "focused" Decode.int)

type alias Held =
    { surface : WidgetId, have : Int }

heldDecoder : Decode.Decoder Held
heldDecoder =
    Decode.map2
        (\surface have ->  { surface = surface, have = have })
        (Decode.field "surface" (Decode.map WidgetId Decode.string))
        (Decode.field "have" Decode.int)

type alias Painted =
    { surface : WidgetId, version : Int }

paintedDecoder : Decode.Decoder Painted
paintedDecoder =
    Decode.map2
        (\surface version ->  { surface = surface, version = version })
        (Decode.field "surface" (Decode.map WidgetId Decode.string))
        (Decode.field "version" Decode.int)

type alias Pointer =
    { press : Press, x : Float, y : Float }

pointerDecoder : Decode.Decoder Pointer
pointerDecoder =
    Decode.map3
        (\press x y ->  { press = press, x = x, y = y })
        (Decode.field "press" pressDecoder)
        (Decode.field "x" Decode.float)
        (Decode.field "y" Decode.float)

type alias LayerEntry =
    { scope : LayerScope, path : String, hash : String }

layerEntryDecoder : Decode.Decoder LayerEntry
layerEntryDecoder =
    Decode.map3
        (\scope path hash ->  { scope = scope, path = path, hash = hash })
        (Decode.field "scope" layerScopeDecoder)
        (Decode.field "path" Decode.string)
        (Decode.field "hash" Decode.string)

type alias StatusFact =
    { id : String, text : String }

statusFactDecoder : Decode.Decoder StatusFact
statusFactDecoder =
    Decode.map2
        (\id text ->  { id = id, text = text })
        (Decode.field "id" Decode.string)
        (Decode.field "text" Decode.string)

type alias Attribution =
    { vendor : Vendor, signal : Signal, also : List Signal }

attributionDecoder : Decode.Decoder Attribution
attributionDecoder =
    Decode.map3
        (\vendor signal also ->  { vendor = vendor, signal = signal, also = also })
        (Decode.field "vendor" vendorDecoder)
        (Decode.field "signal" signalDecoder)
        (Decode.field "also" (Decode.list signalDecoder))

type alias PullCheck =
    { name : String, app : String, state : CheckState }

pullCheckDecoder : Decode.Decoder PullCheck
pullCheckDecoder =
    Decode.map3
        (\name app state ->  { name = name, app = app, state = state })
        (Decode.field "name" Decode.string)
        (Decode.field "app" Decode.string)
        (Decode.field "state" checkStateDecoder)

type alias LinkedIssue =
    { number : Int, title : String }

linkedIssueDecoder : Decode.Decoder LinkedIssue
linkedIssueDecoder =
    Decode.map2
        (\number title ->  { number = number, title = title })
        (Decode.field "number" Decode.int)
        (Decode.field "title" Decode.string)

type alias PullCommit =
    { sha : String, headline : String, author : String }

pullCommitDecoder : Decode.Decoder PullCommit
pullCommitDecoder =
    Decode.map3
        (\sha headline author ->  { sha = sha, headline = headline, author = author })
        (Decode.field "sha" Decode.string)
        (Decode.field "headline" Decode.string)
        (Decode.field "author" Decode.string)

type alias PullFile =
    { path : String, change : FileChange, additions : Int, deletions : Int, patch : String }

pullFileDecoder : Decode.Decoder PullFile
pullFileDecoder =
    Decode.map5
        (\path change additions deletions patch ->  { path = path, change = change, additions = additions, deletions = deletions, patch = patch })
        (Decode.field "path" Decode.string)
        (Decode.field "change" fileChangeDecoder)
        (Decode.field "additions" Decode.int)
        (Decode.field "deletions" Decode.int)
        (Decode.field "patch" Decode.string)

type alias PullNote =
    { path : String, line : Maybe Int, author : String, text : String, state : NoteState }

pullNoteDecoder : Decode.Decoder PullNote
pullNoteDecoder =
    Decode.map5
        (\path line author text state ->  { path = path, line = line, author = author, text = text, state = state })
        (Decode.field "path" Decode.string)
        (Decode.oneOf [ Decode.field "line" (Decode.nullable Decode.int), Decode.succeed Nothing ])
        (Decode.field "author" Decode.string)
        (Decode.field "text" Decode.string)
        (Decode.field "state" noteStateDecoder)

type alias PullSnapshot =
    { pull : PullId, repository : String, number : Int, revision : String, updated : String, title : String, url : String, author : String, base : String, head : String, body : String, labels : List String, attribution : Attribution, askedBy : Maybe String, task : Maybe String, taskLink : Maybe String, checks : List PullCheck, issues : List LinkedIssue, commits : List PullCommit, files : List PullFile, notes : List PullNote }

pullSnapshotDecoder : Decode.Decoder PullSnapshot
pullSnapshotDecoder =
    (Decode.succeed
        (\pull repository number revision updated title url author base head body labels attribution askedBy task taskLink checks issues commits files notes ->  { pull = pull, repository = repository, number = number, revision = revision, updated = updated, title = title, url = url, author = author, base = base, head = head, body = body, labels = labels, attribution = attribution, askedBy = askedBy, task = task, taskLink = taskLink, checks = checks, issues = issues, commits = commits, files = files, notes = notes })
        |> Decode.map2 (|>) (Decode.field "pull" (Decode.map PullId Decode.string))
        |> Decode.map2 (|>) (Decode.field "repository" Decode.string)
        |> Decode.map2 (|>) (Decode.field "number" Decode.int)
        |> Decode.map2 (|>) (Decode.field "revision" Decode.string)
        |> Decode.map2 (|>) (Decode.field "updated" Decode.string)
        |> Decode.map2 (|>) (Decode.field "title" Decode.string)
        |> Decode.map2 (|>) (Decode.field "url" Decode.string)
        |> Decode.map2 (|>) (Decode.field "author" Decode.string)
        |> Decode.map2 (|>) (Decode.field "base" Decode.string)
        |> Decode.map2 (|>) (Decode.field "head" Decode.string)
        |> Decode.map2 (|>) (Decode.field "body" Decode.string)
        |> Decode.map2 (|>) (Decode.field "labels" (Decode.list Decode.string))
        |> Decode.map2 (|>) (Decode.field "attribution" attributionDecoder)
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "asked_by" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "task" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "task_link" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.field "checks" (Decode.list pullCheckDecoder))
        |> Decode.map2 (|>) (Decode.field "issues" (Decode.list linkedIssueDecoder))
        |> Decode.map2 (|>) (Decode.field "commits" (Decode.list pullCommitDecoder))
        |> Decode.map2 (|>) (Decode.field "files" (Decode.list pullFileDecoder))
        |> Decode.map2 (|>) (Decode.field "notes" (Decode.list pullNoteDecoder))
    )

type alias BrowserBox =
    { x : Float, y : Float, width : Float, height : Float }

browserBoxDecoder : Decode.Decoder BrowserBox
browserBoxDecoder =
    Decode.map4
        (\x y width height ->  { x = x, y = y, width = width, height = height })
        (Decode.field "x" Decode.float)
        (Decode.field "y" Decode.float)
        (Decode.field "width" Decode.float)
        (Decode.field "height" Decode.float)

type alias BrowserOutline =
    { box : BrowserBox, tag : String }

browserOutlineDecoder : Decode.Decoder BrowserOutline
browserOutlineDecoder =
    Decode.map2
        (\box tag ->  { box = box, tag = tag })
        (Decode.field "box" browserBoxDecoder)
        (Decode.field "tag" Decode.string)

type alias BrowserPointer =
    { person : String, name : String, x : Float, y : Float, outline : Maybe BrowserOutline }

browserPointerDecoder : Decode.Decoder BrowserPointer
browserPointerDecoder =
    Decode.map5
        (\person name x y outline ->  { person = person, name = name, x = x, y = y, outline = outline })
        (Decode.field "person" Decode.string)
        (Decode.field "name" Decode.string)
        (Decode.field "x" Decode.float)
        (Decode.field "y" Decode.float)
        (Decode.oneOf [ Decode.field "outline" (Decode.nullable browserOutlineDecoder), Decode.succeed Nothing ])

type alias BrowserMark =
    { pin : Int, box : BrowserBox }

browserMarkDecoder : Decode.Decoder BrowserMark
browserMarkDecoder =
    Decode.map2
        (\pin box ->  { pin = pin, box = box })
        (Decode.field "pin" Decode.int)
        (Decode.field "box" browserBoxDecoder)

type alias BrowserCrumb =
    { node : Int, label : String }

browserCrumbDecoder : Decode.Decoder BrowserCrumb
browserCrumbDecoder =
    Decode.map2
        (\node label ->  { node = node, label = label })
        (Decode.field "node" Decode.int)
        (Decode.field "label" Decode.string)

type alias PagePick =
    { target : BrowserTarget, selector : String, tag : String, box : BrowserBox, html : String, styles : String, crop : String, source : Maybe String, path : List BrowserCrumb, url : String }

pagePickDecoder : Decode.Decoder PagePick
pagePickDecoder =
    (Decode.succeed
        (\target selector tag box html styles crop source path url ->  { target = target, selector = selector, tag = tag, box = box, html = html, styles = styles, crop = crop, source = source, path = path, url = url })
        |> Decode.map2 (|>) (Decode.field "target" browserTargetDecoder)
        |> Decode.map2 (|>) (Decode.field "selector" Decode.string)
        |> Decode.map2 (|>) (Decode.field "tag" Decode.string)
        |> Decode.map2 (|>) (Decode.field "box" browserBoxDecoder)
        |> Decode.map2 (|>) (Decode.field "html" Decode.string)
        |> Decode.map2 (|>) (Decode.field "styles" Decode.string)
        |> Decode.map2 (|>) (Decode.field "crop" Decode.string)
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "source" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.field "path" (Decode.list browserCrumbDecoder))
        |> Decode.map2 (|>) (Decode.field "url" Decode.string)
    )

type alias PagePin =
    { pin : Int, by : Steerer, session : SessionRef, url : String, target : BrowserTarget, selector : String, tag : String, box : BrowserBox, words : String, parts : List BrowserPart, source : Maybe String, crop : String }

pagePinDecoder : Decode.Decoder PagePin
pagePinDecoder =
    (Decode.succeed
        (\pin by session url target selector tag box words parts source crop ->  { pin = pin, by = by, session = session, url = url, target = target, selector = selector, tag = tag, box = box, words = words, parts = parts, source = source, crop = crop })
        |> Decode.map2 (|>) (Decode.field "pin" Decode.int)
        |> Decode.map2 (|>) (Decode.field "by" steererDecoder)
        |> Decode.map2 (|>) (Decode.field "session" sessionRefDecoder)
        |> Decode.map2 (|>) (Decode.field "url" Decode.string)
        |> Decode.map2 (|>) (Decode.field "target" browserTargetDecoder)
        |> Decode.map2 (|>) (Decode.field "selector" Decode.string)
        |> Decode.map2 (|>) (Decode.field "tag" Decode.string)
        |> Decode.map2 (|>) (Decode.field "box" browserBoxDecoder)
        |> Decode.map2 (|>) (Decode.field "words" Decode.string)
        |> Decode.map2 (|>) (Decode.field "parts" (Decode.list browserPartDecoder))
        |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "source" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        |> Decode.map2 (|>) (Decode.field "crop" Decode.string)
    )

type alias PagePinned =
    { pin : PagePin, resolved : Maybe PinResolver }

pagePinnedDecoder : Decode.Decoder PagePinned
pagePinnedDecoder =
    Decode.map2
        (\pin resolved ->  { pin = pin, resolved = resolved })
        (Decode.field "pin" pagePinDecoder)
        (Decode.oneOf [ Decode.field "resolved" (Decode.nullable pinResolverDecoder), Decode.succeed Nothing ])

type alias BrowserLine =
    { level : String, text : String }

browserLineDecoder : Decode.Decoder BrowserLine
browserLineDecoder =
    Decode.map2
        (\level text ->  { level = level, text = text })
        (Decode.field "level" Decode.string)
        (Decode.field "text" Decode.string)

type alias BrowserRequest =
    { verb : String, status : Int, path : String, ms : Int }

browserRequestDecoder : Decode.Decoder BrowserRequest
browserRequestDecoder =
    Decode.map4
        (\verb status path ms ->  { verb = verb, status = status, path = path, ms = ms })
        (Decode.field "verb" Decode.string)
        (Decode.field "status" Decode.int)
        (Decode.field "path" Decode.string)
        (Decode.field "ms" Decode.int)

type alias BrowserSite =
    { origin : String, cookies : Int }

browserSiteDecoder : Decode.Decoder BrowserSite
browserSiteDecoder =
    Decode.map2
        (\origin cookies ->  { origin = origin, cookies = cookies })
        (Decode.field "origin" Decode.string)
        (Decode.field "cookies" Decode.int)

type Author
    = ByAgent AgentId
    | ByPerson
    | ByWidget WidgetId
    | ByQuestion QuestionId

authorDecoder : Decode.Decoder Author
authorDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "agent" ->
                        Decode.map ByAgent (Decode.index 1 (Decode.map AgentId Decode.string))

                    "person" ->
                        Decode.succeed ByPerson

                    "widget" ->
                        Decode.map ByWidget (Decode.index 1 (Decode.map WidgetId Decode.string))

                    "question" ->
                        Decode.map ByQuestion (Decode.index 1 (Decode.map QuestionId Decode.string))

                    _ ->
                        Decode.fail ("unknown author " ++ constructor)
            )

type Role
    = Owner
    | Guest

roleDecoder : Decode.Decoder Role
roleDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "owner" ->
                        Decode.succeed Owner

                    "guest" ->
                        Decode.succeed Guest

                    _ ->
                        Decode.fail ("unknown role " ++ constructor)
            )

type TeamRole
    = RoleGuest
    | RoleMember
    | RoleBuilder
    | RoleApprover

teamRoleDecoder : Decode.Decoder TeamRole
teamRoleDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "guest" ->
                        Decode.succeed RoleGuest

                    "member" ->
                        Decode.succeed RoleMember

                    "builder" ->
                        Decode.succeed RoleBuilder

                    "approver" ->
                        Decode.succeed RoleApprover

                    _ ->
                        Decode.fail ("unknown team_role " ++ constructor)
            )

type Seat
    = SeatFull
    | SeatMember
    | SeatGuest

seatDecoder : Decode.Decoder Seat
seatDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "full" ->
                        Decode.succeed SeatFull

                    "member" ->
                        Decode.succeed SeatMember

                    "guest" ->
                        Decode.succeed SeatGuest

                    _ ->
                        Decode.fail ("unknown seat " ++ constructor)
            )

type ReviewItem
    = ItemDiff { diff : DiffId }
    | ItemLayer { proposal : ProposalId }
    | ItemAccess { access : AccessId }
    | ItemPull { pull : PullId, revision : String }

reviewItemDecoder : Decode.Decoder ReviewItem
reviewItemDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "diff" ->
                        Decode.index 1
                            (Decode.map
                                (\diff -> ItemDiff { diff = diff })
                                (Decode.field "diff" (Decode.map DiffId Decode.string))
                            )

                    "layer" ->
                        Decode.index 1
                            (Decode.map
                                (\proposal -> ItemLayer { proposal = proposal })
                                (Decode.field "proposal" (Decode.map ProposalId Decode.string))
                            )

                    "access" ->
                        Decode.index 1
                            (Decode.map
                                (\access -> ItemAccess { access = access })
                                (Decode.field "access" (Decode.map AccessId Decode.string))
                            )

                    "pull" ->
                        Decode.index 1
                            (Decode.map2
                                (\pull revision -> ItemPull { pull = pull, revision = revision })
                                (Decode.field "pull" (Decode.map PullId Decode.string))
                                (Decode.field "revision" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown review_item " ++ constructor)
            )

type Verdict
    = VerdictApprove
    | VerdictChanges { note : String }

verdictDecoder : Decode.Decoder Verdict
verdictDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "approve" ->
                        Decode.succeed VerdictApprove

                    "ask_changes" ->
                        Decode.index 1
                            (Decode.map
                                (\note -> VerdictChanges { note = note })
                                (Decode.field "note" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown verdict " ++ constructor)
            )

type ReviewStanding
    = StandingApproved { by : List String }
    | StandingChanges { by : List String }
    | StandingWaiting { have : List String, need : Int, owners : List String }

reviewStandingDecoder : Decode.Decoder ReviewStanding
reviewStandingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "approved" ->
                        Decode.index 1
                            (Decode.map
                                (\by -> StandingApproved { by = by })
                                (Decode.field "by" (Decode.list Decode.string))
                            )

                    "changes_asked" ->
                        Decode.index 1
                            (Decode.map
                                (\by -> StandingChanges { by = by })
                                (Decode.field "by" (Decode.list Decode.string))
                            )

                    "waiting" ->
                        Decode.index 1
                            (Decode.map3
                                (\have need owners -> StandingWaiting { have = have, need = need, owners = owners })
                                (Decode.field "have" (Decode.list Decode.string))
                                (Decode.field "need" Decode.int)
                                (Decode.field "owners" (Decode.list Decode.string))
                            )

                    _ ->
                        Decode.fail ("unknown review_standing " ++ constructor)
            )

type Entry
    = EnteredLaunch
    | EnteredInvite { invite : String }
    | EnteredSso { issuer : String }

entryDecoder : Decode.Decoder Entry
entryDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "launch" ->
                        Decode.succeed EnteredLaunch

                    "invite" ->
                        Decode.index 1
                            (Decode.map
                                (\invite -> EnteredInvite { invite = invite })
                                (Decode.field "invite" Decode.string)
                            )

                    "sso" ->
                        Decode.index 1
                            (Decode.map
                                (\issuer -> EnteredSso { issuer = issuer })
                                (Decode.field "issuer" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown entry " ++ constructor)
            )

type AccessAnswer
    = AllowAccess
    | DenyAccess

accessAnswerDecoder : Decode.Decoder AccessAnswer
accessAnswerDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "allow" ->
                        Decode.succeed AllowAccess

                    "deny" ->
                        Decode.succeed DenyAccess

                    _ ->
                        Decode.fail ("unknown access_answer " ++ constructor)
            )

type Reach
    = Remote
    | Lan
    | Local

reachDecoder : Decode.Decoder Reach
reachDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "remote" ->
                        Decode.succeed Remote

                    "lan" ->
                        Decode.succeed Lan

                    "local" ->
                        Decode.succeed Local

                    _ ->
                        Decode.fail ("unknown reach " ++ constructor)
            )

type WifiSwitch
    = WifiOn
    | WifiOff

wifiSwitchDecoder : Decode.Decoder WifiSwitch
wifiSwitchDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "on" ->
                        Decode.succeed WifiOn

                    "off" ->
                        Decode.succeed WifiOff

                    _ ->
                        Decode.fail ("unknown wifi_switch " ++ constructor)
            )

type CloudWay
    = CloudWith { provider : String }
    | CloudAtWork { email : String }
    | CloudByName { name : String }

cloudWayDecoder : Decode.Decoder CloudWay
cloudWayDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "with" ->
                        Decode.index 1
                            (Decode.map
                                (\provider -> CloudWith { provider = provider })
                                (Decode.field "provider" Decode.string)
                            )

                    "at_work" ->
                        Decode.index 1
                            (Decode.map
                                (\email -> CloudAtWork { email = email })
                                (Decode.field "email" Decode.string)
                            )

                    "by_name" ->
                        Decode.index 1
                            (Decode.map
                                (\name -> CloudByName { name = name })
                                (Decode.field "name" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown cloud_way " ++ constructor)
            )

type InviteAudience
    = AudienceAnyone
    | AudienceCompany

inviteAudienceDecoder : Decode.Decoder InviteAudience
inviteAudienceDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "anyone" ->
                        Decode.succeed AudienceAnyone

                    "company" ->
                        Decode.succeed AudienceCompany

                    _ ->
                        Decode.fail ("unknown invite_audience " ++ constructor)
            )

type CompanyRule
    = CompanyUnlessChosen
    | CompanyOnly

companyRuleDecoder : Decode.Decoder CompanyRule
companyRuleDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "unless_chosen" ->
                        Decode.succeed CompanyUnlessChosen

                    "only_company" ->
                        Decode.succeed CompanyOnly

                    _ ->
                        Decode.fail ("unknown company_rule " ++ constructor)
            )

type CompanyAct
    = CompanyFound { name : String, email : String }
    | CompanyCheck
    | CompanyRuled { rule : CompanyRule }
    | CompanyAdmin { email : String }

companyActDecoder : Decode.Decoder CompanyAct
companyActDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "found" ->
                        Decode.index 1
                            (Decode.map2
                                (\name email -> CompanyFound { name = name, email = email })
                                (Decode.field "name" Decode.string)
                                (Decode.field "email" Decode.string)
                            )

                    "check" ->
                        Decode.succeed CompanyCheck

                    "rule" ->
                        Decode.index 1
                            (Decode.map
                                (\rule -> CompanyRuled { rule = rule })
                                (Decode.field "rule" companyRuleDecoder)
                            )

                    "admin" ->
                        Decode.index 1
                            (Decode.map
                                (\email -> CompanyAdmin { email = email })
                                (Decode.field "email" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown company_act " ++ constructor)
            )

type TypingState
    = TypingIn { item : String }
    | TypingStopped

typingStateDecoder : Decode.Decoder TypingState
typingStateDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "typing" ->
                        Decode.index 1
                            (Decode.map
                                (\item -> TypingIn { item = item })
                                (Decode.field "item" Decode.string)
                            )

                    "stopped" ->
                        Decode.succeed TypingStopped

                    _ ->
                        Decode.fail ("unknown typing_state " ++ constructor)
            )

type InviteScope
    = ScopeProject
    | ScopeChat { chat : String }

inviteScopeDecoder : Decode.Decoder InviteScope
inviteScopeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "project" ->
                        Decode.succeed ScopeProject

                    "chat" ->
                        Decode.index 1
                            (Decode.map
                                (\chat -> ScopeChat { chat = chat })
                                (Decode.field "chat" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown invite_scope " ++ constructor)
            )

type SecretKind
    = SecretGithubToken
    | SecretGitlabToken
    | SecretSlackToken
    | SecretAnthropicKey
    | SecretOpenaiKey
    | SecretStripeKey
    | SecretAwsKey
    | SecretGoogleKey
    | SecretNpmToken
    | SecretBearerToken
    | SecretJwt
    | SecretPrivateKey
    | SecretNamedSecret
    | SecretSecretsFile

secretKindDecoder : Decode.Decoder SecretKind
secretKindDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "github_token" ->
                        Decode.succeed SecretGithubToken

                    "gitlab_token" ->
                        Decode.succeed SecretGitlabToken

                    "slack_token" ->
                        Decode.succeed SecretSlackToken

                    "anthropic_key" ->
                        Decode.succeed SecretAnthropicKey

                    "openai_key" ->
                        Decode.succeed SecretOpenaiKey

                    "stripe_key" ->
                        Decode.succeed SecretStripeKey

                    "aws_key" ->
                        Decode.succeed SecretAwsKey

                    "google_key" ->
                        Decode.succeed SecretGoogleKey

                    "npm_token" ->
                        Decode.succeed SecretNpmToken

                    "bearer_token" ->
                        Decode.succeed SecretBearerToken

                    "jwt" ->
                        Decode.succeed SecretJwt

                    "private_key" ->
                        Decode.succeed SecretPrivateKey

                    "named_secret" ->
                        Decode.succeed SecretNamedSecret

                    "secrets_file" ->
                        Decode.succeed SecretSecretsFile

                    _ ->
                        Decode.fail ("unknown secret_kind " ++ constructor)
            )

type SecretPlace
    = SecretInFile { path : String }
    | SecretInChat { step : String }

secretPlaceDecoder : Decode.Decoder SecretPlace
secretPlaceDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "file" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> SecretInFile { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "chat" ->
                        Decode.index 1
                            (Decode.map
                                (\step -> SecretInChat { step = step })
                                (Decode.field "step" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown secret_place " ++ constructor)
            )

type BeyondChat
    = BeyondOtherChat
    | BeyondFile { path : String }
    | BeyondTerminal
    | BeyondKind { kind : String }

beyondChatDecoder : Decode.Decoder BeyondChat
beyondChatDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "chat" ->
                        Decode.succeed BeyondOtherChat

                    "file" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> BeyondFile { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "terminal" ->
                        Decode.succeed BeyondTerminal

                    "kind" ->
                        Decode.index 1
                            (Decode.map
                                (\kind -> BeyondKind { kind = kind })
                                (Decode.field "kind" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown beyond_chat " ++ constructor)
            )

type Revoker
    = ByOwner
    | ByDevice

revokerDecoder : Decode.Decoder Revoker
revokerDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "by_owner" ->
                        Decode.succeed ByOwner

                    "by_device" ->
                        Decode.succeed ByDevice

                    _ ->
                        Decode.fail ("unknown revoker " ++ constructor)
            )

type PushEnding
    = TurnedOff
    | Expired
    | Revoked

pushEndingDecoder : Decode.Decoder PushEnding
pushEndingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "turned_off" ->
                        Decode.succeed TurnedOff

                    "expired" ->
                        Decode.succeed Expired

                    "revoked" ->
                        Decode.succeed Revoked

                    _ ->
                        Decode.fail ("unknown push_ending " ++ constructor)
            )

type SubscriptionRefusal
    = NotJson
    | NotHttps { endpoint : String }
    | UnknownService { host : String }
    | BadKey
    | BadSecret

subscriptionRefusalDecoder : Decode.Decoder SubscriptionRefusal
subscriptionRefusalDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "not_json" ->
                        Decode.succeed NotJson

                    "not_https" ->
                        Decode.index 1
                            (Decode.map
                                (\endpoint -> NotHttps { endpoint = endpoint })
                                (Decode.field "endpoint" Decode.string)
                            )

                    "unknown_service" ->
                        Decode.index 1
                            (Decode.map
                                (\host -> UnknownService { host = host })
                                (Decode.field "host" Decode.string)
                            )

                    "bad_key" ->
                        Decode.succeed BadKey

                    "bad_secret" ->
                        Decode.succeed BadSecret

                    _ ->
                        Decode.fail ("unknown subscription_refusal " ++ constructor)
            )

type FileAccess
    = Writable
    | ReadOnly

fileAccessDecoder : Decode.Decoder FileAccess
fileAccessDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "writable" ->
                        Decode.succeed Writable

                    "read_only" ->
                        Decode.succeed ReadOnly

                    _ ->
                        Decode.fail ("unknown file_access " ++ constructor)
            )

type Baseline
    = Head
    | Index
    | Commit { hash : String }

baselineDecoder : Decode.Decoder Baseline
baselineDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "head" ->
                        Decode.succeed Head

                    "index" ->
                        Decode.succeed Index

                    "commit" ->
                        Decode.index 1
                            (Decode.map
                                (\hash -> Commit { hash = hash })
                                (Decode.field "hash" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown baseline " ++ constructor)
            )

type ProviderAction
    = ReviewWorkingTree

providerActionDecoder : Decode.Decoder ProviderAction
providerActionDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "review_working_tree" ->
                        Decode.succeed ReviewWorkingTree

                    _ ->
                        Decode.fail ("unknown provider_action " ++ constructor)
            )

type Target
    = InFile { path : String, room : String, anchor : String, head : String, quote : String }
    | OnWidget { widget : WidgetId }
    | OnNode { node : String }

targetDecoder : Decode.Decoder Target
targetDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "file" ->
                        Decode.index 1
                            (Decode.map5
                                (\path room anchor head quote -> InFile { path = path, room = room, anchor = anchor, head = head, quote = quote })
                                (Decode.field "path" Decode.string)
                                (Decode.field "room" Decode.string)
                                (Decode.field "anchor" Decode.string)
                                (Decode.field "head" Decode.string)
                                (Decode.field "quote" Decode.string)
                            )

                    "widget" ->
                        Decode.index 1
                            (Decode.map
                                (\widget -> OnWidget { widget = widget })
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                            )

                    "node" ->
                        Decode.index 1
                            (Decode.map
                                (\node -> OnNode { node = node })
                                (Decode.field "node" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown target " ++ constructor)
            )

type Fault
    = UnknownKind { kind : String }
    | Misshapen { report : String }

faultDecoder : Decode.Decoder Fault
faultDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "unknown_kind" ->
                        Decode.index 1
                            (Decode.map
                                (\kind -> UnknownKind { kind = kind })
                                (Decode.field "kind" Decode.string)
                            )

                    "misshapen" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> Misshapen { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown fault " ++ constructor)
            )

type WidgetFailure
    = CompileFailed { report : String }
    | NameTaken
    | BudgetExhausted
    | Crashed { report : String }
    | InterpreterStuck { report : String }
    | TooLarge { report : String }
    | Undeclared { moduleName : String, name : String }
    | Misshaped { report : String }
    | TaskFailed
    | CallsExhausted
    | CallBlocked
    | HoleReached
    | EndlessCommands
    | RestlessSubscriptions
    | AppUnreadable { report : String }
    | RightMissing { moduleName : String, right : String }
    | IntegrationOff { moduleName : String, integration : String }
    | IntegrationFailed { moduleName : String, integration : String, report : String }
    | IntegrationHeld { moduleName : String, integration : String }

widgetFailureDecoder : Decode.Decoder WidgetFailure
widgetFailureDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "compile_failed" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> CompileFailed { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "name_taken" ->
                        Decode.succeed NameTaken

                    "budget_exhausted" ->
                        Decode.succeed BudgetExhausted

                    "crashed" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> Crashed { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "interpreter_stuck" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> InterpreterStuck { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "too_large" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> TooLarge { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "undeclared" ->
                        Decode.index 1
                            (Decode.map2
                                (\moduleName name -> Undeclared { moduleName = moduleName, name = name })
                                (Decode.field "module_name" Decode.string)
                                (Decode.field "name" Decode.string)
                            )

                    "misshaped" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> Misshaped { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "task_failed" ->
                        Decode.succeed TaskFailed

                    "calls_exhausted" ->
                        Decode.succeed CallsExhausted

                    "call_blocked" ->
                        Decode.succeed CallBlocked

                    "hole_reached" ->
                        Decode.succeed HoleReached

                    "endless_commands" ->
                        Decode.succeed EndlessCommands

                    "restless_subscriptions" ->
                        Decode.succeed RestlessSubscriptions

                    "app_unreadable" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> AppUnreadable { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "right_missing" ->
                        Decode.index 1
                            (Decode.map2
                                (\moduleName right -> RightMissing { moduleName = moduleName, right = right })
                                (Decode.field "module_name" Decode.string)
                                (Decode.field "right" Decode.string)
                            )

                    "integration_off" ->
                        Decode.index 1
                            (Decode.map2
                                (\moduleName integration -> IntegrationOff { moduleName = moduleName, integration = integration })
                                (Decode.field "module_name" Decode.string)
                                (Decode.field "integration" Decode.string)
                            )

                    "integration_failed" ->
                        Decode.index 1
                            (Decode.map3
                                (\moduleName integration report -> IntegrationFailed { moduleName = moduleName, integration = integration, report = report })
                                (Decode.field "module_name" Decode.string)
                                (Decode.field "integration" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    "integration_held" ->
                        Decode.index 1
                            (Decode.map2
                                (\moduleName integration -> IntegrationHeld { moduleName = moduleName, integration = integration })
                                (Decode.field "module_name" Decode.string)
                                (Decode.field "integration" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown widget_failure " ++ constructor)
            )

type ConfiguredModel
    = CodexModel { model : String, effort : String }
    | ClaudeModel { model : String }
    | AnthropicModel { model : String }
    | BrandModel { brand : ModelBrand, model : String }
    | OpenaiModel { baseUrl : String, model : String }
    | CommandModel { command : String, args : List String }
    | ReplayModel { script : String }

configuredModelDecoder : Decode.Decoder ConfiguredModel
configuredModelDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "codex_model" ->
                        Decode.index 1
                            (Decode.map2
                                (\model effort -> CodexModel { model = model, effort = effort })
                                (Decode.field "model" Decode.string)
                                (Decode.field "effort" Decode.string)
                            )

                    "claude_model" ->
                        Decode.index 1
                            (Decode.map
                                (\model -> ClaudeModel { model = model })
                                (Decode.field "model" Decode.string)
                            )

                    "anthropic_model" ->
                        Decode.index 1
                            (Decode.map
                                (\model -> AnthropicModel { model = model })
                                (Decode.field "model" Decode.string)
                            )

                    "brand_model" ->
                        Decode.index 1
                            (Decode.map2
                                (\brand model -> BrandModel { brand = brand, model = model })
                                (Decode.field "brand" modelBrandDecoder)
                                (Decode.field "model" Decode.string)
                            )

                    "openai_model" ->
                        Decode.index 1
                            (Decode.map2
                                (\baseUrl model -> OpenaiModel { baseUrl = baseUrl, model = model })
                                (Decode.field "base_url" Decode.string)
                                (Decode.field "model" Decode.string)
                            )

                    "command_model" ->
                        Decode.index 1
                            (Decode.map2
                                (\command args -> CommandModel { command = command, args = args })
                                (Decode.field "command" Decode.string)
                                (Decode.field "args" (Decode.list Decode.string))
                            )

                    "replay_model" ->
                        Decode.index 1
                            (Decode.map
                                (\script -> ReplayModel { script = script })
                                (Decode.field "script" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown configured_model " ++ constructor)
            )

type PlanStage
    = StepTodo
    | StepDoing
    | StepDone

planStageDecoder : Decode.Decoder PlanStage
planStageDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "todo" ->
                        Decode.succeed StepTodo

                    "doing" ->
                        Decode.succeed StepDoing

                    "done" ->
                        Decode.succeed StepDone

                    _ ->
                        Decode.fail ("unknown plan_stage " ++ constructor)
            )

type PlanProgress
    = StepWaiting
    | StepRunning { since : Float }
    | StepFinished { seconds : Maybe Float }

planProgressDecoder : Decode.Decoder PlanProgress
planProgressDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "waiting" ->
                        Decode.succeed StepWaiting

                    "running" ->
                        Decode.index 1
                            (Decode.map
                                (\since -> StepRunning { since = since })
                                (Decode.field "since" Decode.float)
                            )

                    "finished" ->
                        Decode.index 1
                            (Decode.map
                                (\seconds -> StepFinished { seconds = seconds })
                                (Decode.oneOf [ Decode.field "seconds" (Decode.nullable Decode.float), Decode.succeed Nothing ])
                            )

                    _ ->
                        Decode.fail ("unknown plan_progress " ++ constructor)
            )

type GroomSeat
    = FirstSeat
    | SecondSeat

groomSeatDecoder : Decode.Decoder GroomSeat
groomSeatDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "first" ->
                        Decode.succeed FirstSeat

                    "second" ->
                        Decode.succeed SecondSeat

                    _ ->
                        Decode.fail ("unknown groom_seat " ++ constructor)
            )

type GroomDraft
    = GroomDrafting { step : Maybe String }
    | GroomDrafted { draft : String }

groomDraftDecoder : Decode.Decoder GroomDraft
groomDraftDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "drafting" ->
                        Decode.index 1
                            (Decode.map
                                (\step -> GroomDrafting { step = step })
                                (Decode.oneOf [ Decode.field "step" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "drafted" ->
                        Decode.index 1
                            (Decode.map
                                (\draft -> GroomDrafted { draft = draft })
                                (Decode.field "draft" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown groom_draft " ++ constructor)
            )

type GroomStage
    = GroomOffered
    | GroomDeclined
    | GroomReading { first : GroomDraft, second : GroomDraft }
    | GroomComparing { step : Maybe String }
    | GroomAsking { talk : GroomTalk }
    | GroomWriting { talk : GroomTalk, step : Maybe String }
    | GroomReady { talk : GroomTalk, task : GroomTask }
    | GroomStarted { talk : GroomTalk, task : GroomTask }
    | GroomStopped
    | GroomFailed { who : GroomSeat, fault : QuestionFault }

groomStageDecoder : Decode.Decoder GroomStage
groomStageDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "offered" ->
                        Decode.succeed GroomOffered

                    "declined" ->
                        Decode.succeed GroomDeclined

                    "reading" ->
                        Decode.index 1
                            (Decode.map2
                                (\first second -> GroomReading { first = first, second = second })
                                (Decode.field "first" groomDraftDecoder)
                                (Decode.field "second" groomDraftDecoder)
                            )

                    "comparing" ->
                        Decode.index 1
                            (Decode.map
                                (\step -> GroomComparing { step = step })
                                (Decode.oneOf [ Decode.field "step" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "asking" ->
                        Decode.index 1
                            (Decode.map
                                (\talk -> GroomAsking { talk = talk })
                                (Decode.field "talk" groomTalkDecoder)
                            )

                    "writing" ->
                        Decode.index 1
                            (Decode.map2
                                (\talk step -> GroomWriting { talk = talk, step = step })
                                (Decode.field "talk" groomTalkDecoder)
                                (Decode.oneOf [ Decode.field "step" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "ready" ->
                        Decode.index 1
                            (Decode.map2
                                (\talk task -> GroomReady { talk = talk, task = task })
                                (Decode.field "talk" groomTalkDecoder)
                                (Decode.field "task" groomTaskDecoder)
                            )

                    "started" ->
                        Decode.index 1
                            (Decode.map2
                                (\talk task -> GroomStarted { talk = talk, task = task })
                                (Decode.field "talk" groomTalkDecoder)
                                (Decode.field "task" groomTaskDecoder)
                            )

                    "stopped" ->
                        Decode.succeed GroomStopped

                    "failed" ->
                        Decode.index 1
                            (Decode.map2
                                (\who fault -> GroomFailed { who = who, fault = fault })
                                (Decode.field "who" groomSeatDecoder)
                                (Decode.field "fault" questionFaultDecoder)
                            )

                    _ ->
                        Decode.fail ("unknown groom_stage " ++ constructor)
            )

type GroomStep
    = GroomBegin
    | GroomDecline
    | GroomAnswer { options : List Int }
    | GroomDecide
    | GroomChange
    | GroomStart
    | GroomStop

groomStepDecoder : Decode.Decoder GroomStep
groomStepDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "begin" ->
                        Decode.succeed GroomBegin

                    "decline" ->
                        Decode.succeed GroomDecline

                    "answer" ->
                        Decode.index 1
                            (Decode.map
                                (\options -> GroomAnswer { options = options })
                                (Decode.field "options" (Decode.list Decode.int))
                            )

                    "decide" ->
                        Decode.succeed GroomDecide

                    "change" ->
                        Decode.succeed GroomChange

                    "start" ->
                        Decode.succeed GroomStart

                    "stop" ->
                        Decode.succeed GroomStop

                    _ ->
                        Decode.fail ("unknown groom_step " ++ constructor)
            )

type ModelBrand
    = BrandOpenai
    | BrandOpenrouter
    | BrandQwen
    | BrandDeepseek
    | BrandGemini

modelBrandDecoder : Decode.Decoder ModelBrand
modelBrandDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "openai" ->
                        Decode.succeed BrandOpenai

                    "openrouter" ->
                        Decode.succeed BrandOpenrouter

                    "qwen" ->
                        Decode.succeed BrandQwen

                    "deepseek" ->
                        Decode.succeed BrandDeepseek

                    "gemini" ->
                        Decode.succeed BrandGemini

                    _ ->
                        Decode.fail ("unknown model_brand " ++ constructor)
            )

type ModelAge
    = CurrentModel
    | OlderModel

modelAgeDecoder : Decode.Decoder ModelAge
modelAgeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "current" ->
                        Decode.succeed CurrentModel

                    "older" ->
                        Decode.succeed OlderModel

                    _ ->
                        Decode.fail ("unknown model_age " ++ constructor)
            )

type BuildKind
    = DevelopmentBuild
    | ReleaseBuild

buildKindDecoder : Decode.Decoder BuildKind
buildKindDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "development" ->
                        Decode.succeed DevelopmentBuild

                    "release" ->
                        Decode.succeed ReleaseBuild

                    _ ->
                        Decode.fail ("unknown build_kind " ++ constructor)
            )

type AgentRuns
    = RunsWithKey
    | RunsAsYou { program : String }

agentRunsDecoder : Decode.Decoder AgentRuns
agentRunsDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "with_key" ->
                        Decode.succeed RunsWithKey

                    "as_you" ->
                        Decode.index 1
                            (Decode.map
                                (\program -> RunsAsYou { program = program })
                                (Decode.field "program" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown agent_runs " ++ constructor)
            )

type ModelKey
    = KeyAvailable
    | KeyRequired

modelKeyDecoder : Decode.Decoder ModelKey
modelKeyDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "key_available" ->
                        Decode.succeed KeyAvailable

                    "key_required" ->
                        Decode.succeed KeyRequired

                    _ ->
                        Decode.fail ("unknown model_key " ++ constructor)
            )

type ModelSetup
    = SetupMissing { path : String }
    | SetupUnreadable { report : String }
    | ProviderMissing
    | ProviderUnknown { provider : String }
    | CommandMissing
    | KeyMissing { variable : String }
    | SetupUntrusted
    | HelpersNeedKey

modelSetupDecoder : Decode.Decoder ModelSetup
modelSetupDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "setup_missing" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> SetupMissing { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "setup_unreadable" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> SetupUnreadable { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "provider_missing" ->
                        Decode.succeed ProviderMissing

                    "provider_unknown" ->
                        Decode.index 1
                            (Decode.map
                                (\provider -> ProviderUnknown { provider = provider })
                                (Decode.field "provider" Decode.string)
                            )

                    "command_missing" ->
                        Decode.succeed CommandMissing

                    "key_missing" ->
                        Decode.index 1
                            (Decode.map
                                (\variable -> KeyMissing { variable = variable })
                                (Decode.field "variable" Decode.string)
                            )

                    "setup_untrusted" ->
                        Decode.succeed SetupUntrusted

                    "helpers_need_key" ->
                        Decode.succeed HelpersNeedKey

                    _ ->
                        Decode.fail ("unknown model_setup " ++ constructor)
            )

type BroughtRuntime
    = RuntimeCodex
    | RuntimeClaudeCode

broughtRuntimeDecoder : Decode.Decoder BroughtRuntime
broughtRuntimeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "codex" ->
                        Decode.succeed RuntimeCodex

                    "claude_code" ->
                        Decode.succeed RuntimeClaudeCode

                    _ ->
                        Decode.fail ("unknown brought_runtime " ++ constructor)
            )

type ModelFault
    = CommandExited { command : String, code : Int, said : Maybe String }
    | CommandKilled { command : String, signal : Int }
    | RequestFailed { report : String }
    | AnswerGarbled { report : String }
    | ApiRefused { code : String, message : String }
    | Declined { category : String }
    | UsageLimit { runtime : BroughtRuntime, resets : Maybe String }
    | SignedOut { runtime : BroughtRuntime }
    | RuntimeMissing { runtime : BroughtRuntime }
    | RuntimeOutdated { runtime : BroughtRuntime, version : String, needed : String }
    | RuntimeClosed { runtime : BroughtRuntime, version : Maybe String, code : Maybe Int, said : List String }
    | Overloaded
    | ProviderFailed { message : Maybe String }
    | ReplayUnmatched { cue : String }
    | ReplayExhausted { cue : String, turn : Int }
    | ReplayForAgentsOnly
    | HelperOnPlan

modelFaultDecoder : Decode.Decoder ModelFault
modelFaultDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "command_exited" ->
                        Decode.index 1
                            (Decode.map3
                                (\command code said -> CommandExited { command = command, code = code, said = said })
                                (Decode.field "command" Decode.string)
                                (Decode.field "code" Decode.int)
                                (Decode.oneOf [ Decode.field "said" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "command_killed" ->
                        Decode.index 1
                            (Decode.map2
                                (\command signal -> CommandKilled { command = command, signal = signal })
                                (Decode.field "command" Decode.string)
                                (Decode.field "signal" Decode.int)
                            )

                    "request_failed" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> RequestFailed { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "answer_garbled" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> AnswerGarbled { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "api_refused" ->
                        Decode.index 1
                            (Decode.map2
                                (\code message -> ApiRefused { code = code, message = message })
                                (Decode.field "code" Decode.string)
                                (Decode.field "message" Decode.string)
                            )

                    "declined" ->
                        Decode.index 1
                            (Decode.map
                                (\category -> Declined { category = category })
                                (Decode.field "category" Decode.string)
                            )

                    "usage_limit" ->
                        Decode.index 1
                            (Decode.map2
                                (\runtime resets -> UsageLimit { runtime = runtime, resets = resets })
                                (Decode.field "runtime" broughtRuntimeDecoder)
                                (Decode.oneOf [ Decode.field "resets" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "signed_out" ->
                        Decode.index 1
                            (Decode.map
                                (\runtime -> SignedOut { runtime = runtime })
                                (Decode.field "runtime" broughtRuntimeDecoder)
                            )

                    "runtime_missing" ->
                        Decode.index 1
                            (Decode.map
                                (\runtime -> RuntimeMissing { runtime = runtime })
                                (Decode.field "runtime" broughtRuntimeDecoder)
                            )

                    "runtime_outdated" ->
                        Decode.index 1
                            (Decode.map3
                                (\runtime version needed -> RuntimeOutdated { runtime = runtime, version = version, needed = needed })
                                (Decode.field "runtime" broughtRuntimeDecoder)
                                (Decode.field "version" Decode.string)
                                (Decode.field "needed" Decode.string)
                            )

                    "runtime_closed" ->
                        Decode.index 1
                            (Decode.map4
                                (\runtime version code said -> RuntimeClosed { runtime = runtime, version = version, code = code, said = said })
                                (Decode.field "runtime" broughtRuntimeDecoder)
                                (Decode.oneOf [ Decode.field "version" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                                (Decode.oneOf [ Decode.field "code" (Decode.nullable Decode.int), Decode.succeed Nothing ])
                                (Decode.field "said" (Decode.list Decode.string))
                            )

                    "overloaded" ->
                        Decode.succeed Overloaded

                    "provider_failed" ->
                        Decode.index 1
                            (Decode.map
                                (\message -> ProviderFailed { message = message })
                                (Decode.oneOf [ Decode.field "message" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "replay_unmatched" ->
                        Decode.index 1
                            (Decode.map
                                (\cue -> ReplayUnmatched { cue = cue })
                                (Decode.field "cue" Decode.string)
                            )

                    "replay_exhausted" ->
                        Decode.index 1
                            (Decode.map2
                                (\cue turn -> ReplayExhausted { cue = cue, turn = turn })
                                (Decode.field "cue" Decode.string)
                                (Decode.field "turn" Decode.int)
                            )

                    "replay_for_agents_only" ->
                        Decode.succeed ReplayForAgentsOnly

                    "helper_on_plan" ->
                        Decode.succeed HelperOnPlan

                    _ ->
                        Decode.fail ("unknown model_fault " ++ constructor)
            )

type Asker
    = ForAgent AgentId
    | ForWidget WidgetId
    | ForReview PullId
    | ForTeaide

askerDecoder : Decode.Decoder Asker
askerDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "agent" ->
                        Decode.map ForAgent (Decode.index 1 (Decode.map AgentId Decode.string))

                    "widget" ->
                        Decode.map ForWidget (Decode.index 1 (Decode.map WidgetId Decode.string))

                    "review" ->
                        Decode.map ForReview (Decode.index 1 (Decode.map PullId Decode.string))

                    "teaide" ->
                        Decode.succeed ForTeaide

                    _ ->
                        Decode.fail ("unknown asker " ++ constructor)
            )

type ConsentCall
    = IntegrationCall { integration : String, tool : String, arguments : Decode.Value }
    | CommandCall { command : String, title : String, choices : List String, input : Maybe String, reach : CallReach, shape : String, arguments : Decode.Value }
    | CommandProposal { command : String, title : String, program : String, arguments : List String, parameters : List ProposedParameter, reach : CallReach, seconds : Int, entry : String }
    | TeagentQuestion { question : String }
    | AppRights { app : String, title : String, version : String, author : String, standing : AuthorStanding, reach : Maybe BarReach, rights : List String, access : Maybe AppAccess }
    | ToolchainSwitch { switch : String, ocaml : String, server : String }
    | MicrophoneCall { clip : ClipId }
    | AppInstall { app : String, title : String, version : String, author : String, seal : AppSeal, source : String, step : InstallStep, rights : List String }

consentCallDecoder : Decode.Decoder ConsentCall
consentCallDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "integration_call" ->
                        Decode.index 1
                            (Decode.map3
                                (\integration tool arguments -> IntegrationCall { integration = integration, tool = tool, arguments = arguments })
                                (Decode.field "integration" Decode.string)
                                (Decode.field "tool" Decode.string)
                                (Decode.field "arguments" Decode.value)
                            )

                    "command_call" ->
                        Decode.index 1
                            (Decode.map7
                                (\command title choices input reach shape arguments -> CommandCall { command = command, title = title, choices = choices, input = input, reach = reach, shape = shape, arguments = arguments })
                                (Decode.field "command" Decode.string)
                                (Decode.field "title" Decode.string)
                                (Decode.field "choices" (Decode.list Decode.string))
                                (Decode.oneOf [ Decode.field "input" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                                (Decode.field "reach" callReachDecoder)
                                (Decode.field "shape" Decode.string)
                                (Decode.field "arguments" Decode.value)
                            )

                    "command_proposal" ->
                        Decode.index 1
                            (Decode.map8
                                (\command title program arguments parameters reach seconds entry -> CommandProposal { command = command, title = title, program = program, arguments = arguments, parameters = parameters, reach = reach, seconds = seconds, entry = entry })
                                (Decode.field "command" Decode.string)
                                (Decode.field "title" Decode.string)
                                (Decode.field "program" Decode.string)
                                (Decode.field "arguments" (Decode.list Decode.string))
                                (Decode.field "parameters" (Decode.list proposedParameterDecoder))
                                (Decode.field "reach" callReachDecoder)
                                (Decode.field "seconds" Decode.int)
                                (Decode.field "entry" Decode.string)
                            )

                    "teagent_question" ->
                        Decode.index 1
                            (Decode.map
                                (\question -> TeagentQuestion { question = question })
                                (Decode.field "question" Decode.string)
                            )

                    "app_rights" ->
                        Decode.index 1
                            (Decode.map8
                                (\app title version author standing reach rights access -> AppRights { app = app, title = title, version = version, author = author, standing = standing, reach = reach, rights = rights, access = access })
                                (Decode.field "app" Decode.string)
                                (Decode.field "title" Decode.string)
                                (Decode.field "version" Decode.string)
                                (Decode.field "author" Decode.string)
                                (Decode.field "standing" authorStandingDecoder)
                                (Decode.oneOf [ Decode.field "reach" (Decode.nullable barReachDecoder), Decode.succeed Nothing ])
                                (Decode.field "rights" (Decode.list Decode.string))
                                (Decode.oneOf [ Decode.field "access" (Decode.nullable appAccessDecoder), Decode.succeed Nothing ])
                            )

                    "toolchain_switch" ->
                        Decode.index 1
                            (Decode.map3
                                (\switch ocaml server -> ToolchainSwitch { switch = switch, ocaml = ocaml, server = server })
                                (Decode.field "switch" Decode.string)
                                (Decode.field "ocaml" Decode.string)
                                (Decode.field "server" Decode.string)
                            )

                    "microphone_call" ->
                        Decode.index 1
                            (Decode.map
                                (\clip -> MicrophoneCall { clip = clip })
                                (Decode.field "clip" (Decode.map ClipId Decode.string))
                            )

                    "app_install" ->
                        Decode.index 1
                            (Decode.map8
                                (\app title version author seal source step rights -> AppInstall { app = app, title = title, version = version, author = author, seal = seal, source = source, step = step, rights = rights })
                                (Decode.field "app" Decode.string)
                                (Decode.field "title" Decode.string)
                                (Decode.field "version" Decode.string)
                                (Decode.field "author" Decode.string)
                                (Decode.field "seal" appSealDecoder)
                                (Decode.field "source" Decode.string)
                                (Decode.field "step" installStepDecoder)
                                (Decode.field "rights" (Decode.list Decode.string))
                            )

                    _ ->
                        Decode.fail ("unknown consent_call " ++ constructor)
            )

type AuthorStanding
    = KnownAuthor
    | UnknownAuthor

authorStandingDecoder : Decode.Decoder AuthorStanding
authorStandingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "known" ->
                        Decode.succeed KnownAuthor

                    "unknown" ->
                        Decode.succeed UnknownAuthor

                    _ ->
                        Decode.fail ("unknown author_standing " ++ constructor)
            )

type AppSeal
    = SealVerified { author : String, key : String }
    | SealUnknown { author : String, key : String }
    | SealNone

appSealDecoder : Decode.Decoder AppSeal
appSealDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "verified" ->
                        Decode.index 1
                            (Decode.map2
                                (\author key -> SealVerified { author = author, key = key })
                                (Decode.field "author" Decode.string)
                                (Decode.field "key" Decode.string)
                            )

                    "unknown_author" ->
                        Decode.index 1
                            (Decode.map2
                                (\author key -> SealUnknown { author = author, key = key })
                                (Decode.field "author" Decode.string)
                                (Decode.field "key" Decode.string)
                            )

                    "unsigned" ->
                        Decode.succeed SealNone

                    _ ->
                        Decode.fail ("unknown app_seal " ++ constructor)
            )

type InstallStep
    = FreshInstall
    | GrownRights { from : String }

installStepDecoder : Decode.Decoder InstallStep
installStepDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "fresh" ->
                        Decode.succeed FreshInstall

                    "grown" ->
                        Decode.index 1
                            (Decode.map
                                (\from -> GrownRights { from = from })
                                (Decode.field "from" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown install_step " ++ constructor)
            )

type AppData
    = DataKept
    | DataDeleted

appDataDecoder : Decode.Decoder AppData
appDataDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "kept" ->
                        Decode.succeed DataKept

                    "deleted" ->
                        Decode.succeed DataDeleted

                    _ ->
                        Decode.fail ("unknown app_data " ++ constructor)
            )

type StoreView
    = StoreBrowse { search : String, kind : Maybe String }
    | StoreAppPage { app : String }
    | StoreInstalledApps

storeViewDecoder : Decode.Decoder StoreView
storeViewDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "browse" ->
                        Decode.index 1
                            (Decode.map2
                                (\search kind -> StoreBrowse { search = search, kind = kind })
                                (Decode.field "search" Decode.string)
                                (Decode.oneOf [ Decode.field "kind" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "app" ->
                        Decode.index 1
                            (Decode.map
                                (\app -> StoreAppPage { app = app })
                                (Decode.field "app" Decode.string)
                            )

                    "installed" ->
                        Decode.succeed StoreInstalledApps

                    _ ->
                        Decode.fail ("unknown store_view " ++ constructor)
            )

type Grant
    = Once
    | Always
    | Deny
    | GrantRevoked

grantDecoder : Decode.Decoder Grant
grantDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "once" ->
                        Decode.succeed Once

                    "always" ->
                        Decode.succeed Always

                    "deny" ->
                        Decode.succeed Deny

                    "revoked" ->
                        Decode.succeed GrantRevoked

                    _ ->
                        Decode.fail ("unknown grant " ++ constructor)
            )

type ShellGrant
    = ShellPrograms { programs : List String }
    | ShellCommand { command : String }

shellGrantDecoder : Decode.Decoder ShellGrant
shellGrantDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "programs" ->
                        Decode.index 1
                            (Decode.map
                                (\programs -> ShellPrograms { programs = programs })
                                (Decode.field "programs" (Decode.list Decode.string))
                            )

                    "command" ->
                        Decode.index 1
                            (Decode.map
                                (\command -> ShellCommand { command = command })
                                (Decode.field "command" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown shell_grant " ++ constructor)
            )

type EvidenceScope
    = EvidenceThisMonth
    | EvidenceLastMonth
    | EvidencePeriod { from : String, until : String }
    | EvidenceChange { diff : DiffId }

evidenceScopeDecoder : Decode.Decoder EvidenceScope
evidenceScopeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "this_month" ->
                        Decode.succeed EvidenceThisMonth

                    "last_month" ->
                        Decode.succeed EvidenceLastMonth

                    "period" ->
                        Decode.index 1
                            (Decode.map2
                                (\from until -> EvidencePeriod { from = from, until = until })
                                (Decode.field "from" Decode.string)
                                (Decode.field "until" Decode.string)
                            )

                    "change" ->
                        Decode.index 1
                            (Decode.map
                                (\diff -> EvidenceChange { diff = diff })
                                (Decode.field "diff" (Decode.map DiffId Decode.string))
                            )

                    _ ->
                        Decode.fail ("unknown evidence_scope " ++ constructor)
            )

type ProposedParameter
    = ProposedChoice { name : String, words : List String }
    | ProposedWord { name : String, about : String }
    | ProposedInput { name : String, noun : String }

proposedParameterDecoder : Decode.Decoder ProposedParameter
proposedParameterDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "choice" ->
                        Decode.index 1
                            (Decode.map2
                                (\name words -> ProposedChoice { name = name, words = words })
                                (Decode.field "name" Decode.string)
                                (Decode.field "words" (Decode.list Decode.string))
                            )

                    "word" ->
                        Decode.index 1
                            (Decode.map2
                                (\name about -> ProposedWord { name = name, about = about })
                                (Decode.field "name" Decode.string)
                                (Decode.field "about" Decode.string)
                            )

                    "input" ->
                        Decode.index 1
                            (Decode.map2
                                (\name noun -> ProposedInput { name = name, noun = noun })
                                (Decode.field "name" Decode.string)
                                (Decode.field "noun" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown proposed_parameter " ++ constructor)
            )

type CallReach
    = CallReads
    | CallChanges

callReachDecoder : Decode.Decoder CallReach
callReachDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "reads" ->
                        Decode.succeed CallReads

                    "changes" ->
                        Decode.succeed CallChanges

                    _ ->
                        Decode.fail ("unknown call_reach " ++ constructor)
            )

type MachineAccess
    = MachineReads
    | MachineWrites

machineAccessDecoder : Decode.Decoder MachineAccess
machineAccessDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "reads" ->
                        Decode.succeed MachineReads

                    "writes" ->
                        Decode.succeed MachineWrites

                    _ ->
                        Decode.fail ("unknown machine_access " ++ constructor)
            )

type Elsewhere
    = MachineForm { choice : String }

elsewhereDecoder : Decode.Decoder Elsewhere
elsewhereDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "machine_form" ->
                        Decode.index 1
                            (Decode.map
                                (\choice -> MachineForm { choice = choice })
                                (Decode.field "choice" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown elsewhere " ++ constructor)
            )

type Side
    = Theirs
    | Ours

sideDecoder : Decode.Decoder Side
sideDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "theirs" ->
                        Decode.succeed Theirs

                    "ours" ->
                        Decode.succeed Ours

                    _ ->
                        Decode.fail ("unknown side " ++ constructor)
            )

type StopCause
    = PersonStopped
    | BudgetSpent
    | CoreRestarted

stopCauseDecoder : Decode.Decoder StopCause
stopCauseDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "person_stopped" ->
                        Decode.succeed PersonStopped

                    "budget_spent" ->
                        Decode.succeed BudgetSpent

                    "core_restarted" ->
                        Decode.succeed CoreRestarted

                    _ ->
                        Decode.fail ("unknown stop_cause " ++ constructor)
            )

type UnopenedCause
    = CoreStopped
    | CoreLate
    | DaemonSilent
    | ProjectUnknown
    | AddressUnsaid
    | OpenFailed

unopenedCauseDecoder : Decode.Decoder UnopenedCause
unopenedCauseDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "core_stopped" ->
                        Decode.succeed CoreStopped

                    "core_late" ->
                        Decode.succeed CoreLate

                    "daemon_silent" ->
                        Decode.succeed DaemonSilent

                    "project_unknown" ->
                        Decode.succeed ProjectUnknown

                    "address_unsaid" ->
                        Decode.succeed AddressUnsaid

                    "open_failed" ->
                        Decode.succeed OpenFailed

                    _ ->
                        Decode.fail ("unknown unopened_cause " ++ constructor)
            )

type AgentNote
    = NoteDotted { path : String }
    | NoteIgnored { path : String }
    | NoteCut { glob : String, why : String }

agentNoteDecoder : Decode.Decoder AgentNote
agentNoteDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "dotted" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> NoteDotted { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "ignored" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> NoteIgnored { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "cut" ->
                        Decode.index 1
                            (Decode.map2
                                (\glob why -> NoteCut { glob = glob, why = why })
                                (Decode.field "glob" Decode.string)
                                (Decode.field "why" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown agent_note " ++ constructor)
            )

type TokenCount
    = TokensReported
    | TokensEstimated

tokenCountDecoder : Decode.Decoder TokenCount
tokenCountDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "reported" ->
                        Decode.succeed TokensReported

                    "estimated" ->
                        Decode.succeed TokensEstimated

                    _ ->
                        Decode.fail ("unknown token_count " ++ constructor)
            )

type TurnStep
    = PlannerTurn
    | PartTurn
    | MakerTurn
    | CriticTurn
    | ArrangerTurn
    | QuestionTurn

turnStepDecoder : Decode.Decoder TurnStep
turnStepDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "planner" ->
                        Decode.succeed PlannerTurn

                    "part" ->
                        Decode.succeed PartTurn

                    "maker" ->
                        Decode.succeed MakerTurn

                    "critic" ->
                        Decode.succeed CriticTurn

                    "arranger" ->
                        Decode.succeed ArrangerTurn

                    "question" ->
                        Decode.succeed QuestionTurn

                    _ ->
                        Decode.fail ("unknown turn_step " ++ constructor)
            )

type AgentWait
    = AwaitingModel
    | AwaitingTool { tool : String }
    | OwnWork

agentWaitDecoder : Decode.Decoder AgentWait
agentWaitDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "awaiting_model" ->
                        Decode.succeed AwaitingModel

                    "awaiting_tool" ->
                        Decode.index 1
                            (Decode.map
                                (\tool -> AwaitingTool { tool = tool })
                                (Decode.field "tool" Decode.string)
                            )

                    "own_work" ->
                        Decode.succeed OwnWork

                    _ ->
                        Decode.fail ("unknown agent_wait " ++ constructor)
            )

type AgentFault
    = ProgramNeverCompiled { report : String }
    | ModelUnreachable { fault : ModelFault }
    | ProgramsExhausted
    | ReplyMissing
    | HoleOpen { question : String }
    | MergeFailed { report : String }
    | ReturnedTooOften { times : Int }
    | RunBroke { report : String }

agentFaultDecoder : Decode.Decoder AgentFault
agentFaultDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "program_never_compiled" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> ProgramNeverCompiled { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "model_unreachable" ->
                        Decode.index 1
                            (Decode.map
                                (\fault -> ModelUnreachable { fault = fault })
                                (Decode.field "fault" modelFaultDecoder)
                            )

                    "programs_exhausted" ->
                        Decode.succeed ProgramsExhausted

                    "reply_missing" ->
                        Decode.succeed ReplyMissing

                    "hole_open" ->
                        Decode.index 1
                            (Decode.map
                                (\question -> HoleOpen { question = question })
                                (Decode.field "question" Decode.string)
                            )

                    "merge_failed" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> MergeFailed { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "returned_too_often" ->
                        Decode.index 1
                            (Decode.map
                                (\times -> ReturnedTooOften { times = times })
                                (Decode.field "times" Decode.int)
                            )

                    "run_broke" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> RunBroke { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown agent_fault " ++ constructor)
            )

type GoalEnding
    = Completed { merged : Int }
    | Stopped
    | OverBudget { spent : Int, budget : Int, over : Maybe Int }
    | PlanFailed
    | PlanEmpty
    | IsolationFailed { report : String }
    | NoWork { reason : String }
    | PlanUnreadable { report : String }
    | PlanUnanswered { said : String }
    | ToolchainMissing { switch : String, missing : List String }

goalEndingDecoder : Decode.Decoder GoalEnding
goalEndingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "completed" ->
                        Decode.index 1
                            (Decode.map
                                (\merged -> Completed { merged = merged })
                                (Decode.field "merged" Decode.int)
                            )

                    "stopped" ->
                        Decode.succeed Stopped

                    "over_budget" ->
                        Decode.index 1
                            (Decode.map3
                                (\spent budget over -> OverBudget { spent = spent, budget = budget, over = over })
                                (Decode.field "spent" Decode.int)
                                (Decode.field "budget" Decode.int)
                                (Decode.oneOf [ Decode.field "over" (Decode.nullable Decode.int), Decode.succeed Nothing ])
                            )

                    "plan_failed" ->
                        Decode.succeed PlanFailed

                    "plan_empty" ->
                        Decode.succeed PlanEmpty

                    "isolation_failed" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> IsolationFailed { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "no_work" ->
                        Decode.index 1
                            (Decode.map
                                (\reason -> NoWork { reason = reason })
                                (Decode.field "reason" Decode.string)
                            )

                    "plan_unreadable" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> PlanUnreadable { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "plan_unanswered" ->
                        Decode.index 1
                            (Decode.map
                                (\said -> PlanUnanswered { said = said })
                                (Decode.field "said" Decode.string)
                            )

                    "toolchain_missing" ->
                        Decode.index 1
                            (Decode.map2
                                (\switch missing -> ToolchainMissing { switch = switch, missing = missing })
                                (Decode.field "switch" Decode.string)
                                (Decode.field "missing" (Decode.list Decode.string))
                            )

                    _ ->
                        Decode.fail ("unknown goal_ending " ++ constructor)
            )

type WorkspacePlace
    = Personal
    | Shared

workspacePlaceDecoder : Decode.Decoder WorkspacePlace
workspacePlaceDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "personal" ->
                        Decode.succeed Personal

                    "shared" ->
                        Decode.succeed Shared

                    _ ->
                        Decode.fail ("unknown workspace_place " ++ constructor)
            )

type IntegrationSide
    = DemoSide
    | LiveSide
    | OffSide

integrationSideDecoder : Decode.Decoder IntegrationSide
integrationSideDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "demo" ->
                        Decode.succeed DemoSide

                    "live" ->
                        Decode.succeed LiveSide

                    "off" ->
                        Decode.succeed OffSide

                    _ ->
                        Decode.fail ("unknown integration_side " ++ constructor)
            )

type WorkspaceSurface
    = Widget
    | Layer
    | Arrangement

workspaceSurfaceDecoder : Decode.Decoder WorkspaceSurface
workspaceSurfaceDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "widget" ->
                        Decode.succeed Widget

                    "layer" ->
                        Decode.succeed Layer

                    "arrangement" ->
                        Decode.succeed Arrangement

                    _ ->
                        Decode.fail ("unknown workspace_surface " ++ constructor)
            )

type InterjectionSource
    = Spoken
    | FromComment { comment : CommentId }

interjectionSourceDecoder : Decode.Decoder InterjectionSource
interjectionSourceDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "said" ->
                        Decode.succeed Spoken

                    "comment" ->
                        Decode.index 1
                            (Decode.map
                                (\comment -> FromComment { comment = comment })
                                (Decode.field "comment" (Decode.map CommentId Decode.string))
                            )

                    _ ->
                        Decode.fail ("unknown interjection_source " ++ constructor)
            )

type Audience
    = ToSpeaker { by : Steerer }
    | ToEveryone { by : Steerer }

audienceDecoder : Decode.Decoder Audience
audienceDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "speaker" ->
                        Decode.index 1
                            (Decode.map
                                (\by -> ToSpeaker { by = by })
                                (Decode.field "by" steererDecoder)
                            )

                    "everyone" ->
                        Decode.index 1
                            (Decode.map
                                (\by -> ToEveryone { by = by })
                                (Decode.field "by" steererDecoder)
                            )

                    _ ->
                        Decode.fail ("unknown audience " ++ constructor)
            )

type LetInBy
    = ByWheel { holder : Steerer }
    | ByPolicy

letInByDecoder : Decode.Decoder LetInBy
letInByDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "wheel" ->
                        Decode.index 1
                            (Decode.map
                                (\holder -> ByWheel { holder = holder })
                                (Decode.field "holder" steererDecoder)
                            )

                    "policy" ->
                        Decode.succeed ByPolicy

                    _ ->
                        Decode.fail ("unknown let_in_by " ++ constructor)
            )

type FollowTarget
    = ToGoal
    | ToAgent { agent : AgentId }
    | HandedOff { from : AgentId, model : Maybe String }

followTargetDecoder : Decode.Decoder FollowTarget
followTargetDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "goal" ->
                        Decode.succeed ToGoal

                    "agent" ->
                        Decode.index 1
                            (Decode.map
                                (\agent -> ToAgent { agent = agent })
                                (Decode.field "agent" (Decode.map AgentId Decode.string))
                            )

                    "handoff" ->
                        Decode.index 1
                            (Decode.map2
                                (\from model -> HandedOff { from = from, model = model })
                                (Decode.field "from" (Decode.map AgentId Decode.string))
                                (Decode.oneOf [ Decode.field "model" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    _ ->
                        Decode.fail ("unknown follow_target " ++ constructor)
            )

type SessionSetting
    = UsesModel { model : Maybe String }
    | SpendsUpTo { budget : Int }
    | RunsFreely { commands : List String, tools : List String }
    | LandsIn { place : WorkspacePlace }

sessionSettingDecoder : Decode.Decoder SessionSetting
sessionSettingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "model" ->
                        Decode.index 1
                            (Decode.map
                                (\model -> UsesModel { model = model })
                                (Decode.oneOf [ Decode.field "model" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "budget" ->
                        Decode.index 1
                            (Decode.map
                                (\budget -> SpendsUpTo { budget = budget })
                                (Decode.field "budget" Decode.int)
                            )

                    "autonomy" ->
                        Decode.index 1
                            (Decode.map2
                                (\commands tools -> RunsFreely { commands = commands, tools = tools })
                                (Decode.field "commands" (Decode.list Decode.string))
                                (Decode.field "tools" (Decode.list Decode.string))
                            )

                    "place" ->
                        Decode.index 1
                            (Decode.map
                                (\place -> LandsIn { place = place })
                                (Decode.field "place" workspacePlaceDecoder)
                            )

                    _ ->
                        Decode.fail ("unknown session_setting " ++ constructor)
            )

type SessionRef
    = GoalSession { goal : GoalId }
    | ThreadSession { conversation : ConversationId }

sessionRefDecoder : Decode.Decoder SessionRef
sessionRefDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "goal" ->
                        Decode.index 1
                            (Decode.map
                                (\goal -> GoalSession { goal = goal })
                                (Decode.field "goal" (Decode.map GoalId Decode.string))
                            )

                    "thread" ->
                        Decode.index 1
                            (Decode.map
                                (\conversation -> ThreadSession { conversation = conversation })
                                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                            )

                    _ ->
                        Decode.fail ("unknown session_ref " ++ constructor)
            )

type SessionPin
    = PinnedSession
    | UnpinnedSession

sessionPinDecoder : Decode.Decoder SessionPin
sessionPinDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "pinned" ->
                        Decode.succeed PinnedSession

                    "unpinned" ->
                        Decode.succeed UnpinnedSession

                    _ ->
                        Decode.fail ("unknown session_pin " ++ constructor)
            )

type ChatDelivery
    = AfterTurn
    | SendNow
    | SendQueued { number : Maybe Int }
    | RaiseQueued { number : Int }
    | RemoveQueued { number : Int }

chatDeliveryDecoder : Decode.Decoder ChatDelivery
chatDeliveryDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "after_turn" ->
                        Decode.succeed AfterTurn

                    "send_now" ->
                        Decode.succeed SendNow

                    "send_queued" ->
                        Decode.index 1
                            (Decode.map
                                (\number -> SendQueued { number = number })
                                (Decode.oneOf [ Decode.field "number" (Decode.nullable Decode.int), Decode.succeed Nothing ])
                            )

                    "raise_queued" ->
                        Decode.index 1
                            (Decode.map
                                (\number -> RaiseQueued { number = number })
                                (Decode.field "number" Decode.int)
                            )

                    "remove_queued" ->
                        Decode.index 1
                            (Decode.map
                                (\number -> RemoveQueued { number = number })
                                (Decode.field "number" Decode.int)
                            )

                    _ ->
                        Decode.fail ("unknown chat_delivery " ++ constructor)
            )

type CheckoutHead
    = HeadBranch { name : String }
    | HeadDetached { commit : String }
    | HeadUnversioned

checkoutHeadDecoder : Decode.Decoder CheckoutHead
checkoutHeadDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "branch" ->
                        Decode.index 1
                            (Decode.map
                                (\name -> HeadBranch { name = name })
                                (Decode.field "name" Decode.string)
                            )

                    "detached" ->
                        Decode.index 1
                            (Decode.map
                                (\commit -> HeadDetached { commit = commit })
                                (Decode.field "commit" Decode.string)
                            )

                    "unversioned" ->
                        Decode.succeed HeadUnversioned

                    _ ->
                        Decode.fail ("unknown checkout_head " ++ constructor)
            )

type CheckoutKind
    = MainFolder
    | LinkedWorktree

checkoutKindDecoder : Decode.Decoder CheckoutKind
checkoutKindDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "main_folder" ->
                        Decode.succeed MainFolder

                    "worktree" ->
                        Decode.succeed LinkedWorktree

                    _ ->
                        Decode.fail ("unknown checkout_kind " ++ constructor)
            )

type CheckoutOwner
    = PersonsCheckout
    | MadeForChat { chat : SessionRef, base : String, branch : String }

checkoutOwnerDecoder : Decode.Decoder CheckoutOwner
checkoutOwnerDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "persons" ->
                        Decode.succeed PersonsCheckout

                    "made_for" ->
                        Decode.index 1
                            (Decode.map3
                                (\chat base branch -> MadeForChat { chat = chat, base = base, branch = branch })
                                (Decode.field "chat" sessionRefDecoder)
                                (Decode.field "base" Decode.string)
                                (Decode.field "branch" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown checkout_owner " ++ constructor)
            )

type ProjectKind
    = RepositoryProject { common : String }
    | FolderProject
    | GeneralProject

projectKindDecoder : Decode.Decoder ProjectKind
projectKindDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "repository" ->
                        Decode.index 1
                            (Decode.map
                                (\common -> RepositoryProject { common = common })
                                (Decode.field "common" Decode.string)
                            )

                    "folder" ->
                        Decode.succeed FolderProject

                    "general" ->
                        Decode.succeed GeneralProject

                    _ ->
                        Decode.fail ("unknown project_kind " ++ constructor)
            )

type WaitingSource
    = FromSentry
    | FromGithub
    | FromLinear
    | FromGrafana
    | FromDatadog
    | FromStripe

waitingSourceDecoder : Decode.Decoder WaitingSource
waitingSourceDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "sentry" ->
                        Decode.succeed FromSentry

                    "github" ->
                        Decode.succeed FromGithub

                    "linear" ->
                        Decode.succeed FromLinear

                    "grafana" ->
                        Decode.succeed FromGrafana

                    "datadog" ->
                        Decode.succeed FromDatadog

                    "stripe" ->
                        Decode.succeed FromStripe

                    _ ->
                        Decode.fail ("unknown waiting_source " ++ constructor)
            )

type WaitingKind
    = NewSentryIssue
    | ReviewRequested
    | ChecksFailed
    | Mentioned
    | AssignedOnGithub
    | AssignedOnLinear
    | MonitorAlerting
    | PaymentFailed
    | AlertFiring

waitingKindDecoder : Decode.Decoder WaitingKind
waitingKindDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "sentry.issue" ->
                        Decode.succeed NewSentryIssue

                    "github.review" ->
                        Decode.succeed ReviewRequested

                    "github.checks" ->
                        Decode.succeed ChecksFailed

                    "github.mention" ->
                        Decode.succeed Mentioned

                    "github.assigned" ->
                        Decode.succeed AssignedOnGithub

                    "linear.assigned" ->
                        Decode.succeed AssignedOnLinear

                    "datadog.alert" ->
                        Decode.succeed MonitorAlerting

                    "stripe.failed" ->
                        Decode.succeed PaymentFailed

                    "grafana.firing" ->
                        Decode.succeed AlertFiring

                    _ ->
                        Decode.fail ("unknown waiting_kind " ++ constructor)
            )

type ChatMover
    = MovedByModel
    | MovedByPerson

chatMoverDecoder : Decode.Decoder ChatMover
chatMoverDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "model" ->
                        Decode.succeed MovedByModel

                    "person" ->
                        Decode.succeed MovedByPerson

                    _ ->
                        Decode.fail ("unknown chat_mover " ++ constructor)
            )

type SubjectKind
    = SubjectFileChanged
    | SubjectFileRead
    | SubjectChanges
    | SubjectLink
    | SubjectCommandRan

subjectKindDecoder : Decode.Decoder SubjectKind
subjectKindDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "file.changed" ->
                        Decode.succeed SubjectFileChanged

                    "file.read" ->
                        Decode.succeed SubjectFileRead

                    "changes" ->
                        Decode.succeed SubjectChanges

                    "link" ->
                        Decode.succeed SubjectLink

                    "command.ran" ->
                        Decode.succeed SubjectCommandRan

                    _ ->
                        Decode.fail ("unknown subject_kind " ++ constructor)
            )

type ChatSubject
    = FileChangedSubject { checkout : String, path : String, before : String, after : String, standing : ChangeStanding }
    | FileReadSubject { checkout : String, path : String, line : Maybe Int }
    | ChangesSubject { chat : SessionRef }
    | LinkSubject { url : String }
    | CommandRanSubject { command : String, outcome : RanOutcome }

chatSubjectDecoder : Decode.Decoder ChatSubject
chatSubjectDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "file.changed" ->
                        Decode.index 1
                            (Decode.map5
                                (\checkout path before after standing -> FileChangedSubject { checkout = checkout, path = path, before = before, after = after, standing = standing })
                                (Decode.field "checkout" Decode.string)
                                (Decode.field "path" Decode.string)
                                (Decode.field "before" Decode.string)
                                (Decode.field "after" Decode.string)
                                (Decode.field "standing" changeStandingDecoder)
                            )

                    "file.read" ->
                        Decode.index 1
                            (Decode.map3
                                (\checkout path line -> FileReadSubject { checkout = checkout, path = path, line = line })
                                (Decode.field "checkout" Decode.string)
                                (Decode.field "path" Decode.string)
                                (Decode.oneOf [ Decode.field "line" (Decode.nullable Decode.int), Decode.succeed Nothing ])
                            )

                    "changes" ->
                        Decode.index 1
                            (Decode.map
                                (\chat -> ChangesSubject { chat = chat })
                                (Decode.field "chat" sessionRefDecoder)
                            )

                    "link" ->
                        Decode.index 1
                            (Decode.map
                                (\url -> LinkSubject { url = url })
                                (Decode.field "url" Decode.string)
                            )

                    "command.ran" ->
                        Decode.index 1
                            (Decode.map2
                                (\command outcome -> CommandRanSubject { command = command, outcome = outcome })
                                (Decode.field "command" Decode.string)
                                (Decode.field "outcome" ranOutcomeDecoder)
                            )

                    _ ->
                        Decode.fail ("unknown chat_subject " ++ constructor)
            )

type ChatPlace
    = AppearsInline
    | AppearsBanner
    | AppearsCover { seconds : Int }
    | AppearsInBar
    | AppearsAbove

chatPlaceDecoder : Decode.Decoder ChatPlace
chatPlaceDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "inline" ->
                        Decode.succeed AppearsInline

                    "banner" ->
                        Decode.succeed AppearsBanner

                    "cover" ->
                        Decode.index 1
                            (Decode.map
                                (\seconds -> AppearsCover { seconds = seconds })
                                (Decode.field "seconds" Decode.int)
                            )

                    "bar" ->
                        Decode.succeed AppearsInBar

                    "above" ->
                        Decode.succeed AppearsAbove

                    _ ->
                        Decode.fail ("unknown chat_place " ++ constructor)
            )

type BarReach
    = InBarOnly
    | AboveApps

barReachDecoder : Decode.Decoder BarReach
barReachDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "in_bar_only" ->
                        Decode.succeed InBarOnly

                    "above" ->
                        Decode.succeed AboveApps

                    _ ->
                        Decode.fail ("unknown bar_reach " ++ constructor)
            )

type BarStanding
    = InBar
    | OutOfBar

barStandingDecoder : Decode.Decoder BarStanding
barStandingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "in_bar" ->
                        Decode.succeed InBar

                    "out_of_bar" ->
                        Decode.succeed OutOfBar

                    _ ->
                        Decode.fail ("unknown bar_standing " ++ constructor)
            )

type ChatOrigin
    = YourChat
    | YourSharedChat
    | TheirChat { starter : String }

chatOriginDecoder : Decode.Decoder ChatOrigin
chatOriginDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "yours" ->
                        Decode.succeed YourChat

                    "shared" ->
                        Decode.succeed YourSharedChat

                    "theirs" ->
                        Decode.index 1
                            (Decode.map
                                (\starter -> TheirChat { starter = starter })
                                (Decode.field "starter" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown chat_origin " ++ constructor)
            )

type ChatHistory
    = FreshChat
    | SpokenChat

chatHistoryDecoder : Decode.Decoder ChatHistory
chatHistoryDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "fresh" ->
                        Decode.succeed FreshChat

                    "spoken" ->
                        Decode.succeed SpokenChat

                    _ ->
                        Decode.fail ("unknown chat_history " ++ constructor)
            )

type ChatFiling
    = FilingKept
    | FilingArrived { from : String, fromKind : ProjectKind, by : ChatMover }
    | FilingLeft { into : String }

chatFilingDecoder : Decode.Decoder ChatFiling
chatFilingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "kept" ->
                        Decode.succeed FilingKept

                    "arrived" ->
                        Decode.index 1
                            (Decode.map3
                                (\from fromKind by -> FilingArrived { from = from, fromKind = fromKind, by = by })
                                (Decode.field "from" Decode.string)
                                (Decode.field "from_kind" projectKindDecoder)
                                (Decode.field "by" chatMoverDecoder)
                            )

                    "left" ->
                        Decode.index 1
                            (Decode.map
                                (\into -> FilingLeft { into = into })
                                (Decode.field "into" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown chat_filing " ++ constructor)
            )

type RunReply
    = RunAllowed
    | RunNotNow

runReplyDecoder : Decode.Decoder RunReply
runReplyDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "allowed" ->
                        Decode.succeed RunAllowed

                    "not_now" ->
                        Decode.succeed RunNotNow

                    _ ->
                        Decode.fail ("unknown run_reply " ++ constructor)
            )

type PrivateReading
    = ReadingRuns
    | ReadingOpens

privateReadingDecoder : Decode.Decoder PrivateReading
privateReadingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "runs" ->
                        Decode.succeed ReadingRuns

                    "opens" ->
                        Decode.succeed ReadingOpens

                    _ ->
                        Decode.fail ("unknown private_reading " ++ constructor)
            )

type GithubUse
    = GithubReads
    | GithubMayChange

githubUseDecoder : Decode.Decoder GithubUse
githubUseDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "reads" ->
                        Decode.succeed GithubReads

                    "may_change" ->
                        Decode.succeed GithubMayChange

                    _ ->
                        Decode.fail ("unknown github_use " ++ constructor)
            )

type TurnCapability
    = CapabilityWeb
    | CapabilityBrowser { origin : String }
    | CapabilityProjects { folder : String }
    | CapabilityServer { server : String, tool : String }
    | CapabilityReading { reading : PrivateReading }
    | CapabilityGithub { use : GithubUse }
    | CapabilityCalls { used : Int, next : Int }

turnCapabilityDecoder : Decode.Decoder TurnCapability
turnCapabilityDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "web" ->
                        Decode.succeed CapabilityWeb

                    "browser" ->
                        Decode.index 1
                            (Decode.map
                                (\origin -> CapabilityBrowser { origin = origin })
                                (Decode.field "origin" Decode.string)
                            )

                    "projects" ->
                        Decode.index 1
                            (Decode.map
                                (\folder -> CapabilityProjects { folder = folder })
                                (Decode.field "folder" Decode.string)
                            )

                    "server" ->
                        Decode.index 1
                            (Decode.map2
                                (\server tool -> CapabilityServer { server = server, tool = tool })
                                (Decode.field "server" Decode.string)
                                (Decode.field "tool" Decode.string)
                            )

                    "reading" ->
                        Decode.index 1
                            (Decode.map
                                (\reading -> CapabilityReading { reading = reading })
                                (Decode.field "reading" privateReadingDecoder)
                            )

                    "github" ->
                        Decode.index 1
                            (Decode.map
                                (\use -> CapabilityGithub { use = use })
                                (Decode.field "use" githubUseDecoder)
                            )

                    "calls" ->
                        Decode.index 1
                            (Decode.map2
                                (\used next -> CapabilityCalls { used = used, next = next })
                                (Decode.field "used" Decode.int)
                                (Decode.field "next" Decode.int)
                            )

                    _ ->
                        Decode.fail ("unknown turn_capability " ++ constructor)
            )

type CapabilityReply
    = CapabilityOnce
    | CapabilityAlways
    | CapabilityNotNow

capabilityReplyDecoder : Decode.Decoder CapabilityReply
capabilityReplyDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "once" ->
                        Decode.succeed CapabilityOnce

                    "always" ->
                        Decode.succeed CapabilityAlways

                    "not_now" ->
                        Decode.succeed CapabilityNotNow

                    _ ->
                        Decode.fail ("unknown capability_reply " ++ constructor)
            )

type CapabilityAsker
    = AskedByAgent { agent : AgentId }
    | AskedByQuestion { question : QuestionId }
    | AskedByRoom { conversation : ConversationId, agent : String, name : String }

capabilityAskerDecoder : Decode.Decoder CapabilityAsker
capabilityAskerDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "agent" ->
                        Decode.index 1
                            (Decode.map
                                (\agent -> AskedByAgent { agent = agent })
                                (Decode.field "agent" (Decode.map AgentId Decode.string))
                            )

                    "question" ->
                        Decode.index 1
                            (Decode.map
                                (\question -> AskedByQuestion { question = question })
                                (Decode.field "question" (Decode.map QuestionId Decode.string))
                            )

                    "room" ->
                        Decode.index 1
                            (Decode.map3
                                (\conversation agent name -> AskedByRoom { conversation = conversation, agent = agent, name = name })
                                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                                (Decode.field "agent" Decode.string)
                                (Decode.field "name" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown capability_asker " ++ constructor)
            )

type NewChatPlace
    = NewInGeneral
    | NewInProject { folder : String }

newChatPlaceDecoder : Decode.Decoder NewChatPlace
newChatPlaceDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "general" ->
                        Decode.succeed NewInGeneral

                    "in_project" ->
                        Decode.index 1
                            (Decode.map
                                (\folder -> NewInProject { folder = folder })
                                (Decode.field "folder" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown new_chat_place " ++ constructor)
            )

type PlaceChange
    = ChangeCheckout { path : String }
    | ChangeNewWorktree { name : String, base : String }
    | ChangeMove { folder : String }
    | ChangeKeepGeneral

placeChangeDecoder : Decode.Decoder PlaceChange
placeChangeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "checkout" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> ChangeCheckout { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "new_worktree" ->
                        Decode.index 1
                            (Decode.map2
                                (\name base -> ChangeNewWorktree { name = name, base = base })
                                (Decode.field "name" Decode.string)
                                (Decode.field "base" Decode.string)
                            )

                    "move" ->
                        Decode.index 1
                            (Decode.map
                                (\folder -> ChangeMove { folder = folder })
                                (Decode.field "folder" Decode.string)
                            )

                    "keep_general" ->
                        Decode.succeed ChangeKeepGeneral

                    _ ->
                        Decode.fail ("unknown place_change " ++ constructor)
            )

type WorktreeWork
    = WorkMerged
    | WorkDiscarded

worktreeWorkDecoder : Decode.Decoder WorktreeWork
worktreeWorkDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "merged" ->
                        Decode.succeed WorkMerged

                    "discarded" ->
                        Decode.succeed WorkDiscarded

                    _ ->
                        Decode.fail ("unknown worktree_work " ++ constructor)
            )

type DictationStage
    = DictationPartial
    | DictationWhole

dictationStageDecoder : Decode.Decoder DictationStage
dictationStageDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "partial" ->
                        Decode.succeed DictationPartial

                    "whole" ->
                        Decode.succeed DictationWhole

                    _ ->
                        Decode.fail ("unknown dictation_stage " ++ constructor)
            )

type DictationMissing
    = MissingProgram
    | MissingModel

dictationMissingDecoder : Decode.Decoder DictationMissing
dictationMissingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "program" ->
                        Decode.succeed MissingProgram

                    "model" ->
                        Decode.succeed MissingModel

                    _ ->
                        Decode.fail ("unknown dictation_missing " ++ constructor)
            )

type DictationStep
    = TakeStart
    | TakeChunk { number : Int, pcm : String }
    | TakeFinish { chunks : Int }
    | TakeCancel

dictationStepDecoder : Decode.Decoder DictationStep
dictationStepDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "start" ->
                        Decode.succeed TakeStart

                    "chunk" ->
                        Decode.index 1
                            (Decode.map2
                                (\number pcm -> TakeChunk { number = number, pcm = pcm })
                                (Decode.field "number" Decode.int)
                                (Decode.field "pcm" Decode.string)
                            )

                    "finish" ->
                        Decode.index 1
                            (Decode.map
                                (\chunks -> TakeFinish { chunks = chunks })
                                (Decode.field "chunks" Decode.int)
                            )

                    "cancel" ->
                        Decode.succeed TakeCancel

                    _ ->
                        Decode.fail ("unknown dictation_step " ++ constructor)
            )

type ClipChange
    = ClipStarted
    | ClipStopping
    | ClipSaved { milliseconds : Int }
    | ClipFailed { report : String }
    | ClipDeleted

clipChangeDecoder : Decode.Decoder ClipChange
clipChangeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "started" ->
                        Decode.succeed ClipStarted

                    "stopping" ->
                        Decode.succeed ClipStopping

                    "saved" ->
                        Decode.index 1
                            (Decode.map
                                (\milliseconds -> ClipSaved { milliseconds = milliseconds })
                                (Decode.field "milliseconds" Decode.int)
                            )

                    "failed" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> ClipFailed { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "deleted" ->
                        Decode.succeed ClipDeleted

                    _ ->
                        Decode.fail ("unknown clip_change " ++ constructor)
            )

type DictationOffer
    = OfferCloud
    | OfferOnDevice
    | OfferNothing { missing : DictationMissing }

dictationOfferDecoder : Decode.Decoder DictationOffer
dictationOfferDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "cloud" ->
                        Decode.succeed OfferCloud

                    "on_device" ->
                        Decode.succeed OfferOnDevice

                    "nothing" ->
                        Decode.index 1
                            (Decode.map
                                (\missing -> OfferNothing { missing = missing })
                                (Decode.field "missing" dictationMissingDecoder)
                            )

                    _ ->
                        Decode.fail ("unknown dictation_offer " ++ constructor)
            )

type DictationSetting
    = DictationCloud { baseUrl : String, model : String, key : ModelKey }
    | DictationOnDevice

dictationSettingDecoder : Decode.Decoder DictationSetting
dictationSettingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "cloud" ->
                        Decode.index 1
                            (Decode.map3
                                (\baseUrl model key -> DictationCloud { baseUrl = baseUrl, model = model, key = key })
                                (Decode.field "base_url" Decode.string)
                                (Decode.field "model" Decode.string)
                                (Decode.field "key" modelKeyDecoder)
                            )

                    "on_device" ->
                        Decode.succeed DictationOnDevice

                    _ ->
                        Decode.fail ("unknown dictation_setting " ++ constructor)
            )

type PlaceRefusal
    = UnknownCheckout { path : String }
    | GoalStays
    | NotFiledByModel
    | BadBranchName { name : String }
    | PlaceGitFailed { report : String }
    | PersonsWorktree
    | WorkOpen
    | HasChanges { files : Int }
    | UnknownFolder { path : String }
    | PlacesUnwritable { path : String, report : String }

placeRefusalDecoder : Decode.Decoder PlaceRefusal
placeRefusalDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "unknown_checkout" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> UnknownCheckout { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "goal_stays" ->
                        Decode.succeed GoalStays

                    "not_filed_by_model" ->
                        Decode.succeed NotFiledByModel

                    "bad_branch" ->
                        Decode.index 1
                            (Decode.map
                                (\name -> BadBranchName { name = name })
                                (Decode.field "name" Decode.string)
                            )

                    "git_failed" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> PlaceGitFailed { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "persons_worktree" ->
                        Decode.succeed PersonsWorktree

                    "work_open" ->
                        Decode.succeed WorkOpen

                    "has_changes" ->
                        Decode.index 1
                            (Decode.map
                                (\files -> HasChanges { files = files })
                                (Decode.field "files" Decode.int)
                            )

                    "unknown_folder" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> UnknownFolder { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "unwritable" ->
                        Decode.index 1
                            (Decode.map2
                                (\path report -> PlacesUnwritable { path = path, report = report })
                                (Decode.field "path" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown place_refusal " ++ constructor)
            )

type ChatState
    = ChatNeedsYou { decision : DecisionId, question : String, options : List String, command : Maybe String }
    | ChatNeedsRun { ask : DecisionId, commands : List String, folder : String }
    | ChatNeedsCapability { ask : DecisionId, capability : TurnCapability, why : String, asker : Maybe String, command : Maybe String }
    | ChatNeedsConsent { consent : ConsentId, question : QuestionId, since : Float }
    | ChatWorking { step : Maybe String, question : Maybe QuestionId, goal : Maybe GoalId, since : Maybe Float }
    | ChatDone
    | ChatFailed
    | ChatIdle

chatStateDecoder : Decode.Decoder ChatState
chatStateDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "needs_you" ->
                        Decode.index 1
                            (Decode.map4
                                (\decision question options command -> ChatNeedsYou { decision = decision, question = question, options = options, command = command })
                                (Decode.field "decision" (Decode.map DecisionId Decode.string))
                                (Decode.field "question" Decode.string)
                                (Decode.field "options" (Decode.list Decode.string))
                                (Decode.oneOf [ Decode.field "command" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "needs_run" ->
                        Decode.index 1
                            (Decode.map3
                                (\ask commands folder -> ChatNeedsRun { ask = ask, commands = commands, folder = folder })
                                (Decode.field "ask" (Decode.map DecisionId Decode.string))
                                (Decode.field "commands" (Decode.list Decode.string))
                                (Decode.field "folder" Decode.string)
                            )

                    "needs_capability" ->
                        Decode.index 1
                            (Decode.map5
                                (\ask capability why asker command -> ChatNeedsCapability { ask = ask, capability = capability, why = why, asker = asker, command = command })
                                (Decode.field "ask" (Decode.map DecisionId Decode.string))
                                (Decode.field "capability" turnCapabilityDecoder)
                                (Decode.field "why" Decode.string)
                                (Decode.oneOf [ Decode.field "asker" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                                (Decode.oneOf [ Decode.field "command" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "needs_consent" ->
                        Decode.index 1
                            (Decode.map3
                                (\consent question since -> ChatNeedsConsent { consent = consent, question = question, since = since })
                                (Decode.field "consent" (Decode.map ConsentId Decode.string))
                                (Decode.field "question" (Decode.map QuestionId Decode.string))
                                (Decode.field "since" Decode.float)
                            )

                    "working" ->
                        Decode.index 1
                            (Decode.map4
                                (\step question goal since -> ChatWorking { step = step, question = question, goal = goal, since = since })
                                (Decode.oneOf [ Decode.field "step" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                                (Decode.oneOf [ Decode.field "question" (Decode.nullable (Decode.map QuestionId Decode.string)), Decode.succeed Nothing ])
                                (Decode.oneOf [ Decode.field "goal" (Decode.nullable (Decode.map GoalId Decode.string)), Decode.succeed Nothing ])
                                (Decode.oneOf [ Decode.field "since" (Decode.nullable Decode.float), Decode.succeed Nothing ])
                            )

                    "done" ->
                        Decode.succeed ChatDone

                    "failed" ->
                        Decode.succeed ChatFailed

                    "idle" ->
                        Decode.succeed ChatIdle

                    _ ->
                        Decode.fail ("unknown chat_state " ++ constructor)
            )

type HelperStanding
    = HelperWorks { doing : String }
    | HelperAnswered { text : String }
    | HelperFailed { fault : QuestionFault }

helperStandingDecoder : Decode.Decoder HelperStanding
helperStandingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "works" ->
                        Decode.index 1
                            (Decode.map
                                (\doing -> HelperWorks { doing = doing })
                                (Decode.field "doing" Decode.string)
                            )

                    "answered" ->
                        Decode.index 1
                            (Decode.map
                                (\text -> HelperAnswered { text = text })
                                (Decode.field "text" Decode.string)
                            )

                    "failed" ->
                        Decode.index 1
                            (Decode.map
                                (\fault -> HelperFailed { fault = fault })
                                (Decode.field "fault" questionFaultDecoder)
                            )

                    _ ->
                        Decode.fail ("unknown helper_standing " ++ constructor)
            )

type ChatEntry
    = ChatSaid { text : String, attachments : Maybe (List ChatAttachment), by : Maybe Steerer }
    | ChatAnswered { text : String, worked : Maybe Float }
    | ChatAsked { question : String, command : Maybe String }
    | ChatActed { action : ChatAction }
    | ChatActivity { steps : List String }
    | ChatPlan { steps : List PlanLine }
    | ChatHelped { helpers : List ChatHelper }
    | ChatGroomed { groom : Groom }
    | ChatUnanswered { fault : QuestionFault }
    | ChatFailedReply { reason : String, report : Maybe String }
    | ChatPaused { goal : GoalId, spent : Int, budget : Int, next : Int }
    | ChatWorkspaces { project : String, choices : List WorkspaceChoice, direct : Maybe String }
    | ChatEdited { diff : DiffId }
    | ChatMade { widget : WidgetId, title : Maybe String }
    | ChatWidgetRunning { question : QuestionId, widget : WidgetId, title : String }
    | ChatWidgetUndone { text : String }
    | ChatOffered { text : String }
    | ChatMovedLine { into : String, kind : ProjectKind, by : ChatMover }
    | ChatAgentSaid { agent : String, answering : Maybe RoomParty, text : String }
    | ChatAgentActed { agent : String, answering : Maybe RoomParty, action : ChatAction }
    | ChatAgentEdited { agent : String, answering : Maybe RoomParty, path : String, added : Int, removed : Int }
    | ChatGave { by : Steerer, task : Int, agent : String, before : Maybe Int, lease : Int }
    | ChatPlanned
    | ChatCheckpoint { agent : String, number : Int, commit : String, files : Int, turn : Int, outcome : CheckpointOutcome, git : List String }

chatEntryDecoder : Decode.Decoder ChatEntry
chatEntryDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "said" ->
                        Decode.index 1
                            (Decode.map3
                                (\text attachments by -> ChatSaid { text = text, attachments = attachments, by = by })
                                (Decode.field "text" Decode.string)
                                (Decode.oneOf [ Decode.field "attachments" (Decode.nullable (Decode.list chatAttachmentDecoder)), Decode.succeed Nothing ])
                                (Decode.oneOf [ Decode.field "by" (Decode.nullable steererDecoder), Decode.succeed Nothing ])
                            )

                    "answered" ->
                        Decode.index 1
                            (Decode.map2
                                (\text worked -> ChatAnswered { text = text, worked = worked })
                                (Decode.field "text" Decode.string)
                                (Decode.oneOf [ Decode.field "worked" (Decode.nullable Decode.float), Decode.succeed Nothing ])
                            )

                    "asked" ->
                        Decode.index 1
                            (Decode.map2
                                (\question command -> ChatAsked { question = question, command = command })
                                (Decode.field "question" Decode.string)
                                (Decode.oneOf [ Decode.field "command" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "acted" ->
                        Decode.index 1
                            (Decode.map
                                (\action -> ChatActed { action = action })
                                (Decode.field "action" chatActionDecoder)
                            )

                    "activity" ->
                        Decode.index 1
                            (Decode.map
                                (\steps -> ChatActivity { steps = steps })
                                (Decode.field "steps" (Decode.list Decode.string))
                            )

                    "plan" ->
                        Decode.index 1
                            (Decode.map
                                (\steps -> ChatPlan { steps = steps })
                                (Decode.field "steps" (Decode.list planLineDecoder))
                            )

                    "helped" ->
                        Decode.index 1
                            (Decode.map
                                (\helpers -> ChatHelped { helpers = helpers })
                                (Decode.field "helpers" (Decode.list chatHelperDecoder))
                            )

                    "groomed" ->
                        Decode.index 1
                            (Decode.map
                                (\groom -> ChatGroomed { groom = groom })
                                (Decode.field "groom" groomDecoder)
                            )

                    "unanswered" ->
                        Decode.index 1
                            (Decode.map
                                (\fault -> ChatUnanswered { fault = fault })
                                (Decode.field "fault" questionFaultDecoder)
                            )

                    "failed" ->
                        Decode.index 1
                            (Decode.map2
                                (\reason report -> ChatFailedReply { reason = reason, report = report })
                                (Decode.field "reason" Decode.string)
                                (Decode.oneOf [ Decode.field "report" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "paused" ->
                        Decode.index 1
                            (Decode.map4
                                (\goal spent budget next -> ChatPaused { goal = goal, spent = spent, budget = budget, next = next })
                                (Decode.field "goal" (Decode.map GoalId Decode.string))
                                (Decode.field "spent" Decode.int)
                                (Decode.field "budget" Decode.int)
                                (Decode.field "next" Decode.int)
                            )

                    "workspaces" ->
                        Decode.index 1
                            (Decode.map3
                                (\project choices direct -> ChatWorkspaces { project = project, choices = choices, direct = direct })
                                (Decode.field "project" Decode.string)
                                (Decode.field "choices" (Decode.list workspaceChoiceDecoder))
                                (Decode.oneOf [ Decode.field "direct" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "edited" ->
                        Decode.index 1
                            (Decode.map
                                (\diff -> ChatEdited { diff = diff })
                                (Decode.field "diff" (Decode.map DiffId Decode.string))
                            )

                    "made" ->
                        Decode.index 1
                            (Decode.map2
                                (\widget title -> ChatMade { widget = widget, title = title })
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                                (Decode.oneOf [ Decode.field "title" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "widget_running" ->
                        Decode.index 1
                            (Decode.map3
                                (\question widget title -> ChatWidgetRunning { question = question, widget = widget, title = title })
                                (Decode.field "question" (Decode.map QuestionId Decode.string))
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                                (Decode.field "title" Decode.string)
                            )

                    "widget_undone" ->
                        Decode.index 1
                            (Decode.map
                                (\text -> ChatWidgetUndone { text = text })
                                (Decode.field "text" Decode.string)
                            )

                    "offered" ->
                        Decode.index 1
                            (Decode.map
                                (\text -> ChatOffered { text = text })
                                (Decode.field "text" Decode.string)
                            )

                    "moved" ->
                        Decode.index 1
                            (Decode.map3
                                (\into kind by -> ChatMovedLine { into = into, kind = kind, by = by })
                                (Decode.field "into" Decode.string)
                                (Decode.field "kind" projectKindDecoder)
                                (Decode.field "by" chatMoverDecoder)
                            )

                    "agent_said" ->
                        Decode.index 1
                            (Decode.map3
                                (\agent answering text -> ChatAgentSaid { agent = agent, answering = answering, text = text })
                                (Decode.field "agent" Decode.string)
                                (Decode.oneOf [ Decode.field "answering" (Decode.nullable roomPartyDecoder), Decode.succeed Nothing ])
                                (Decode.field "text" Decode.string)
                            )

                    "agent_acted" ->
                        Decode.index 1
                            (Decode.map3
                                (\agent answering action -> ChatAgentActed { agent = agent, answering = answering, action = action })
                                (Decode.field "agent" Decode.string)
                                (Decode.oneOf [ Decode.field "answering" (Decode.nullable roomPartyDecoder), Decode.succeed Nothing ])
                                (Decode.field "action" chatActionDecoder)
                            )

                    "agent_edited" ->
                        Decode.index 1
                            (Decode.map5
                                (\agent answering path added removed -> ChatAgentEdited { agent = agent, answering = answering, path = path, added = added, removed = removed })
                                (Decode.field "agent" Decode.string)
                                (Decode.oneOf [ Decode.field "answering" (Decode.nullable roomPartyDecoder), Decode.succeed Nothing ])
                                (Decode.field "path" Decode.string)
                                (Decode.field "added" Decode.int)
                                (Decode.field "removed" Decode.int)
                            )

                    "gave" ->
                        Decode.index 1
                            (Decode.map5
                                (\by task agent before lease -> ChatGave { by = by, task = task, agent = agent, before = before, lease = lease })
                                (Decode.field "by" steererDecoder)
                                (Decode.field "task" Decode.int)
                                (Decode.field "agent" Decode.string)
                                (Decode.oneOf [ Decode.field "before" (Decode.nullable Decode.int), Decode.succeed Nothing ])
                                (Decode.field "lease" Decode.int)
                            )

                    "planned" ->
                        Decode.succeed ChatPlanned

                    "checkpoint" ->
                        Decode.index 1
                            (Decode.map7
                                (\agent number commit files turn outcome git -> ChatCheckpoint { agent = agent, number = number, commit = commit, files = files, turn = turn, outcome = outcome, git = git })
                                (Decode.field "agent" Decode.string)
                                (Decode.field "number" Decode.int)
                                (Decode.field "commit" Decode.string)
                                (Decode.field "files" Decode.int)
                                (Decode.field "turn" Decode.int)
                                (Decode.field "outcome" checkpointOutcomeDecoder)
                                (Decode.field "git" (Decode.list Decode.string))
                            )

                    _ ->
                        Decode.fail ("unknown chat_entry " ++ constructor)
            )

type BroughtRunning
    = RunningAsksMe
    | RunningAsksItsOwner
    | RunningAllowedInLane

broughtRunningDecoder : Decode.Decoder BroughtRunning
broughtRunningDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "asks_me" ->
                        Decode.succeed RunningAsksMe

                    "asks_its_owner" ->
                        Decode.succeed RunningAsksItsOwner

                    "allowed_in_lane" ->
                        Decode.succeed RunningAllowedInLane

                    _ ->
                        Decode.fail ("unknown brought_running " ++ constructor)
            )

type ProjectSkills
    = ProjectSkillsOn
    | ProjectSkillsOff

projectSkillsDecoder : Decode.Decoder ProjectSkills
projectSkillsDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "on" ->
                        Decode.succeed ProjectSkillsOn

                    "off" ->
                        Decode.succeed ProjectSkillsOff

                    _ ->
                        Decode.fail ("unknown project_skills " ++ constructor)
            )

type OwnSkills
    = OwnSkillsAllowed
    | OwnSkillsNotHere

ownSkillsDecoder : Decode.Decoder OwnSkills
ownSkillsDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "allowed" ->
                        Decode.succeed OwnSkillsAllowed

                    "not_here" ->
                        Decode.succeed OwnSkillsNotHere

                    _ ->
                        Decode.fail ("unknown own_skills " ++ constructor)
            )

type RoomAgents
    = RoomAgentOnly
    | BringOwn { rules : BroughtRules }

roomAgentsDecoder : Decode.Decoder RoomAgents
roomAgentsDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "room_agent_only" ->
                        Decode.succeed RoomAgentOnly

                    "bring_own" ->
                        Decode.index 1
                            (Decode.map
                                (\rules -> BringOwn { rules = rules })
                                (Decode.field "rules" broughtRulesDecoder)
                            )

                    _ ->
                        Decode.fail ("unknown room_agents " ++ constructor)
            )

type BroughtSight
    = SightThisChat
    | SightEveryChat

broughtSightDecoder : Decode.Decoder BroughtSight
broughtSightDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "this_chat" ->
                        Decode.succeed SightThisChat

                    "every_chat" ->
                        Decode.succeed SightEveryChat

                    _ ->
                        Decode.fail ("unknown brought_sight " ++ constructor)
            )

type BroughtRequests
    = RequestsAskMe
    | RequestsAllowed
    | RequestsNotTaken

broughtRequestsDecoder : Decode.Decoder BroughtRequests
broughtRequestsDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "ask_me" ->
                        Decode.succeed RequestsAskMe

                    "allowed" ->
                        Decode.succeed RequestsAllowed

                    "not_taken" ->
                        Decode.succeed RequestsNotTaken

                    _ ->
                        Decode.fail ("unknown brought_requests " ++ constructor)
            )

type BroughtSkills
    = SkillsUsedNotShown
    | SkillsShared
    | SkillsOff

broughtSkillsDecoder : Decode.Decoder BroughtSkills
broughtSkillsDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "used_not_shown" ->
                        Decode.succeed SkillsUsedNotShown

                    "shared" ->
                        Decode.succeed SkillsShared

                    "off" ->
                        Decode.succeed SkillsOff

                    _ ->
                        Decode.fail ("unknown brought_skills " ++ constructor)
            )

type BroughtJoining
    = JoiningSummary
    | JoiningWholeChat
    | JoiningFromNow

broughtJoiningDecoder : Decode.Decoder BroughtJoining
broughtJoiningDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "summary" ->
                        Decode.succeed JoiningSummary

                    "whole_chat" ->
                        Decode.succeed JoiningWholeChat

                    "from_now" ->
                        Decode.succeed JoiningFromNow

                    _ ->
                        Decode.fail ("unknown brought_joining " ++ constructor)
            )

type OwnerAbout
    = AboutRunning { command : String }
    | AboutRequest { from : String, text : String }

ownerAboutDecoder : Decode.Decoder OwnerAbout
ownerAboutDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "running" ->
                        Decode.index 1
                            (Decode.map
                                (\command -> AboutRunning { command = command })
                                (Decode.field "command" Decode.string)
                            )

                    "request" ->
                        Decode.index 1
                            (Decode.map2
                                (\from text -> AboutRequest { from = from, text = text })
                                (Decode.field "from" Decode.string)
                                (Decode.field "text" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown owner_about " ++ constructor)
            )

type OwnerAnswer
    = OwnerYes
    | OwnerNo
    | OwnerAlways

ownerAnswerDecoder : Decode.Decoder OwnerAnswer
ownerAnswerDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "yes" ->
                        Decode.succeed OwnerYes

                    "no" ->
                        Decode.succeed OwnerNo

                    "always" ->
                        Decode.succeed OwnerAlways

                    _ ->
                        Decode.fail ("unknown owner_answer " ++ constructor)
            )

type BroughtState
    = BroughtWorking
    | BroughtPaused

broughtStateDecoder : Decode.Decoder BroughtState
broughtStateDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "working" ->
                        Decode.succeed BroughtWorking

                    "paused" ->
                        Decode.succeed BroughtPaused

                    _ ->
                        Decode.fail ("unknown brought_state " ++ constructor)
            )

type BroughtBacking
    = BackingClaudePlan
    | BackingChatgptPlan
    | BackingProgramPlan
    | BackingApiKey

broughtBackingDecoder : Decode.Decoder BroughtBacking
broughtBackingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "claude_plan" ->
                        Decode.succeed BackingClaudePlan

                    "chatgpt_plan" ->
                        Decode.succeed BackingChatgptPlan

                    "program_plan" ->
                        Decode.succeed BackingProgramPlan

                    "api_key" ->
                        Decode.succeed BackingApiKey

                    _ ->
                        Decode.fail ("unknown brought_backing " ++ constructor)
            )

type RoomRole
    = RoomBuilder
    | RoomAnswerer
    | RoomReviewer
    | RoomTester

roomRoleDecoder : Decode.Decoder RoomRole
roomRoleDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "builder" ->
                        Decode.succeed RoomBuilder

                    "answerer" ->
                        Decode.succeed RoomAnswerer

                    "reviewer" ->
                        Decode.succeed RoomReviewer

                    "tester" ->
                        Decode.succeed RoomTester

                    _ ->
                        Decode.fail ("unknown room_role " ++ constructor)
            )

type RoomClaim
    = ClaimOpen
    | ClaimHeld { agent : String, holds : List String, lease : Int }

roomClaimDecoder : Decode.Decoder RoomClaim
roomClaimDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "open" ->
                        Decode.succeed ClaimOpen

                    "held" ->
                        Decode.index 1
                            (Decode.map3
                                (\agent holds lease -> ClaimHeld { agent = agent, holds = holds, lease = lease })
                                (Decode.field "agent" Decode.string)
                                (Decode.field "holds" (Decode.list Decode.string))
                                (Decode.field "lease" Decode.int)
                            )

                    _ ->
                        Decode.fail ("unknown room_claim " ++ constructor)
            )

type RoomParty
    = PartyPerson { by : Steerer }
    | PartyAgent { agent : String }

roomPartyDecoder : Decode.Decoder RoomParty
roomPartyDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "person" ->
                        Decode.index 1
                            (Decode.map
                                (\by -> PartyPerson { by = by })
                                (Decode.field "by" steererDecoder)
                            )

                    "agent" ->
                        Decode.index 1
                            (Decode.map
                                (\agent -> PartyAgent { agent = agent })
                                (Decode.field "agent" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown room_party " ++ constructor)
            )

type CheckpointOutcome
    = CheckpointMerged { head : String, definitions : List RoomDefinition, rebased : List String }
    | CheckpointConflicted { files : List String }
    | CheckpointClaimed { held : List String, by : String, lease : Int }

checkpointOutcomeDecoder : Decode.Decoder CheckpointOutcome
checkpointOutcomeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "merged" ->
                        Decode.index 1
                            (Decode.map3
                                (\head definitions rebased -> CheckpointMerged { head = head, definitions = definitions, rebased = rebased })
                                (Decode.field "head" Decode.string)
                                (Decode.field "definitions" (Decode.list roomDefinitionDecoder))
                                (Decode.field "rebased" (Decode.list Decode.string))
                            )

                    "conflicted" ->
                        Decode.index 1
                            (Decode.map
                                (\files -> CheckpointConflicted { files = files })
                                (Decode.field "files" (Decode.list Decode.string))
                            )

                    "claimed" ->
                        Decode.index 1
                            (Decode.map3
                                (\held by lease -> CheckpointClaimed { held = held, by = by, lease = lease })
                                (Decode.field "held" (Decode.list Decode.string))
                                (Decode.field "by" Decode.string)
                                (Decode.field "lease" Decode.int)
                            )

                    _ ->
                        Decode.fail ("unknown checkpoint_outcome " ++ constructor)
            )

type RanOutcome
    = RanDone { seconds : Float }
    | RanFailed { code : Int }
    | RanSkipped { seconds : Float }

ranOutcomeDecoder : Decode.Decoder RanOutcome
ranOutcomeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "done" ->
                        Decode.index 1
                            (Decode.map
                                (\seconds -> RanDone { seconds = seconds })
                                (Decode.field "seconds" Decode.float)
                            )

                    "failed" ->
                        Decode.index 1
                            (Decode.map
                                (\code -> RanFailed { code = code })
                                (Decode.field "code" Decode.int)
                            )

                    "skipped" ->
                        Decode.index 1
                            (Decode.map
                                (\seconds -> RanSkipped { seconds = seconds })
                                (Decode.field "seconds" Decode.float)
                            )

                    _ ->
                        Decode.fail ("unknown ran_outcome " ++ constructor)
            )

type CallOutcome
    = CallAnswered
    | CallFailed

callOutcomeDecoder : Decode.Decoder CallOutcome
callOutcomeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "answered" ->
                        Decode.succeed CallAnswered

                    "failed" ->
                        Decode.succeed CallFailed

                    _ ->
                        Decode.fail ("unknown call_outcome " ++ constructor)
            )

type CommandPulse
    = CommandWorking
    | CommandUnseen
    | CommandIdle { seconds : Float }
    | CommandOver

commandPulseDecoder : Decode.Decoder CommandPulse
commandPulseDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "working" ->
                        Decode.succeed CommandWorking

                    "unseen" ->
                        Decode.succeed CommandUnseen

                    "idle" ->
                        Decode.index 1
                            (Decode.map
                                (\seconds -> CommandIdle { seconds = seconds })
                                (Decode.field "seconds" Decode.float)
                            )

                    "over" ->
                        Decode.succeed CommandOver

                    _ ->
                        Decode.fail ("unknown command_pulse " ++ constructor)
            )

type ChatAction
    = ActionRead { path : String, lines : Maybe Int }
    | ActionSearched { pattern : String, matches : Int }
    | ActionRan { command : String, why : Maybe String, outcome : RanOutcome, output : String }
    | ActionLooked { name : String, within : List String, found : List String }
    | ActionListed { path : String, folders : Int }
    | ActionCloned { url : String, folder : String }
    | ActionOpened { folder : String }
    | ActionWorktreeMade { branch : String, base : String, path : String }
    | ActionModelSwitched { model : String }
    | ActionCalled { call : String, outcome : CallOutcome, output : String }
    | ActionFailed { why : String, unwritten : List String, output : Maybe String }
    | ActionCallsSpent { unwritten : List String }
    | ActionKept { command : String, first : String, files : List String }
    | ActionWebSearched { query : String, results : Int, output : String }
    | ActionWebRead { url : String, words : Int, output : String }
    | ActionBrowsed { step : String, url : String, output : String }
    | ActionServed { name : String, command : String, url : Maybe String }
    | ActionChangesShown
    | ActionPullOpened { pull : Pulled }
    | ActionReviewSuggested

chatActionDecoder : Decode.Decoder ChatAction
chatActionDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "read" ->
                        Decode.index 1
                            (Decode.map2
                                (\path lines -> ActionRead { path = path, lines = lines })
                                (Decode.field "path" Decode.string)
                                (Decode.oneOf [ Decode.field "lines" (Decode.nullable Decode.int), Decode.succeed Nothing ])
                            )

                    "searched" ->
                        Decode.index 1
                            (Decode.map2
                                (\pattern matches -> ActionSearched { pattern = pattern, matches = matches })
                                (Decode.field "pattern" Decode.string)
                                (Decode.field "matches" Decode.int)
                            )

                    "ran" ->
                        Decode.index 1
                            (Decode.map4
                                (\command why outcome output -> ActionRan { command = command, why = why, outcome = outcome, output = output })
                                (Decode.field "command" Decode.string)
                                (Decode.oneOf [ Decode.field "why" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                                (Decode.field "outcome" ranOutcomeDecoder)
                                (Decode.field "output" Decode.string)
                            )

                    "looked" ->
                        Decode.index 1
                            (Decode.map3
                                (\name within found -> ActionLooked { name = name, within = within, found = found })
                                (Decode.field "name" Decode.string)
                                (Decode.field "within" (Decode.list Decode.string))
                                (Decode.field "found" (Decode.list Decode.string))
                            )

                    "listed" ->
                        Decode.index 1
                            (Decode.map2
                                (\path folders -> ActionListed { path = path, folders = folders })
                                (Decode.field "path" Decode.string)
                                (Decode.field "folders" Decode.int)
                            )

                    "cloned" ->
                        Decode.index 1
                            (Decode.map2
                                (\url folder -> ActionCloned { url = url, folder = folder })
                                (Decode.field "url" Decode.string)
                                (Decode.field "folder" Decode.string)
                            )

                    "opened" ->
                        Decode.index 1
                            (Decode.map
                                (\folder -> ActionOpened { folder = folder })
                                (Decode.field "folder" Decode.string)
                            )

                    "worktree_made" ->
                        Decode.index 1
                            (Decode.map3
                                (\branch base path -> ActionWorktreeMade { branch = branch, base = base, path = path })
                                (Decode.field "branch" Decode.string)
                                (Decode.field "base" Decode.string)
                                (Decode.field "path" Decode.string)
                            )

                    "model_switched" ->
                        Decode.index 1
                            (Decode.map
                                (\model -> ActionModelSwitched { model = model })
                                (Decode.field "model" Decode.string)
                            )

                    "called" ->
                        Decode.index 1
                            (Decode.map3
                                (\call outcome output -> ActionCalled { call = call, outcome = outcome, output = output })
                                (Decode.field "call" Decode.string)
                                (Decode.field "outcome" callOutcomeDecoder)
                                (Decode.field "output" Decode.string)
                            )

                    "failed" ->
                        Decode.index 1
                            (Decode.map3
                                (\why unwritten output -> ActionFailed { why = why, unwritten = unwritten, output = output })
                                (Decode.field "why" Decode.string)
                                (Decode.field "unwritten" (Decode.list Decode.string))
                                (Decode.oneOf [ Decode.field "output" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "calls_spent" ->
                        Decode.index 1
                            (Decode.map
                                (\unwritten -> ActionCallsSpent { unwritten = unwritten })
                                (Decode.field "unwritten" (Decode.list Decode.string))
                            )

                    "kept" ->
                        Decode.index 1
                            (Decode.map3
                                (\command first files -> ActionKept { command = command, first = first, files = files })
                                (Decode.field "command" Decode.string)
                                (Decode.field "first" Decode.string)
                                (Decode.field "files" (Decode.list Decode.string))
                            )

                    "web_searched" ->
                        Decode.index 1
                            (Decode.map3
                                (\query results output -> ActionWebSearched { query = query, results = results, output = output })
                                (Decode.field "query" Decode.string)
                                (Decode.field "results" Decode.int)
                                (Decode.field "output" Decode.string)
                            )

                    "web_read" ->
                        Decode.index 1
                            (Decode.map3
                                (\url words output -> ActionWebRead { url = url, words = words, output = output })
                                (Decode.field "url" Decode.string)
                                (Decode.field "words" Decode.int)
                                (Decode.field "output" Decode.string)
                            )

                    "browsed" ->
                        Decode.index 1
                            (Decode.map3
                                (\step url output -> ActionBrowsed { step = step, url = url, output = output })
                                (Decode.field "step" Decode.string)
                                (Decode.field "url" Decode.string)
                                (Decode.field "output" Decode.string)
                            )

                    "served" ->
                        Decode.index 1
                            (Decode.map3
                                (\name command url -> ActionServed { name = name, command = command, url = url })
                                (Decode.field "name" Decode.string)
                                (Decode.field "command" Decode.string)
                                (Decode.oneOf [ Decode.field "url" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "changes_shown" ->
                        Decode.succeed ActionChangesShown

                    "pull_opened" ->
                        Decode.index 1
                            (Decode.map
                                (\pull -> ActionPullOpened { pull = pull })
                                (Decode.field "pull" pulledDecoder)
                            )

                    "review_suggested" ->
                        Decode.succeed ActionReviewSuggested

                    _ ->
                        Decode.fail ("unknown chat_action " ++ constructor)
            )

type DockSide
    = LeftDock
    | RightDock
    | BottomDock
    | CodeDock

dockSideDecoder : Decode.Decoder DockSide
dockSideDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "left" ->
                        Decode.succeed LeftDock

                    "right" ->
                        Decode.succeed RightDock

                    "bottom" ->
                        Decode.succeed BottomDock

                    "code" ->
                        Decode.succeed CodeDock

                    _ ->
                        Decode.fail ("unknown dock_side " ++ constructor)
            )

type ArrangementOp
    = PlaceView { view : String, dock : DockSide, layout : Maybe String }
    | ShowDock { dock : DockSide, layout : Maybe String }
    | HideDock { dock : DockSide, layout : Maybe String }
    | SwitchLayout { layout : String }
    | SaveLayout { name : String, from : Maybe String }
    | DeleteLayout { name : String }
    | ListLayouts
    | SwitchWorkspace { pack : String }
    | OpenObject { ref : String }

arrangementOpDecoder : Decode.Decoder ArrangementOp
arrangementOpDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "place" ->
                        Decode.index 1
                            (Decode.map3
                                (\view dock layout -> PlaceView { view = view, dock = dock, layout = layout })
                                (Decode.field "view" Decode.string)
                                (Decode.field "dock" dockSideDecoder)
                                (Decode.oneOf [ Decode.field "layout" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "show" ->
                        Decode.index 1
                            (Decode.map2
                                (\dock layout -> ShowDock { dock = dock, layout = layout })
                                (Decode.field "dock" dockSideDecoder)
                                (Decode.oneOf [ Decode.field "layout" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "hide" ->
                        Decode.index 1
                            (Decode.map2
                                (\dock layout -> HideDock { dock = dock, layout = layout })
                                (Decode.field "dock" dockSideDecoder)
                                (Decode.oneOf [ Decode.field "layout" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "switch" ->
                        Decode.index 1
                            (Decode.map
                                (\layout -> SwitchLayout { layout = layout })
                                (Decode.field "layout" Decode.string)
                            )

                    "save" ->
                        Decode.index 1
                            (Decode.map2
                                (\name from -> SaveLayout { name = name, from = from })
                                (Decode.field "name" Decode.string)
                                (Decode.oneOf [ Decode.field "from" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                            )

                    "delete" ->
                        Decode.index 1
                            (Decode.map
                                (\name -> DeleteLayout { name = name })
                                (Decode.field "name" Decode.string)
                            )

                    "list" ->
                        Decode.succeed ListLayouts

                    "workspace" ->
                        Decode.index 1
                            (Decode.map
                                (\pack -> SwitchWorkspace { pack = pack })
                                (Decode.field "pack" Decode.string)
                            )

                    "open" ->
                        Decode.index 1
                            (Decode.map
                                (\ref -> OpenObject { ref = ref })
                                (Decode.field "ref" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown arrangement_op " ++ constructor)
            )

type GoalTarget
    = Workspace { place : WorkspacePlace, surface : WorkspaceSurface }
    | Project

goalTargetDecoder : Decode.Decoder GoalTarget
goalTargetDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "workspace" ->
                        Decode.index 1
                            (Decode.map2
                                (\place surface -> Workspace { place = place, surface = surface })
                                (Decode.field "place" workspacePlaceDecoder)
                                (Decode.field "surface" workspaceSurfaceDecoder)
                            )

                    "project" ->
                        Decode.succeed Project

                    _ ->
                        Decode.fail ("unknown goal_target " ++ constructor)
            )

type Routing
    = Hints
    | Planner
    | Person

routingDecoder : Decode.Decoder Routing
routingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "hints" ->
                        Decode.succeed Hints

                    "planner" ->
                        Decode.succeed Planner

                    "person" ->
                        Decode.succeed Person

                    _ ->
                        Decode.fail ("unknown routing " ++ constructor)
            )

type WidgetAim
    = AimsNew
    | AimsChange { widget : WidgetId }

widgetAimDecoder : Decode.Decoder WidgetAim
widgetAimDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "new" ->
                        Decode.succeed AimsNew

                    "change" ->
                        Decode.index 1
                            (Decode.map
                                (\widget -> AimsChange { widget = widget })
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                            )

                    _ ->
                        Decode.fail ("unknown widget_aim " ++ constructor)
            )

type AimedBy
    = AimedByWords
    | AimedByModel

aimedByDecoder : Decode.Decoder AimedBy
aimedByDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "words" ->
                        Decode.succeed AimedByWords

                    "model" ->
                        Decode.succeed AimedByModel

                    _ ->
                        Decode.fail ("unknown aimed_by " ++ constructor)
            )

type AgentRole
    = WidgetMaker

agentRoleDecoder : Decode.Decoder AgentRole
agentRoleDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "widget_maker" ->
                        Decode.succeed WidgetMaker

                    _ ->
                        Decode.fail ("unknown agent_role " ++ constructor)
            )

type Unshown
    = UnshownBinary
    | UnshownTooLarge

unshownDecoder : Decode.Decoder Unshown
unshownDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "binary" ->
                        Decode.succeed UnshownBinary

                    "too_large" ->
                        Decode.succeed UnshownTooLarge

                    _ ->
                        Decode.fail ("unknown unshown " ++ constructor)
            )

type SetAside
    = SetAsideTooLarge
    | SetAsideNotUtf8
    | SetAsideNotJson { report : String }
    | SetAsideNotEvent { report : String }

setAsideDecoder : Decode.Decoder SetAside
setAsideDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "too_large" ->
                        Decode.succeed SetAsideTooLarge

                    "not_utf8" ->
                        Decode.succeed SetAsideNotUtf8

                    "not_json" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> SetAsideNotJson { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "not_event" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> SetAsideNotEvent { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown set_aside " ++ constructor)
            )

type Problem
    = CommandNotJson { report : String }
    | CommandUnreadable { fault : Fault }
    | FrameUnsendable { kind : String, seq : Maybe Int, bytes : Int }
    | RouterNotConnected
    | DiffNotFound { diff : DiffId }
    | DiffSettled { diff : DiffId }
    | DiffOutdated { diff : DiffId, path : String }
    | DiffFileUnknown { diff : DiffId, file : String }
    | DiffFileDecided { diff : DiffId, file : String }
    | DiffOnDisk { diff : DiffId }
    | DiscardOutdated { diff : DiffId, path : String }
    | DecisionNotFound { decision : DecisionId }
    | DecisionSettled { decision : DecisionId }
    | PathOutside { path : String }
    | FileMissing { path : String }
    | FileBinary { path : String }
    | FileTooLarge { path : String, size : Int }
    | FileChanged { path : String }
    | CheckoutGone { path : String }
    | NoChanges { path : String }
    | StaleLease { task : Int, seen : Int, current : Int }
    | RoomNotFound { conversation : ConversationId }
    | RoomTaskNotFound { task : Int }
    | RoomTaskHeld { task : Int, agent : String }
    | RoomTaskUntitled
    | RoomAgentUnknown { agent : String }
    | RoomNotABuilder { agent : String }
    | RoomRolesNotYours { agent : String, owner : String }
    | RoomOwnerOnly
    | RoomBringRefused { report : String }
    | PlanOwnerOnly { report : String }
    | HeardUnanswered { report : String }
    | RoomHopsSpent { hops : Int }
    | WidgetRejectedEvent { widget : WidgetId, failure : WidgetFailure }
    | WidgetPathUnreadable { widget : WidgetId }
    | WidgetNotRunning { widget : WidgetId }
    | IntegrationUnknown { integration : String }
    | IntegrationUnavailable { integration : String }
    | FolderUntrusted { integration : String }
    | IntegrationNeedsLogin { integration : String, url : String }
    | IntegrationNeedsSecrets { integration : String, variables : List String }
    | SecretRefused { integration : String, variable : String, report : String }
    | IntegrationUnchanged { integration : String, report : String }
    | WidgetUnrestorable { widget : WidgetId, report : String }
    | ToolFailed { integration : String, tool : String, report : String }
    | ModelNotConfigured { setup : ModelSetup }
    | ModelFailed { fault : ModelFault }
    | ModelSentNoModule { attempts : Int }
    | WidgetUnanswered { widget : WidgetId, seconds : Int }
    | WidgetBuildFailed { widget : WidgetId, attempts : Int, failure : WidgetFailure }
    | WidgetNameInvalid { name : String }
    | WidgetNameReserved { name : String }
    | WidgetExists { widget : WidgetId }
    | WidgetUnwritable { widget : WidgetId }
    | ToolUnknown { integration : String, tool : String }
    | SourceUnknown { source : String }
    | WrongChannel { kind : String }
    | CommentEmpty
    | CommentTooLong { length : Int }
    | ThreadNotFound { thread : CommentId }
    | ThreadClosed { thread : CommentId }
    | RoomInvalid { room : String }
    | TargetInvalid { target : String }
    | NameEmpty
    | NameTooLong { name : String }
    | NameNotText { name : String }
    | OwnerOnly
    | TrustUnsaved { path : String, report : String }
    | PairingCodeUnknown
    | PairingCodeUsed
    | PairingCodeExpired
    | PairingLocked
    | PairingUnsaved { report : String }
    | DeviceUnpaired
    | CredentialRevoked { device : DeviceId }
    | DeviceUnknown { device : DeviceId }
    | DeviceOnly
    | WifiUnavailable { report : String }
    | WifiUnsaved { path : String, report : String }
    | CloudUnconfigured
    | CloudLocalOff
    | CloudProviderOff { provider : String }
    | CloudNoSso { domain : String }
    | CloudEmailInvalid { email : String }
    | CloudNotSigningIn
    | CloudSignedOut
    | CloudUnreachable { report : String }
    | CloudRefused { code : String }
    | CompanyDomainTaken
    | CompanyNotAtWork
    | CompanySignInAgain
    | CloudDeviceUnknown { device : String }
    | PushSubscriptionRefused { refusal : SubscriptionRefusal }
    | PushUnavailable { report : String }
    | PushFailed { device : DeviceId, report : String }
    | VersionConflict { path : String, version : String }
    | ViewFailed { call : String, failure : WidgetFailure }
    | ConsentNotFound { consent : ConsentId }
    | ConsentSettled { consent : ConsentId }
    | ConflictNotFound { diff : DiffId }
    | ConflictSettled { diff : DiffId }
    | GoalNotRunning { goal : GoalId }
    | GoalNotFound { goal : GoalId }
    | GoalStillRunning { goal : GoalId }
    | GoalNotSpent { goal : GoalId }
    | BudgetBelowSpent { goal : GoalId, spent : Int, budget : Int }
    | AgentNotRunning { agent : AgentId }
    | AgentNotRetryable { agent : AgentId }
    | NothingToRewind { goal : GoalId }
    | NothingToUndo { goal : GoalId }
    | SettingRefused { goal : GoalId, report : String }
    | AgentNotFound { agent : AgentId }
    | NotAtWheel { goal : GoalId, holder : Maybe Steerer }
    | InterjectionNotFound { interjection : InterjectionId }
    | InterjectionSettled { interjection : InterjectionId }
    | CommentNotFound { comment : CommentId }
    | CommentInstructed { comment : CommentId }
    | NotASteerer { person : String }
    | ConversationNotFound { conversation : ConversationId }
    | ConversationGone { conversation : ConversationId }
    | TurnNotFound { conversation : ConversationId, turn : String }
    | TurnEmpty
    | ChatPlaceRefused { refusal : PlaceRefusal, report : String }
    | DictationUnavailable { missing : DictationMissing }
    | DictationFailed { report : String }
    | ClipRefused { clip : ClipId, report : String }
    | RelayRefused { project : String, report : String }
    | ProjectUnopened { key : String, project : String, cause : UnopenedCause, report : String }
    | TurnTooLong { length : Int }
    | AttachmentRefused { name : String, report : String }
    | CorrectionRefused { report : String }
    | CommandNotRunning { command : String }
    | QuestionNotRunning { question : QuestionId }
    | ProviderActionUnavailable { action : ProviderAction }
    | TitleEmpty
    | TitleTooLong { length : Int }
    | ContextRefused { error : Decode.Value }
    | SecretLeft { conversation : ConversationId, shape : String }
    | ThreadsUnwritable { path : String, report : String }
    | SettingsUnwritable { path : String, report : String }
    | LayoutUnreadable { report : String }
    | LayoutUnsaved { path : String, report : String }
    | ProposalNotFound { proposal : ProposalId }
    | ProposalSettled { proposal : ProposalId }
    | LayerUnwritten { path : String, report : String }
    | PullNotFound { pull : PullId }
    | PullSettled { pull : PullId }
    | PullDeclined { pull : PullId }
    | PullNoteEmpty { pull : PullId }
    | ReviewMissing
    | ReviewEmpty
    | ReviewUnsent { report : String }
    | RemarkEmpty
    | RemarkSettled
    | RemarkMisplaced { path : String, line : Int }
    | PullUnwritten { pull : PullId, report : String }
    | AccessNotFound { access : AccessId }
    | AccessSettled { access : AccessId }
    | NotAnApprover { capability : String }
    | AccessUnwritten { path : String, report : String }
    | NotPermitted { right : String, role : TeamRole }
    | AlreadyRuled { item : ReviewItem }
    | GithubNotConnected { person : String }
    | GithubTokenEmpty
    | SecretUnsaved { report : String }
    | InviteUnknown { invite : String }
    | InviteRoleUnknown { role : String }
    | InviteRoleAbove { role : TeamRole, inviter : TeamRole }
    | InviteChatUnknown { chat : String }
    | InviteUnreachable
    | InviteCompanyOnly
    | InviteNoCompany
    | OutsideChat { beyond : BeyondChat }
    | HiddenFromGuests { path : String }
    | AdmissionEnded
    | RosterUnwritten { path : String, report : String }
    | EvidenceUnexported { report : String }
    | StoreFailed { report : String }

problemDecoder : Decode.Decoder Problem
problemDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "command_not_json" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> CommandNotJson { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "command_unreadable" ->
                        Decode.index 1
                            (Decode.map
                                (\fault -> CommandUnreadable { fault = fault })
                                (Decode.field "fault" faultDecoder)
                            )

                    "frame_unsendable" ->
                        Decode.index 1
                            (Decode.map3
                                (\kind seq bytes -> FrameUnsendable { kind = kind, seq = seq, bytes = bytes })
                                (Decode.field "kind" Decode.string)
                                (Decode.oneOf [ Decode.field "seq" (Decode.nullable Decode.int), Decode.succeed Nothing ])
                                (Decode.field "bytes" Decode.int)
                            )

                    "router_not_connected" ->
                        Decode.succeed RouterNotConnected

                    "diff_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\diff -> DiffNotFound { diff = diff })
                                (Decode.field "diff" (Decode.map DiffId Decode.string))
                            )

                    "diff_settled" ->
                        Decode.index 1
                            (Decode.map
                                (\diff -> DiffSettled { diff = diff })
                                (Decode.field "diff" (Decode.map DiffId Decode.string))
                            )

                    "diff_outdated" ->
                        Decode.index 1
                            (Decode.map2
                                (\diff path -> DiffOutdated { diff = diff, path = path })
                                (Decode.field "diff" (Decode.map DiffId Decode.string))
                                (Decode.field "path" Decode.string)
                            )

                    "diff_file_unknown" ->
                        Decode.index 1
                            (Decode.map2
                                (\diff file -> DiffFileUnknown { diff = diff, file = file })
                                (Decode.field "diff" (Decode.map DiffId Decode.string))
                                (Decode.field "file" Decode.string)
                            )

                    "diff_file_decided" ->
                        Decode.index 1
                            (Decode.map2
                                (\diff file -> DiffFileDecided { diff = diff, file = file })
                                (Decode.field "diff" (Decode.map DiffId Decode.string))
                                (Decode.field "file" Decode.string)
                            )

                    "diff_on_disk" ->
                        Decode.index 1
                            (Decode.map
                                (\diff -> DiffOnDisk { diff = diff })
                                (Decode.field "diff" (Decode.map DiffId Decode.string))
                            )

                    "discard_outdated" ->
                        Decode.index 1
                            (Decode.map2
                                (\diff path -> DiscardOutdated { diff = diff, path = path })
                                (Decode.field "diff" (Decode.map DiffId Decode.string))
                                (Decode.field "path" Decode.string)
                            )

                    "decision_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\decision -> DecisionNotFound { decision = decision })
                                (Decode.field "decision" (Decode.map DecisionId Decode.string))
                            )

                    "decision_settled" ->
                        Decode.index 1
                            (Decode.map
                                (\decision -> DecisionSettled { decision = decision })
                                (Decode.field "decision" (Decode.map DecisionId Decode.string))
                            )

                    "path_outside" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> PathOutside { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "file_missing" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> FileMissing { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "file_binary" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> FileBinary { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "file_too_large" ->
                        Decode.index 1
                            (Decode.map2
                                (\path size -> FileTooLarge { path = path, size = size })
                                (Decode.field "path" Decode.string)
                                (Decode.field "size" Decode.int)
                            )

                    "file_changed" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> FileChanged { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "checkout_gone" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> CheckoutGone { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "no_changes" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> NoChanges { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "stale_lease" ->
                        Decode.index 1
                            (Decode.map3
                                (\task seen current -> StaleLease { task = task, seen = seen, current = current })
                                (Decode.field "task" Decode.int)
                                (Decode.field "seen" Decode.int)
                                (Decode.field "current" Decode.int)
                            )

                    "room_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\conversation -> RoomNotFound { conversation = conversation })
                                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                            )

                    "room_task_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\task -> RoomTaskNotFound { task = task })
                                (Decode.field "task" Decode.int)
                            )

                    "room_task_held" ->
                        Decode.index 1
                            (Decode.map2
                                (\task agent -> RoomTaskHeld { task = task, agent = agent })
                                (Decode.field "task" Decode.int)
                                (Decode.field "agent" Decode.string)
                            )

                    "room_task_untitled" ->
                        Decode.succeed RoomTaskUntitled

                    "room_agent_unknown" ->
                        Decode.index 1
                            (Decode.map
                                (\agent -> RoomAgentUnknown { agent = agent })
                                (Decode.field "agent" Decode.string)
                            )

                    "room_not_a_builder" ->
                        Decode.index 1
                            (Decode.map
                                (\agent -> RoomNotABuilder { agent = agent })
                                (Decode.field "agent" Decode.string)
                            )

                    "room_roles_not_yours" ->
                        Decode.index 1
                            (Decode.map2
                                (\agent owner -> RoomRolesNotYours { agent = agent, owner = owner })
                                (Decode.field "agent" Decode.string)
                                (Decode.field "owner" Decode.string)
                            )

                    "room_owner_only" ->
                        Decode.succeed RoomOwnerOnly

                    "room_bring_refused" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> RoomBringRefused { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "plan_owner_only" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> PlanOwnerOnly { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "heard_unanswered" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> HeardUnanswered { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "room_hops_spent" ->
                        Decode.index 1
                            (Decode.map
                                (\hops -> RoomHopsSpent { hops = hops })
                                (Decode.field "hops" Decode.int)
                            )

                    "widget_rejected_event" ->
                        Decode.index 1
                            (Decode.map2
                                (\widget failure -> WidgetRejectedEvent { widget = widget, failure = failure })
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                                (Decode.field "failure" widgetFailureDecoder)
                            )

                    "widget_path_unreadable" ->
                        Decode.index 1
                            (Decode.map
                                (\widget -> WidgetPathUnreadable { widget = widget })
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                            )

                    "widget_not_running" ->
                        Decode.index 1
                            (Decode.map
                                (\widget -> WidgetNotRunning { widget = widget })
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                            )

                    "integration_unknown" ->
                        Decode.index 1
                            (Decode.map
                                (\integration -> IntegrationUnknown { integration = integration })
                                (Decode.field "integration" Decode.string)
                            )

                    "integration_unavailable" ->
                        Decode.index 1
                            (Decode.map
                                (\integration -> IntegrationUnavailable { integration = integration })
                                (Decode.field "integration" Decode.string)
                            )

                    "folder_untrusted" ->
                        Decode.index 1
                            (Decode.map
                                (\integration -> FolderUntrusted { integration = integration })
                                (Decode.field "integration" Decode.string)
                            )

                    "integration_needs_login" ->
                        Decode.index 1
                            (Decode.map2
                                (\integration url -> IntegrationNeedsLogin { integration = integration, url = url })
                                (Decode.field "integration" Decode.string)
                                (Decode.field "url" Decode.string)
                            )

                    "integration_needs_secrets" ->
                        Decode.index 1
                            (Decode.map2
                                (\integration variables -> IntegrationNeedsSecrets { integration = integration, variables = variables })
                                (Decode.field "integration" Decode.string)
                                (Decode.field "variables" (Decode.list Decode.string))
                            )

                    "secret_refused" ->
                        Decode.index 1
                            (Decode.map3
                                (\integration variable report -> SecretRefused { integration = integration, variable = variable, report = report })
                                (Decode.field "integration" Decode.string)
                                (Decode.field "variable" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    "integration_unchanged" ->
                        Decode.index 1
                            (Decode.map2
                                (\integration report -> IntegrationUnchanged { integration = integration, report = report })
                                (Decode.field "integration" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    "widget_unrestorable" ->
                        Decode.index 1
                            (Decode.map2
                                (\widget report -> WidgetUnrestorable { widget = widget, report = report })
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                                (Decode.field "report" Decode.string)
                            )

                    "tool_failed" ->
                        Decode.index 1
                            (Decode.map3
                                (\integration tool report -> ToolFailed { integration = integration, tool = tool, report = report })
                                (Decode.field "integration" Decode.string)
                                (Decode.field "tool" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    "model_not_configured" ->
                        Decode.index 1
                            (Decode.map
                                (\setup -> ModelNotConfigured { setup = setup })
                                (Decode.field "setup" modelSetupDecoder)
                            )

                    "model_failed" ->
                        Decode.index 1
                            (Decode.map
                                (\fault -> ModelFailed { fault = fault })
                                (Decode.field "fault" modelFaultDecoder)
                            )

                    "model_sent_no_module" ->
                        Decode.index 1
                            (Decode.map
                                (\attempts -> ModelSentNoModule { attempts = attempts })
                                (Decode.field "attempts" Decode.int)
                            )

                    "widget_unanswered" ->
                        Decode.index 1
                            (Decode.map2
                                (\widget seconds -> WidgetUnanswered { widget = widget, seconds = seconds })
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                                (Decode.field "seconds" Decode.int)
                            )

                    "widget_build_failed" ->
                        Decode.index 1
                            (Decode.map3
                                (\widget attempts failure -> WidgetBuildFailed { widget = widget, attempts = attempts, failure = failure })
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                                (Decode.field "attempts" Decode.int)
                                (Decode.field "failure" widgetFailureDecoder)
                            )

                    "widget_name_invalid" ->
                        Decode.index 1
                            (Decode.map
                                (\name -> WidgetNameInvalid { name = name })
                                (Decode.field "name" Decode.string)
                            )

                    "widget_name_reserved" ->
                        Decode.index 1
                            (Decode.map
                                (\name -> WidgetNameReserved { name = name })
                                (Decode.field "name" Decode.string)
                            )

                    "widget_exists" ->
                        Decode.index 1
                            (Decode.map
                                (\widget -> WidgetExists { widget = widget })
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                            )

                    "widget_unwritable" ->
                        Decode.index 1
                            (Decode.map
                                (\widget -> WidgetUnwritable { widget = widget })
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                            )

                    "tool_unknown" ->
                        Decode.index 1
                            (Decode.map2
                                (\integration tool -> ToolUnknown { integration = integration, tool = tool })
                                (Decode.field "integration" Decode.string)
                                (Decode.field "tool" Decode.string)
                            )

                    "source_unknown" ->
                        Decode.index 1
                            (Decode.map
                                (\source -> SourceUnknown { source = source })
                                (Decode.field "source" Decode.string)
                            )

                    "wrong_channel" ->
                        Decode.index 1
                            (Decode.map
                                (\kind -> WrongChannel { kind = kind })
                                (Decode.field "kind" Decode.string)
                            )

                    "comment_empty" ->
                        Decode.succeed CommentEmpty

                    "comment_too_long" ->
                        Decode.index 1
                            (Decode.map
                                (\length -> CommentTooLong { length = length })
                                (Decode.field "length" Decode.int)
                            )

                    "thread_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\thread -> ThreadNotFound { thread = thread })
                                (Decode.field "thread" (Decode.map CommentId Decode.string))
                            )

                    "thread_closed" ->
                        Decode.index 1
                            (Decode.map
                                (\thread -> ThreadClosed { thread = thread })
                                (Decode.field "thread" (Decode.map CommentId Decode.string))
                            )

                    "room_invalid" ->
                        Decode.index 1
                            (Decode.map
                                (\room -> RoomInvalid { room = room })
                                (Decode.field "room" Decode.string)
                            )

                    "target_invalid" ->
                        Decode.index 1
                            (Decode.map
                                (\target -> TargetInvalid { target = target })
                                (Decode.field "target" Decode.string)
                            )

                    "name_empty" ->
                        Decode.succeed NameEmpty

                    "name_too_long" ->
                        Decode.index 1
                            (Decode.map
                                (\name -> NameTooLong { name = name })
                                (Decode.field "name" Decode.string)
                            )

                    "name_not_text" ->
                        Decode.index 1
                            (Decode.map
                                (\name -> NameNotText { name = name })
                                (Decode.field "name" Decode.string)
                            )

                    "owner_only" ->
                        Decode.succeed OwnerOnly

                    "trust_unsaved" ->
                        Decode.index 1
                            (Decode.map2
                                (\path report -> TrustUnsaved { path = path, report = report })
                                (Decode.field "path" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    "pairing_code_unknown" ->
                        Decode.succeed PairingCodeUnknown

                    "pairing_code_used" ->
                        Decode.succeed PairingCodeUsed

                    "pairing_code_expired" ->
                        Decode.succeed PairingCodeExpired

                    "pairing_locked" ->
                        Decode.succeed PairingLocked

                    "pairing_unsaved" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> PairingUnsaved { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "device_unpaired" ->
                        Decode.succeed DeviceUnpaired

                    "credential_revoked" ->
                        Decode.index 1
                            (Decode.map
                                (\device -> CredentialRevoked { device = device })
                                (Decode.field "device" (Decode.map DeviceId Decode.string))
                            )

                    "device_unknown" ->
                        Decode.index 1
                            (Decode.map
                                (\device -> DeviceUnknown { device = device })
                                (Decode.field "device" (Decode.map DeviceId Decode.string))
                            )

                    "device_only" ->
                        Decode.succeed DeviceOnly

                    "wifi_unavailable" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> WifiUnavailable { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "wifi_unsaved" ->
                        Decode.index 1
                            (Decode.map2
                                (\path report -> WifiUnsaved { path = path, report = report })
                                (Decode.field "path" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    "cloud_unconfigured" ->
                        Decode.succeed CloudUnconfigured

                    "cloud_local_off" ->
                        Decode.succeed CloudLocalOff

                    "cloud_provider_off" ->
                        Decode.index 1
                            (Decode.map
                                (\provider -> CloudProviderOff { provider = provider })
                                (Decode.field "provider" Decode.string)
                            )

                    "cloud_no_sso" ->
                        Decode.index 1
                            (Decode.map
                                (\domain -> CloudNoSso { domain = domain })
                                (Decode.field "domain" Decode.string)
                            )

                    "cloud_email_invalid" ->
                        Decode.index 1
                            (Decode.map
                                (\email -> CloudEmailInvalid { email = email })
                                (Decode.field "email" Decode.string)
                            )

                    "cloud_not_signing_in" ->
                        Decode.succeed CloudNotSigningIn

                    "cloud_signed_out" ->
                        Decode.succeed CloudSignedOut

                    "cloud_unreachable" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> CloudUnreachable { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "cloud_refused" ->
                        Decode.index 1
                            (Decode.map
                                (\code -> CloudRefused { code = code })
                                (Decode.field "code" Decode.string)
                            )

                    "company_domain_taken" ->
                        Decode.succeed CompanyDomainTaken

                    "company_not_at_work" ->
                        Decode.succeed CompanyNotAtWork

                    "company_sign_in_again" ->
                        Decode.succeed CompanySignInAgain

                    "cloud_device_unknown" ->
                        Decode.index 1
                            (Decode.map
                                (\device -> CloudDeviceUnknown { device = device })
                                (Decode.field "device" Decode.string)
                            )

                    "push_subscription_refused" ->
                        Decode.index 1
                            (Decode.map
                                (\refusal -> PushSubscriptionRefused { refusal = refusal })
                                (Decode.field "refusal" subscriptionRefusalDecoder)
                            )

                    "push_unavailable" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> PushUnavailable { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "push_failed" ->
                        Decode.index 1
                            (Decode.map2
                                (\device report -> PushFailed { device = device, report = report })
                                (Decode.field "device" (Decode.map DeviceId Decode.string))
                                (Decode.field "report" Decode.string)
                            )

                    "version_conflict" ->
                        Decode.index 1
                            (Decode.map2
                                (\path version -> VersionConflict { path = path, version = version })
                                (Decode.field "path" Decode.string)
                                (Decode.field "version" Decode.string)
                            )

                    "view_failed" ->
                        Decode.index 1
                            (Decode.map2
                                (\call failure -> ViewFailed { call = call, failure = failure })
                                (Decode.field "call" Decode.string)
                                (Decode.field "failure" widgetFailureDecoder)
                            )

                    "consent_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\consent -> ConsentNotFound { consent = consent })
                                (Decode.field "consent" (Decode.map ConsentId Decode.string))
                            )

                    "consent_settled" ->
                        Decode.index 1
                            (Decode.map
                                (\consent -> ConsentSettled { consent = consent })
                                (Decode.field "consent" (Decode.map ConsentId Decode.string))
                            )

                    "conflict_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\diff -> ConflictNotFound { diff = diff })
                                (Decode.field "diff" (Decode.map DiffId Decode.string))
                            )

                    "conflict_settled" ->
                        Decode.index 1
                            (Decode.map
                                (\diff -> ConflictSettled { diff = diff })
                                (Decode.field "diff" (Decode.map DiffId Decode.string))
                            )

                    "goal_not_running" ->
                        Decode.index 1
                            (Decode.map
                                (\goal -> GoalNotRunning { goal = goal })
                                (Decode.field "goal" (Decode.map GoalId Decode.string))
                            )

                    "goal_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\goal -> GoalNotFound { goal = goal })
                                (Decode.field "goal" (Decode.map GoalId Decode.string))
                            )

                    "goal_still_running" ->
                        Decode.index 1
                            (Decode.map
                                (\goal -> GoalStillRunning { goal = goal })
                                (Decode.field "goal" (Decode.map GoalId Decode.string))
                            )

                    "goal_not_spent" ->
                        Decode.index 1
                            (Decode.map
                                (\goal -> GoalNotSpent { goal = goal })
                                (Decode.field "goal" (Decode.map GoalId Decode.string))
                            )

                    "budget_below_spent" ->
                        Decode.index 1
                            (Decode.map3
                                (\goal spent budget -> BudgetBelowSpent { goal = goal, spent = spent, budget = budget })
                                (Decode.field "goal" (Decode.map GoalId Decode.string))
                                (Decode.field "spent" Decode.int)
                                (Decode.field "budget" Decode.int)
                            )

                    "agent_not_running" ->
                        Decode.index 1
                            (Decode.map
                                (\agent -> AgentNotRunning { agent = agent })
                                (Decode.field "agent" (Decode.map AgentId Decode.string))
                            )

                    "agent_not_retryable" ->
                        Decode.index 1
                            (Decode.map
                                (\agent -> AgentNotRetryable { agent = agent })
                                (Decode.field "agent" (Decode.map AgentId Decode.string))
                            )

                    "nothing_to_rewind" ->
                        Decode.index 1
                            (Decode.map
                                (\goal -> NothingToRewind { goal = goal })
                                (Decode.field "goal" (Decode.map GoalId Decode.string))
                            )

                    "nothing_to_undo" ->
                        Decode.index 1
                            (Decode.map
                                (\goal -> NothingToUndo { goal = goal })
                                (Decode.field "goal" (Decode.map GoalId Decode.string))
                            )

                    "setting_refused" ->
                        Decode.index 1
                            (Decode.map2
                                (\goal report -> SettingRefused { goal = goal, report = report })
                                (Decode.field "goal" (Decode.map GoalId Decode.string))
                                (Decode.field "report" Decode.string)
                            )

                    "agent_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\agent -> AgentNotFound { agent = agent })
                                (Decode.field "agent" (Decode.map AgentId Decode.string))
                            )

                    "not_at_wheel" ->
                        Decode.index 1
                            (Decode.map2
                                (\goal holder -> NotAtWheel { goal = goal, holder = holder })
                                (Decode.field "goal" (Decode.map GoalId Decode.string))
                                (Decode.oneOf [ Decode.field "holder" (Decode.nullable steererDecoder), Decode.succeed Nothing ])
                            )

                    "interjection_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\interjection -> InterjectionNotFound { interjection = interjection })
                                (Decode.field "interjection" (Decode.map InterjectionId Decode.string))
                            )

                    "interjection_settled" ->
                        Decode.index 1
                            (Decode.map
                                (\interjection -> InterjectionSettled { interjection = interjection })
                                (Decode.field "interjection" (Decode.map InterjectionId Decode.string))
                            )

                    "comment_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\comment -> CommentNotFound { comment = comment })
                                (Decode.field "comment" (Decode.map CommentId Decode.string))
                            )

                    "comment_instructed" ->
                        Decode.index 1
                            (Decode.map
                                (\comment -> CommentInstructed { comment = comment })
                                (Decode.field "comment" (Decode.map CommentId Decode.string))
                            )

                    "not_a_steerer" ->
                        Decode.index 1
                            (Decode.map
                                (\person -> NotASteerer { person = person })
                                (Decode.field "person" Decode.string)
                            )

                    "conversation_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\conversation -> ConversationNotFound { conversation = conversation })
                                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                            )

                    "conversation_gone" ->
                        Decode.index 1
                            (Decode.map
                                (\conversation -> ConversationGone { conversation = conversation })
                                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                            )

                    "turn_not_found" ->
                        Decode.index 1
                            (Decode.map2
                                (\conversation turn -> TurnNotFound { conversation = conversation, turn = turn })
                                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                                (Decode.field "turn" Decode.string)
                            )

                    "turn_empty" ->
                        Decode.succeed TurnEmpty

                    "chat_place_refused" ->
                        Decode.index 1
                            (Decode.map2
                                (\refusal report -> ChatPlaceRefused { refusal = refusal, report = report })
                                (Decode.field "refusal" placeRefusalDecoder)
                                (Decode.field "report" Decode.string)
                            )

                    "dictation_unavailable" ->
                        Decode.index 1
                            (Decode.map
                                (\missing -> DictationUnavailable { missing = missing })
                                (Decode.field "missing" dictationMissingDecoder)
                            )

                    "dictation_failed" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> DictationFailed { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "clip_refused" ->
                        Decode.index 1
                            (Decode.map2
                                (\clip report -> ClipRefused { clip = clip, report = report })
                                (Decode.field "clip" (Decode.map ClipId Decode.string))
                                (Decode.field "report" Decode.string)
                            )

                    "relay_refused" ->
                        Decode.index 1
                            (Decode.map2
                                (\project report -> RelayRefused { project = project, report = report })
                                (Decode.field "project" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    "project_unopened" ->
                        Decode.index 1
                            (Decode.map4
                                (\key project cause report -> ProjectUnopened { key = key, project = project, cause = cause, report = report })
                                (Decode.field "key" Decode.string)
                                (Decode.field "project" Decode.string)
                                (Decode.field "cause" unopenedCauseDecoder)
                                (Decode.field "report" Decode.string)
                            )

                    "turn_too_long" ->
                        Decode.index 1
                            (Decode.map
                                (\length -> TurnTooLong { length = length })
                                (Decode.field "length" Decode.int)
                            )

                    "attachment_refused" ->
                        Decode.index 1
                            (Decode.map2
                                (\name report -> AttachmentRefused { name = name, report = report })
                                (Decode.field "name" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    "correction_refused" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> CorrectionRefused { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "command_not_running" ->
                        Decode.index 1
                            (Decode.map
                                (\command -> CommandNotRunning { command = command })
                                (Decode.field "command" Decode.string)
                            )

                    "question_not_running" ->
                        Decode.index 1
                            (Decode.map
                                (\question -> QuestionNotRunning { question = question })
                                (Decode.field "question" (Decode.map QuestionId Decode.string))
                            )

                    "provider_action_unavailable" ->
                        Decode.index 1
                            (Decode.map
                                (\action -> ProviderActionUnavailable { action = action })
                                (Decode.field "action" providerActionDecoder)
                            )

                    "title_empty" ->
                        Decode.succeed TitleEmpty

                    "title_too_long" ->
                        Decode.index 1
                            (Decode.map
                                (\length -> TitleTooLong { length = length })
                                (Decode.field "length" Decode.int)
                            )

                    "context_refused" ->
                        Decode.index 1
                            (Decode.map
                                (\error -> ContextRefused { error = error })
                                (Decode.field "error" Decode.value)
                            )

                    "secret_left" ->
                        Decode.index 1
                            (Decode.map2
                                (\conversation shape -> SecretLeft { conversation = conversation, shape = shape })
                                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                                (Decode.field "shape" Decode.string)
                            )

                    "threads_unwritable" ->
                        Decode.index 1
                            (Decode.map2
                                (\path report -> ThreadsUnwritable { path = path, report = report })
                                (Decode.field "path" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    "settings_unwritable" ->
                        Decode.index 1
                            (Decode.map2
                                (\path report -> SettingsUnwritable { path = path, report = report })
                                (Decode.field "path" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    "layout_unreadable" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> LayoutUnreadable { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "layout_unsaved" ->
                        Decode.index 1
                            (Decode.map2
                                (\path report -> LayoutUnsaved { path = path, report = report })
                                (Decode.field "path" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    "proposal_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\proposal -> ProposalNotFound { proposal = proposal })
                                (Decode.field "proposal" (Decode.map ProposalId Decode.string))
                            )

                    "proposal_settled" ->
                        Decode.index 1
                            (Decode.map
                                (\proposal -> ProposalSettled { proposal = proposal })
                                (Decode.field "proposal" (Decode.map ProposalId Decode.string))
                            )

                    "layer_unwritten" ->
                        Decode.index 1
                            (Decode.map2
                                (\path report -> LayerUnwritten { path = path, report = report })
                                (Decode.field "path" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    "pull_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\pull -> PullNotFound { pull = pull })
                                (Decode.field "pull" (Decode.map PullId Decode.string))
                            )

                    "pull_settled" ->
                        Decode.index 1
                            (Decode.map
                                (\pull -> PullSettled { pull = pull })
                                (Decode.field "pull" (Decode.map PullId Decode.string))
                            )

                    "pull_declined" ->
                        Decode.index 1
                            (Decode.map
                                (\pull -> PullDeclined { pull = pull })
                                (Decode.field "pull" (Decode.map PullId Decode.string))
                            )

                    "pull_note_empty" ->
                        Decode.index 1
                            (Decode.map
                                (\pull -> PullNoteEmpty { pull = pull })
                                (Decode.field "pull" (Decode.map PullId Decode.string))
                            )

                    "review_missing" ->
                        Decode.succeed ReviewMissing

                    "review_empty" ->
                        Decode.succeed ReviewEmpty

                    "review_unsent" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> ReviewUnsent { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "remark_empty" ->
                        Decode.succeed RemarkEmpty

                    "remark_settled" ->
                        Decode.succeed RemarkSettled

                    "remark_misplaced" ->
                        Decode.index 1
                            (Decode.map2
                                (\path line -> RemarkMisplaced { path = path, line = line })
                                (Decode.field "path" Decode.string)
                                (Decode.field "line" Decode.int)
                            )

                    "pull_unwritten" ->
                        Decode.index 1
                            (Decode.map2
                                (\pull report -> PullUnwritten { pull = pull, report = report })
                                (Decode.field "pull" (Decode.map PullId Decode.string))
                                (Decode.field "report" Decode.string)
                            )

                    "access_not_found" ->
                        Decode.index 1
                            (Decode.map
                                (\access -> AccessNotFound { access = access })
                                (Decode.field "access" (Decode.map AccessId Decode.string))
                            )

                    "access_settled" ->
                        Decode.index 1
                            (Decode.map
                                (\access -> AccessSettled { access = access })
                                (Decode.field "access" (Decode.map AccessId Decode.string))
                            )

                    "not_an_approver" ->
                        Decode.index 1
                            (Decode.map
                                (\capability -> NotAnApprover { capability = capability })
                                (Decode.field "capability" Decode.string)
                            )

                    "access_unwritten" ->
                        Decode.index 1
                            (Decode.map2
                                (\path report -> AccessUnwritten { path = path, report = report })
                                (Decode.field "path" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    "not_permitted" ->
                        Decode.index 1
                            (Decode.map2
                                (\right role -> NotPermitted { right = right, role = role })
                                (Decode.field "right" Decode.string)
                                (Decode.field "role" teamRoleDecoder)
                            )

                    "already_ruled" ->
                        Decode.index 1
                            (Decode.map
                                (\item -> AlreadyRuled { item = item })
                                (Decode.field "item" reviewItemDecoder)
                            )

                    "github_not_connected" ->
                        Decode.index 1
                            (Decode.map
                                (\person -> GithubNotConnected { person = person })
                                (Decode.field "person" Decode.string)
                            )

                    "github_token_empty" ->
                        Decode.succeed GithubTokenEmpty

                    "secret_unsaved" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> SecretUnsaved { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "invite_unknown" ->
                        Decode.index 1
                            (Decode.map
                                (\invite -> InviteUnknown { invite = invite })
                                (Decode.field "invite" Decode.string)
                            )

                    "invite_role_unknown" ->
                        Decode.index 1
                            (Decode.map
                                (\role -> InviteRoleUnknown { role = role })
                                (Decode.field "role" Decode.string)
                            )

                    "invite_role_above" ->
                        Decode.index 1
                            (Decode.map2
                                (\role inviter -> InviteRoleAbove { role = role, inviter = inviter })
                                (Decode.field "role" teamRoleDecoder)
                                (Decode.field "inviter" teamRoleDecoder)
                            )

                    "invite_chat_unknown" ->
                        Decode.index 1
                            (Decode.map
                                (\chat -> InviteChatUnknown { chat = chat })
                                (Decode.field "chat" Decode.string)
                            )

                    "invite_unreachable" ->
                        Decode.succeed InviteUnreachable

                    "invite_company_only" ->
                        Decode.succeed InviteCompanyOnly

                    "invite_no_company" ->
                        Decode.succeed InviteNoCompany

                    "outside_chat" ->
                        Decode.index 1
                            (Decode.map
                                (\beyond -> OutsideChat { beyond = beyond })
                                (Decode.field "beyond" beyondChatDecoder)
                            )

                    "hidden_from_guests" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> HiddenFromGuests { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "admission_ended" ->
                        Decode.succeed AdmissionEnded

                    "roster_unwritten" ->
                        Decode.index 1
                            (Decode.map2
                                (\path report -> RosterUnwritten { path = path, report = report })
                                (Decode.field "path" Decode.string)
                                (Decode.field "report" Decode.string)
                            )

                    "evidence_unexported" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> EvidenceUnexported { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "store_failed" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> StoreFailed { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown problem " ++ constructor)
            )

type Info
    = EditStaged { diff : DiffId, path : String }
    | FolderTrusted
    | OpenedExternally { path : String }
    | GoalStarted { goal : GoalId }
    | WidgetCreated { widget : WidgetId }
    | PushSent { device : DeviceId }
    | RulingWritten { pull : PullId }
    | RulingRecorded { item : ReviewItem, standing : ReviewStanding }
    | GithubSaved { login : String }
    | SecretKept { integration : String, variable : String }
    | IntegrationUsed { integration : String, use : IntegrationSide }
    | WidgetRestored { widget : WidgetId, path : String }
    | EvidenceExported { html : String, json : String, changes : Int, independent : Int, exceptions : Int }
    | StoreOpened { view : StoreView, said : String }
    | MediaLoaded { widget : WidgetId, address : String }

infoDecoder : Decode.Decoder Info
infoDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "edit_staged" ->
                        Decode.index 1
                            (Decode.map2
                                (\diff path -> EditStaged { diff = diff, path = path })
                                (Decode.field "diff" (Decode.map DiffId Decode.string))
                                (Decode.field "path" Decode.string)
                            )

                    "folder_trusted" ->
                        Decode.succeed FolderTrusted

                    "opened_externally" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> OpenedExternally { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "goal_started" ->
                        Decode.index 1
                            (Decode.map
                                (\goal -> GoalStarted { goal = goal })
                                (Decode.field "goal" (Decode.map GoalId Decode.string))
                            )

                    "widget_created" ->
                        Decode.index 1
                            (Decode.map
                                (\widget -> WidgetCreated { widget = widget })
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                            )

                    "push_sent" ->
                        Decode.index 1
                            (Decode.map
                                (\device -> PushSent { device = device })
                                (Decode.field "device" (Decode.map DeviceId Decode.string))
                            )

                    "ruling_written" ->
                        Decode.index 1
                            (Decode.map
                                (\pull -> RulingWritten { pull = pull })
                                (Decode.field "pull" (Decode.map PullId Decode.string))
                            )

                    "ruling_recorded" ->
                        Decode.index 1
                            (Decode.map2
                                (\item standing -> RulingRecorded { item = item, standing = standing })
                                (Decode.field "item" reviewItemDecoder)
                                (Decode.field "standing" reviewStandingDecoder)
                            )

                    "github_saved" ->
                        Decode.index 1
                            (Decode.map
                                (\login -> GithubSaved { login = login })
                                (Decode.field "login" Decode.string)
                            )

                    "secret_kept" ->
                        Decode.index 1
                            (Decode.map2
                                (\integration variable -> SecretKept { integration = integration, variable = variable })
                                (Decode.field "integration" Decode.string)
                                (Decode.field "variable" Decode.string)
                            )

                    "integration_used" ->
                        Decode.index 1
                            (Decode.map2
                                (\integration use -> IntegrationUsed { integration = integration, use = use })
                                (Decode.field "integration" Decode.string)
                                (Decode.field "use" integrationSideDecoder)
                            )

                    "widget_restored" ->
                        Decode.index 1
                            (Decode.map2
                                (\widget path -> WidgetRestored { widget = widget, path = path })
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                                (Decode.field "path" Decode.string)
                            )

                    "evidence_exported" ->
                        Decode.index 1
                            (Decode.map5
                                (\html json changes independent exceptions -> EvidenceExported { html = html, json = json, changes = changes, independent = independent, exceptions = exceptions })
                                (Decode.field "html" Decode.string)
                                (Decode.field "json" Decode.string)
                                (Decode.field "changes" Decode.int)
                                (Decode.field "independent" Decode.int)
                                (Decode.field "exceptions" Decode.int)
                            )

                    "store_opened" ->
                        Decode.index 1
                            (Decode.map2
                                (\view said -> StoreOpened { view = view, said = said })
                                (Decode.field "view" storeViewDecoder)
                                (Decode.field "said" Decode.string)
                            )

                    "media_loaded" ->
                        Decode.index 1
                            (Decode.map2
                                (\widget address -> MediaLoaded { widget = widget, address = address })
                                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                                (Decode.field "address" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown info " ++ constructor)
            )

type Fit
    = Whole
    | Clipped { kept : Int, total : Int }
    | LeftOut

fitDecoder : Decode.Decoder Fit
fitDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "whole" ->
                        Decode.succeed Whole

                    "clipped" ->
                        Decode.index 1
                            (Decode.map2
                                (\kept total -> Clipped { kept = kept, total = total })
                                (Decode.field "kept" Decode.int)
                                (Decode.field "total" Decode.int)
                            )

                    "left_out" ->
                        Decode.succeed LeftOut

                    _ ->
                        Decode.fail ("unknown fit " ++ constructor)
            )

type ContextSource
    = OfFile { path : String }
    | OfLines { path : String, first : Int, last : Int }
    | OfSelection { path : String, first : Int, last : Int }
    | OfSymbol { name : String, path : String, line : Int }
    | OfTerminal { terminal : String }
    | OfOutput { terminal : String }
    | OfCommit { hash : String }
    | OfDiff { path : String }
    | OfProblem { path : String, line : Int, message : String }
    | OfUrl { url : String }
    | OfTool { integration : String, tool : String }
    | OfGoal { goal : GoalId }
    | OfConversation { conversation : ConversationId }
    | OfAttachment { file : String, name : String, media : String, item : Maybe WaitingItem }

contextSourceDecoder : Decode.Decoder ContextSource
contextSourceDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "file" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> OfFile { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "lines" ->
                        Decode.index 1
                            (Decode.map3
                                (\path first last -> OfLines { path = path, first = first, last = last })
                                (Decode.field "path" Decode.string)
                                (Decode.field "first" Decode.int)
                                (Decode.field "last" Decode.int)
                            )

                    "selection" ->
                        Decode.index 1
                            (Decode.map3
                                (\path first last -> OfSelection { path = path, first = first, last = last })
                                (Decode.field "path" Decode.string)
                                (Decode.field "first" Decode.int)
                                (Decode.field "last" Decode.int)
                            )

                    "symbol" ->
                        Decode.index 1
                            (Decode.map3
                                (\name path line -> OfSymbol { name = name, path = path, line = line })
                                (Decode.field "name" Decode.string)
                                (Decode.field "path" Decode.string)
                                (Decode.field "line" Decode.int)
                            )

                    "terminal" ->
                        Decode.index 1
                            (Decode.map
                                (\terminal -> OfTerminal { terminal = terminal })
                                (Decode.field "terminal" Decode.string)
                            )

                    "output" ->
                        Decode.index 1
                            (Decode.map
                                (\terminal -> OfOutput { terminal = terminal })
                                (Decode.field "terminal" Decode.string)
                            )

                    "commit" ->
                        Decode.index 1
                            (Decode.map
                                (\hash -> OfCommit { hash = hash })
                                (Decode.field "hash" Decode.string)
                            )

                    "diff" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> OfDiff { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "problem" ->
                        Decode.index 1
                            (Decode.map3
                                (\path line message -> OfProblem { path = path, line = line, message = message })
                                (Decode.field "path" Decode.string)
                                (Decode.field "line" Decode.int)
                                (Decode.field "message" Decode.string)
                            )

                    "url" ->
                        Decode.index 1
                            (Decode.map
                                (\url -> OfUrl { url = url })
                                (Decode.field "url" Decode.string)
                            )

                    "result" ->
                        Decode.index 1
                            (Decode.map2
                                (\integration tool -> OfTool { integration = integration, tool = tool })
                                (Decode.field "integration" Decode.string)
                                (Decode.field "tool" Decode.string)
                            )

                    "goal" ->
                        Decode.index 1
                            (Decode.map
                                (\goal -> OfGoal { goal = goal })
                                (Decode.field "goal" (Decode.map GoalId Decode.string))
                            )

                    "conversation" ->
                        Decode.index 1
                            (Decode.map
                                (\conversation -> OfConversation { conversation = conversation })
                                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                            )

                    "attachment" ->
                        Decode.index 1
                            (Decode.map4
                                (\file name media item -> OfAttachment { file = file, name = name, media = media, item = item })
                                (Decode.field "file" Decode.string)
                                (Decode.field "name" Decode.string)
                                (Decode.field "media" Decode.string)
                                (Decode.oneOf [ Decode.field "item" (Decode.nullable waitingItemDecoder), Decode.succeed Nothing ])
                            )

                    _ ->
                        Decode.fail ("unknown context_source " ++ constructor)
            )

type RuleScope
    = AppliesAlways
    | AppliesWithin { directory : String }
    | AppliesToGlobs { globs : List String }
    | AppliesOnRequest { description : String }

ruleScopeDecoder : Decode.Decoder RuleScope
ruleScopeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "always" ->
                        Decode.succeed AppliesAlways

                    "within" ->
                        Decode.index 1
                            (Decode.map
                                (\directory -> AppliesWithin { directory = directory })
                                (Decode.field "directory" Decode.string)
                            )

                    "globs" ->
                        Decode.index 1
                            (Decode.map
                                (\globs -> AppliesToGlobs { globs = globs })
                                (Decode.field "globs" (Decode.list Decode.string))
                            )

                    "on_request" ->
                        Decode.index 1
                            (Decode.map
                                (\description -> AppliesOnRequest { description = description })
                                (Decode.field "description" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown rule_scope " ++ constructor)
            )

type RuleReason
    = BecauseAlways
    | BecauseInside { path : String, directory : String }
    | BecauseTouches { path : String, glob : String }
    | BecauseListed

ruleReasonDecoder : Decode.Decoder RuleReason
ruleReasonDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "always" ->
                        Decode.succeed BecauseAlways

                    "inside" ->
                        Decode.index 1
                            (Decode.map2
                                (\path directory -> BecauseInside { path = path, directory = directory })
                                (Decode.field "path" Decode.string)
                                (Decode.field "directory" Decode.string)
                            )

                    "touches" ->
                        Decode.index 1
                            (Decode.map2
                                (\path glob -> BecauseTouches { path = path, glob = glob })
                                (Decode.field "path" Decode.string)
                                (Decode.field "glob" Decode.string)
                            )

                    "listed" ->
                        Decode.succeed BecauseListed

                    _ ->
                        Decode.fail ("unknown rule_reason " ++ constructor)
            )

type QuestionFault
    = AskNeverCompiled { report : String }
    | AskUnreachable { fault : ModelFault }
    | AskExhausted
    | AskUnanswered
    | AskHoleOpen { question : String }
    | AskStopped { cause : StopCause }
    | AskCrashed { reason : String }
    | AskNotStarted { report : String }
    | AskNotOpened { project : String, cause : UnopenedCause, report : String }

questionFaultDecoder : Decode.Decoder QuestionFault
questionFaultDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "program_never_compiled" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> AskNeverCompiled { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "model_unreachable" ->
                        Decode.index 1
                            (Decode.map
                                (\fault -> AskUnreachable { fault = fault })
                                (Decode.field "fault" modelFaultDecoder)
                            )

                    "programs_exhausted" ->
                        Decode.succeed AskExhausted

                    "reply_missing" ->
                        Decode.succeed AskUnanswered

                    "hole_open" ->
                        Decode.index 1
                            (Decode.map
                                (\question -> AskHoleOpen { question = question })
                                (Decode.field "question" Decode.string)
                            )

                    "stopped" ->
                        Decode.index 1
                            (Decode.map
                                (\cause -> AskStopped { cause = cause })
                                (Decode.field "cause" stopCauseDecoder)
                            )

                    "crashed" ->
                        Decode.index 1
                            (Decode.map
                                (\reason -> AskCrashed { reason = reason })
                                (Decode.field "reason" Decode.string)
                            )

                    "not_started" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> AskNotStarted { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    "not_opened" ->
                        Decode.index 1
                            (Decode.map3
                                (\project cause report -> AskNotOpened { project = project, cause = cause, report = report })
                                (Decode.field "project" Decode.string)
                                (Decode.field "cause" unopenedCauseDecoder)
                                (Decode.field "report" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown question_fault " ++ constructor)
            )

type NoticeKind
    = AboutQuestion
    | AboutConsent
    | AboutDiff
    | AboutConflict
    | AboutFinish
    | AboutFailure
    | AboutGoalEnd
    | AboutAnswer

noticeKindDecoder : Decode.Decoder NoticeKind
noticeKindDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "question" ->
                        Decode.succeed AboutQuestion

                    "consent" ->
                        Decode.succeed AboutConsent

                    "diff" ->
                        Decode.succeed AboutDiff

                    "conflict" ->
                        Decode.succeed AboutConflict

                    "finished" ->
                        Decode.succeed AboutFinish

                    "failed" ->
                        Decode.succeed AboutFailure

                    "goal_ended" ->
                        Decode.succeed AboutGoalEnd

                    "answered" ->
                        Decode.succeed AboutAnswer

                    _ ->
                        Decode.fail ("unknown notice_kind " ++ constructor)
            )

type Notify
    = NotifyOn
    | NotifyOff

notifyDecoder : Decode.Decoder Notify
notifyDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "on" ->
                        Decode.succeed NotifyOn

                    "off" ->
                        Decode.succeed NotifyOff

                    _ ->
                        Decode.fail ("unknown notify " ++ constructor)
            )

type CommandMode
    = GoalMode
    | AskMode

commandModeDecoder : Decode.Decoder CommandMode
commandModeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "goal" ->
                        Decode.succeed GoalMode

                    "ask" ->
                        Decode.succeed AskMode

                    _ ->
                        Decode.fail ("unknown command_mode " ++ constructor)
            )

type ViewerSetting
    = SetNotify { kind : NoticeKind, choice : Notify }
    | SetMode { mode : CommandMode }
    | SetSeen { seq : Int }

viewerSettingDecoder : Decode.Decoder ViewerSetting
viewerSettingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "notify" ->
                        Decode.index 1
                            (Decode.map2
                                (\kind choice -> SetNotify { kind = kind, choice = choice })
                                (Decode.field "kind" noticeKindDecoder)
                                (Decode.field "choice" notifyDecoder)
                            )

                    "mode" ->
                        Decode.index 1
                            (Decode.map
                                (\mode -> SetMode { mode = mode })
                                (Decode.field "mode" commandModeDecoder)
                            )

                    "seen" ->
                        Decode.index 1
                            (Decode.map
                                (\seq -> SetSeen { seq = seq })
                                (Decode.field "seq" Decode.int)
                            )

                    _ ->
                        Decode.fail ("unknown viewer_setting " ++ constructor)
            )

type LayoutFold
    = PaneOpen
    | PaneShut

layoutFoldDecoder : Decode.Decoder LayoutFold
layoutFoldDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "open" ->
                        Decode.succeed PaneOpen

                    "shut" ->
                        Decode.succeed PaneShut

                    _ ->
                        Decode.fail ("unknown layout_fold " ++ constructor)
            )

type Visibility
    = Shown
    | Hidden

visibilityDecoder : Decode.Decoder Visibility
visibilityDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "shown" ->
                        Decode.succeed Shown

                    "hidden" ->
                        Decode.succeed Hidden

                    _ ->
                        Decode.fail ("unknown visibility " ++ constructor)
            )

type Press
    = PressDown
    | PressUp
    | PressMove

pressDecoder : Decode.Decoder Press
pressDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "down" ->
                        Decode.succeed PressDown

                    "up" ->
                        Decode.succeed PressUp

                    "move" ->
                        Decode.succeed PressMove

                    _ ->
                        Decode.fail ("unknown press " ++ constructor)
            )

type WidgetShape
    = ScreenShape { title : String }
    | CardShape

widgetShapeDecoder : Decode.Decoder WidgetShape
widgetShapeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "screen" ->
                        Decode.index 1
                            (Decode.map
                                (\title -> ScreenShape { title = title })
                                (Decode.field "title" Decode.string)
                            )

                    "card" ->
                        Decode.succeed CardShape

                    _ ->
                        Decode.fail ("unknown widget_shape " ++ constructor)
            )

type WidgetPart
    = HoldsTerminal
    | FindsInFiles
    | Embeds

widgetPartDecoder : Decode.Decoder WidgetPart
widgetPartDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "terminal" ->
                        Decode.succeed HoldsTerminal

                    "find_in_files" ->
                        Decode.succeed FindsInFiles

                    "embed" ->
                        Decode.succeed Embeds

                    _ ->
                        Decode.fail ("unknown widget_part " ++ constructor)
            )

type DeviceForm
    = DesktopForm
    | TabletForm
    | PhoneForm

deviceFormDecoder : Decode.Decoder DeviceForm
deviceFormDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "desktop" ->
                        Decode.succeed DesktopForm

                    "tablet" ->
                        Decode.succeed TabletForm

                    "phone" ->
                        Decode.succeed PhoneForm

                    _ ->
                        Decode.fail ("unknown device_form " ++ constructor)
            )

type FramePane
    = LeftPane
    | RightPane
    | BottomPane
    | EditorsPane

framePaneDecoder : Decode.Decoder FramePane
framePaneDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "left" ->
                        Decode.succeed LeftPane

                    "right" ->
                        Decode.succeed RightPane

                    "bottom" ->
                        Decode.succeed BottomPane

                    "editors" ->
                        Decode.succeed EditorsPane

                    _ ->
                        Decode.fail ("unknown frame_pane " ++ constructor)
            )

type LayoutPlace
    = PlacedInStack { stack : String, index : Int }
    | PlacedFloating { x : Int, y : Int, width : Int, height : Int }

layoutPlaceDecoder : Decode.Decoder LayoutPlace
layoutPlaceDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "stacked" ->
                        Decode.index 1
                            (Decode.map2
                                (\stack index -> PlacedInStack { stack = stack, index = index })
                                (Decode.field "stack" Decode.string)
                                (Decode.field "index" Decode.int)
                            )

                    "floating" ->
                        Decode.index 1
                            (Decode.map4
                                (\x y width height -> PlacedFloating { x = x, y = y, width = width, height = height })
                                (Decode.field "x" Decode.int)
                                (Decode.field "y" Decode.int)
                                (Decode.field "width" Decode.int)
                                (Decode.field "height" Decode.int)
                            )

                    _ ->
                        Decode.fail ("unknown layout_place " ++ constructor)
            )

type Tiler
    = TiledDwindle
    | TiledMaster
    | TiledEven

tilerDecoder : Decode.Decoder Tiler
tilerDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "dwindle" ->
                        Decode.succeed TiledDwindle

                    "master" ->
                        Decode.succeed TiledMaster

                    "even" ->
                        Decode.succeed TiledEven

                    _ ->
                        Decode.fail ("unknown tiler " ++ constructor)
            )

type TileAxis
    = TilesAcross
    | TilesDown

tileAxisDecoder : Decode.Decoder TileAxis
tileAxisDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "across" ->
                        Decode.succeed TilesAcross

                    "down" ->
                        Decode.succeed TilesDown

                    _ ->
                        Decode.fail ("unknown tile_axis " ++ constructor)
            )

type TileZoom
    = TilesLaid
    | TilesMonocle

tileZoomDecoder : Decode.Decoder TileZoom
tileZoomDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "tiled" ->
                        Decode.succeed TilesLaid

                    "monocle" ->
                        Decode.succeed TilesMonocle

                    _ ->
                        Decode.fail ("unknown tile_zoom " ++ constructor)
            )

type TileSize
    = TileSmall
    | TileMedium
    | TileWide
    | TileLarge

tileSizeDecoder : Decode.Decoder TileSize
tileSizeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "small" ->
                        Decode.succeed TileSmall

                    "medium" ->
                        Decode.succeed TileMedium

                    "wide" ->
                        Decode.succeed TileWide

                    "large" ->
                        Decode.succeed TileLarge

                    _ ->
                        Decode.fail ("unknown tile_size " ++ constructor)
            )

type FileRuling
    = FileAccept
    | FileDiscard

fileRulingDecoder : Decode.Decoder FileRuling
fileRulingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "accept" ->
                        Decode.succeed FileAccept

                    "discard" ->
                        Decode.succeed FileDiscard

                    _ ->
                        Decode.fail ("unknown file_ruling " ++ constructor)
            )

type EditsChoice
    = EditsReviewEach
    | EditsTrustChat
    | EditsTrustAll

editsChoiceDecoder : Decode.Decoder EditsChoice
editsChoiceDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "review_each" ->
                        Decode.succeed EditsReviewEach

                    "trust_chat" ->
                        Decode.succeed EditsTrustChat

                    "trust_all" ->
                        Decode.succeed EditsTrustAll

                    _ ->
                        Decode.fail ("unknown edits_choice " ++ constructor)
            )

type EditsReview
    = EditsAsked
    | EditsFileByFile
    | EditsTrustedChat
    | EditsTrustedAll

editsReviewDecoder : Decode.Decoder EditsReview
editsReviewDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "asked" ->
                        Decode.succeed EditsAsked

                    "file_by_file" ->
                        Decode.succeed EditsFileByFile

                    "trusted_chat" ->
                        Decode.succeed EditsTrustedChat

                    "trusted_all" ->
                        Decode.succeed EditsTrustedAll

                    _ ->
                        Decode.fail ("unknown edits_review " ++ constructor)
            )

type PullChecks
    = ChecksNone
    | ChecksPass
    | ChecksRunning
    | ChecksFail { count : Int }

pullChecksDecoder : Decode.Decoder PullChecks
pullChecksDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "none" ->
                        Decode.succeed ChecksNone

                    "pass" ->
                        Decode.succeed ChecksPass

                    "running" ->
                        Decode.succeed ChecksRunning

                    "fail" ->
                        Decode.index 1
                            (Decode.map
                                (\count -> ChecksFail { count = count })
                                (Decode.field "count" Decode.int)
                            )

                    _ ->
                        Decode.fail ("unknown pull_checks " ++ constructor)
            )

type PullLine
    = OldLine { line : Int }
    | NewLine { line : Int }

pullLineDecoder : Decode.Decoder PullLine
pullLineDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "old" ->
                        Decode.index 1
                            (Decode.map
                                (\line -> OldLine { line = line })
                                (Decode.field "line" Decode.int)
                            )

                    "new" ->
                        Decode.index 1
                            (Decode.map
                                (\line -> NewLine { line = line })
                                (Decode.field "line" Decode.int)
                            )

                    _ ->
                        Decode.fail ("unknown pull_line " ++ constructor)
            )

type RemarkAuthor
    = RemarkByPerson
    | RemarkByModel { name : String }

remarkAuthorDecoder : Decode.Decoder RemarkAuthor
remarkAuthorDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "person" ->
                        Decode.succeed RemarkByPerson

                    "model" ->
                        Decode.index 1
                            (Decode.map
                                (\name -> RemarkByModel { name = name })
                                (Decode.field "name" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown remark_author " ++ constructor)
            )

type RemarkStanding
    = RemarkUnsent
    | RemarkSent

remarkStandingDecoder : Decode.Decoder RemarkStanding
remarkStandingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "unsent" ->
                        Decode.succeed RemarkUnsent

                    "sent" ->
                        Decode.succeed RemarkSent

                    _ ->
                        Decode.fail ("unknown remark_standing " ++ constructor)
            )

type ReviewAnswer
    = ReviewComment
    | ReviewApprove
    | ReviewChanges

reviewAnswerDecoder : Decode.Decoder ReviewAnswer
reviewAnswerDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "comment" ->
                        Decode.succeed ReviewComment

                    "approve" ->
                        Decode.succeed ReviewApprove

                    "ask_changes" ->
                        Decode.succeed ReviewChanges

                    _ ->
                        Decode.fail ("unknown review_answer " ++ constructor)
            )

type Sending
    = ReviewDrafted
    | ReviewSent { answer : ReviewAnswer, url : String }

sendingDecoder : Decode.Decoder Sending
sendingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "drafted" ->
                        Decode.succeed ReviewDrafted

                    "sent" ->
                        Decode.index 1
                            (Decode.map2
                                (\answer url -> ReviewSent { answer = answer, url = url })
                                (Decode.field "answer" reviewAnswerDecoder)
                                (Decode.field "url" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown sending " ++ constructor)
            )

type TreeEntryKind
    = TreeFile
    | TreeFolder

treeEntryKindDecoder : Decode.Decoder TreeEntryKind
treeEntryKindDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "file" ->
                        Decode.succeed TreeFile

                    "folder" ->
                        Decode.succeed TreeFolder

                    _ ->
                        Decode.fail ("unknown tree_entry_kind " ++ constructor)
            )

type ChangeStatus
    = ChangeAdded
    | ChangeModified
    | ChangeDeleted

changeStatusDecoder : Decode.Decoder ChangeStatus
changeStatusDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "added" ->
                        Decode.succeed ChangeAdded

                    "modified" ->
                        Decode.succeed ChangeModified

                    "deleted" ->
                        Decode.succeed ChangeDeleted

                    _ ->
                        Decode.fail ("unknown change_status " ++ constructor)
            )

type ChangeStanding
    = ChangeUndecided
    | ChangeAccepted
    | ChangeDiscarded
    | ChangeUncommitted
    | ChangePulled

changeStandingDecoder : Decode.Decoder ChangeStanding
changeStandingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "undecided" ->
                        Decode.succeed ChangeUndecided

                    "accepted" ->
                        Decode.succeed ChangeAccepted

                    "discarded" ->
                        Decode.succeed ChangeDiscarded

                    "uncommitted" ->
                        Decode.succeed ChangeUncommitted

                    "pulled" ->
                        Decode.succeed ChangePulled

                    _ ->
                        Decode.fail ("unknown change_standing " ++ constructor)
            )

type ViewedMark
    = FileViewed
    | FileUnviewed

viewedMarkDecoder : Decode.Decoder ViewedMark
viewedMarkDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "viewed" ->
                        Decode.succeed FileViewed

                    "unviewed" ->
                        Decode.succeed FileUnviewed

                    _ ->
                        Decode.fail ("unknown viewed_mark " ++ constructor)
            )

type LayoutChange
    = LayoutResized { split : String, sizes : List PaneSize }
    | LayoutFolded { pane : String, fold : LayoutFold }
    | LayoutPicked { host : String, item : String }
    | LayoutArranged { groups : List TabGroup, focused : Int }
    | LayoutMarked { review : String, file : String, mark : ViewedMark }
    | LayoutPlaced { view : String, place : LayoutPlace }
    | LayoutUnplaced { view : String }
    | LayoutMaximized { pane : FramePane }
    | LayoutTiled { spaces : List TileSpace, current : Int }
    | LayoutStart { groups : List StartGroup }
    | LayoutHome { hidden : List String, added : List StartTile }
    | LayoutRestored
    | LayoutReset

layoutChangeDecoder : Decode.Decoder LayoutChange
layoutChangeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "resized" ->
                        Decode.index 1
                            (Decode.map2
                                (\split sizes -> LayoutResized { split = split, sizes = sizes })
                                (Decode.field "split" Decode.string)
                                (Decode.field "sizes" (Decode.list paneSizeDecoder))
                            )

                    "folded" ->
                        Decode.index 1
                            (Decode.map2
                                (\pane fold -> LayoutFolded { pane = pane, fold = fold })
                                (Decode.field "pane" Decode.string)
                                (Decode.field "fold" layoutFoldDecoder)
                            )

                    "picked" ->
                        Decode.index 1
                            (Decode.map2
                                (\host item -> LayoutPicked { host = host, item = item })
                                (Decode.field "host" Decode.string)
                                (Decode.field "item" Decode.string)
                            )

                    "arranged" ->
                        Decode.index 1
                            (Decode.map2
                                (\groups focused -> LayoutArranged { groups = groups, focused = focused })
                                (Decode.field "groups" (Decode.list tabGroupDecoder))
                                (Decode.field "focused" Decode.int)
                            )

                    "marked" ->
                        Decode.index 1
                            (Decode.map3
                                (\review file mark -> LayoutMarked { review = review, file = file, mark = mark })
                                (Decode.field "review" Decode.string)
                                (Decode.field "file" Decode.string)
                                (Decode.field "mark" viewedMarkDecoder)
                            )

                    "placed" ->
                        Decode.index 1
                            (Decode.map2
                                (\view place -> LayoutPlaced { view = view, place = place })
                                (Decode.field "view" Decode.string)
                                (Decode.field "place" layoutPlaceDecoder)
                            )

                    "unplaced" ->
                        Decode.index 1
                            (Decode.map
                                (\view -> LayoutUnplaced { view = view })
                                (Decode.field "view" Decode.string)
                            )

                    "maximized" ->
                        Decode.index 1
                            (Decode.map
                                (\pane -> LayoutMaximized { pane = pane })
                                (Decode.field "pane" framePaneDecoder)
                            )

                    "tiled" ->
                        Decode.index 1
                            (Decode.map2
                                (\spaces current -> LayoutTiled { spaces = spaces, current = current })
                                (Decode.field "spaces" (Decode.list tileSpaceDecoder))
                                (Decode.field "current" Decode.int)
                            )

                    "start" ->
                        Decode.index 1
                            (Decode.map
                                (\groups -> LayoutStart { groups = groups })
                                (Decode.field "groups" (Decode.list startGroupDecoder))
                            )

                    "home" ->
                        Decode.index 1
                            (Decode.map2
                                (\hidden added -> LayoutHome { hidden = hidden, added = added })
                                (Decode.field "hidden" (Decode.list Decode.string))
                                (Decode.field "added" (Decode.list startTileDecoder))
                            )

                    "restored" ->
                        Decode.succeed LayoutRestored

                    "reset" ->
                        Decode.succeed LayoutReset

                    _ ->
                        Decode.fail ("unknown layout_change " ++ constructor)
            )

type ConversationSetting
    = SetTitle { title : String }
    | SetPinned
    | SetUnpinned
    | SetArchived
    | SetRestored
    | SetShared
    | SetPrivate
    | SetDeleted

conversationSettingDecoder : Decode.Decoder ConversationSetting
conversationSettingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "title" ->
                        Decode.index 1
                            (Decode.map
                                (\title -> SetTitle { title = title })
                                (Decode.field "title" Decode.string)
                            )

                    "pin" ->
                        Decode.succeed SetPinned

                    "unpin" ->
                        Decode.succeed SetUnpinned

                    "archive" ->
                        Decode.succeed SetArchived

                    "restore" ->
                        Decode.succeed SetRestored

                    "share" ->
                        Decode.succeed SetShared

                    "unshare" ->
                        Decode.succeed SetPrivate

                    "delete" ->
                        Decode.succeed SetDeleted

                    _ ->
                        Decode.fail ("unknown conversation_setting " ++ constructor)
            )

type Firing
    = Started { goal : GoalId }
    | Refused { problem : Problem }

firingDecoder : Decode.Decoder Firing
firingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "started" ->
                        Decode.index 1
                            (Decode.map
                                (\goal -> Started { goal = goal })
                                (Decode.field "goal" (Decode.map GoalId Decode.string))
                            )

                    "refused" ->
                        Decode.index 1
                            (Decode.map
                                (\problem -> Refused { problem = problem })
                                (Decode.field "problem" problemDecoder)
                            )

                    _ ->
                        Decode.fail ("unknown firing " ++ constructor)
            )

type LayerScope
    = StarterScope
    | OrgScope
    | TeamScope { name : String }
    | RoleScope { name : String }
    | ProjectScope
    | PersonScope
    | PersonHereScope

layerScopeDecoder : Decode.Decoder LayerScope
layerScopeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "starter" ->
                        Decode.succeed StarterScope

                    "org" ->
                        Decode.succeed OrgScope

                    "team" ->
                        Decode.index 1
                            (Decode.map
                                (\name -> TeamScope { name = name })
                                (Decode.field "name" Decode.string)
                            )

                    "role" ->
                        Decode.index 1
                            (Decode.map
                                (\name -> RoleScope { name = name })
                                (Decode.field "name" Decode.string)
                            )

                    "project" ->
                        Decode.succeed ProjectScope

                    "person" ->
                        Decode.succeed PersonScope

                    "person_here" ->
                        Decode.succeed PersonHereScope

                    _ ->
                        Decode.fail ("unknown layer_scope " ++ constructor)
            )

type StackMode
    = FullStack
    | SafeStack

stackModeDecoder : Decode.Decoder StackMode
stackModeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "full" ->
                        Decode.succeed FullStack

                    "safe" ->
                        Decode.succeed SafeStack

                    _ ->
                        Decode.fail ("unknown stack_mode " ++ constructor)
            )

type LayerFailure
    = LayerBroken { failure : WidgetFailure }
    | LayerBindsSystemKey { chord : String }
    | LayerNotADesktop { report : String }

layerFailureDecoder : Decode.Decoder LayerFailure
layerFailureDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "broken" ->
                        Decode.index 1
                            (Decode.map
                                (\failure -> LayerBroken { failure = failure })
                                (Decode.field "failure" widgetFailureDecoder)
                            )

                    "binds_system_key" ->
                        Decode.index 1
                            (Decode.map
                                (\chord -> LayerBindsSystemKey { chord = chord })
                                (Decode.field "chord" Decode.string)
                            )

                    "not_a_desktop" ->
                        Decode.index 1
                            (Decode.map
                                (\report -> LayerNotADesktop { report = report })
                                (Decode.field "report" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown layer_failure " ++ constructor)
            )

type Fallback
    = ToLastGood
    | ToPrefix

fallbackDecoder : Decode.Decoder Fallback
fallbackDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "last_good" ->
                        Decode.succeed ToLastGood

                    "prefix" ->
                        Decode.succeed ToPrefix

                    _ ->
                        Decode.fail ("unknown fallback " ++ constructor)
            )

type DesktopPart
    = PartStatus
    | PartView
    | PartLayout
    | PartCommand
    | PartBinding
    | PartHeader
    | PartRule

desktopPartDecoder : Decode.Decoder DesktopPart
desktopPartDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "status_item" ->
                        Decode.succeed PartStatus

                    "view" ->
                        Decode.succeed PartView

                    "layout" ->
                        Decode.succeed PartLayout

                    "command" ->
                        Decode.succeed PartCommand

                    "binding" ->
                        Decode.succeed PartBinding

                    "header_item" ->
                        Decode.succeed PartHeader

                    "rule" ->
                        Decode.succeed PartRule

                    _ ->
                        Decode.fail ("unknown desktop_part " ++ constructor)
            )

type LayerChange
    = ChangeAdds { part : DesktopPart, name : String }
    | ChangeRemoves { part : DesktopPart, name : String }
    | ChangeAlters { part : DesktopPart, name : String }

layerChangeDecoder : Decode.Decoder LayerChange
layerChangeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "adds" ->
                        Decode.index 1
                            (Decode.map2
                                (\part name -> ChangeAdds { part = part, name = name })
                                (Decode.field "part" desktopPartDecoder)
                                (Decode.field "name" Decode.string)
                            )

                    "removes" ->
                        Decode.index 1
                            (Decode.map2
                                (\part name -> ChangeRemoves { part = part, name = name })
                                (Decode.field "part" desktopPartDecoder)
                                (Decode.field "name" Decode.string)
                            )

                    "alters" ->
                        Decode.index 1
                            (Decode.map2
                                (\part name -> ChangeAlters { part = part, name = name })
                                (Decode.field "part" desktopPartDecoder)
                                (Decode.field "name" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown layer_change " ++ constructor)
            )

type Vendor
    = ClaudeCode
    | Codex
    | Cursor
    | Copilot
    | Devin
    | OtherBot
    | Human

vendorDecoder : Decode.Decoder Vendor
vendorDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "claude_code" ->
                        Decode.succeed ClaudeCode

                    "codex" ->
                        Decode.succeed Codex

                    "cursor" ->
                        Decode.succeed Cursor

                    "copilot" ->
                        Decode.succeed Copilot

                    "devin" ->
                        Decode.succeed Devin

                    "other_bot" ->
                        Decode.succeed OtherBot

                    "human" ->
                        Decode.succeed Human

                    _ ->
                        Decode.fail ("unknown vendor " ++ constructor)
            )

type Signal
    = ByAuthor { login : String }
    | ByTrailer { trailer : String }
    | ByMarker { marker : String }
    | ByCheck { app : String }
    | ByLabel { label : String }
    | ByBranch { branch : String }

signalDecoder : Decode.Decoder Signal
signalDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "author" ->
                        Decode.index 1
                            (Decode.map
                                (\login -> ByAuthor { login = login })
                                (Decode.field "login" Decode.string)
                            )

                    "trailer" ->
                        Decode.index 1
                            (Decode.map
                                (\trailer -> ByTrailer { trailer = trailer })
                                (Decode.field "trailer" Decode.string)
                            )

                    "marker" ->
                        Decode.index 1
                            (Decode.map
                                (\marker -> ByMarker { marker = marker })
                                (Decode.field "marker" Decode.string)
                            )

                    "check" ->
                        Decode.index 1
                            (Decode.map
                                (\app -> ByCheck { app = app })
                                (Decode.field "app" Decode.string)
                            )

                    "label" ->
                        Decode.index 1
                            (Decode.map
                                (\label -> ByLabel { label = label })
                                (Decode.field "label" Decode.string)
                            )

                    "branch" ->
                        Decode.index 1
                            (Decode.map
                                (\branch -> ByBranch { branch = branch })
                                (Decode.field "branch" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown signal " ++ constructor)
            )

type CheckState
    = CheckPassed
    | CheckFailed
    | CheckPending
    | CheckNeutral

checkStateDecoder : Decode.Decoder CheckState
checkStateDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "passed" ->
                        Decode.succeed CheckPassed

                    "failed" ->
                        Decode.succeed CheckFailed

                    "pending" ->
                        Decode.succeed CheckPending

                    "neutral" ->
                        Decode.succeed CheckNeutral

                    _ ->
                        Decode.fail ("unknown check_state " ++ constructor)
            )

type FileChange
    = FileAdded
    | FileModified
    | FileRemoved
    | FileRenamed { from : String }

fileChangeDecoder : Decode.Decoder FileChange
fileChangeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "added" ->
                        Decode.succeed FileAdded

                    "modified" ->
                        Decode.succeed FileModified

                    "removed" ->
                        Decode.succeed FileRemoved

                    "renamed" ->
                        Decode.index 1
                            (Decode.map
                                (\from -> FileRenamed { from = from })
                                (Decode.field "from" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown file_change " ++ constructor)
            )

type NoteState
    = NoteOpen
    | NoteResolved

noteStateDecoder : Decode.Decoder NoteState
noteStateDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "open" ->
                        Decode.succeed NoteOpen

                    "resolved" ->
                        Decode.succeed NoteResolved

                    _ ->
                        Decode.fail ("unknown note_state " ++ constructor)
            )

type PullRuling
    = ApprovePull
    | AskChanges { note : String }
    | CommentPull { note : String }

pullRulingDecoder : Decode.Decoder PullRuling
pullRulingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "approve" ->
                        Decode.succeed ApprovePull

                    "request_changes" ->
                        Decode.index 1
                            (Decode.map
                                (\note -> AskChanges { note = note })
                                (Decode.field "note" Decode.string)
                            )

                    "comment" ->
                        Decode.index 1
                            (Decode.map
                                (\note -> CommentPull { note = note })
                                (Decode.field "note" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown pull_ruling " ++ constructor)
            )

type PullEnding
    = EndedMerged
    | EndedClosed

pullEndingDecoder : Decode.Decoder PullEnding
pullEndingDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "merged" ->
                        Decode.succeed EndedMerged

                    "closed" ->
                        Decode.succeed EndedClosed

                    _ ->
                        Decode.fail ("unknown pull_ending " ++ constructor)
            )

type Capability
    = MayCall { integration : String }
    | MayPlace { widget : String }
    | MayBind { chord : String }

capabilityDecoder : Decode.Decoder Capability
capabilityDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "calls" ->
                        Decode.index 1
                            (Decode.map
                                (\integration -> MayCall { integration = integration })
                                (Decode.field "integration" Decode.string)
                            )

                    "places" ->
                        Decode.index 1
                            (Decode.map
                                (\widget -> MayPlace { widget = widget })
                                (Decode.field "widget" Decode.string)
                            )

                    "binds" ->
                        Decode.index 1
                            (Decode.map
                                (\chord -> MayBind { chord = chord })
                                (Decode.field "chord" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown capability " ++ constructor)
            )

type DesignTarget
    = ShotOfPage { url : String }
    | ShotOfFile { path : String }
    | ShotOfWidget { widget : String }

designTargetDecoder : Decode.Decoder DesignTarget
designTargetDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "page" ->
                        Decode.index 1
                            (Decode.map
                                (\url -> ShotOfPage { url = url })
                                (Decode.field "url" Decode.string)
                            )

                    "file" ->
                        Decode.index 1
                            (Decode.map
                                (\path -> ShotOfFile { path = path })
                                (Decode.field "path" Decode.string)
                            )

                    "widget" ->
                        Decode.index 1
                            (Decode.map
                                (\widget -> ShotOfWidget { widget = widget })
                                (Decode.field "widget" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown design_target " ++ constructor)
            )

type DesignCheck
    = DesignContrast
    | DesignHierarchy
    | DesignSpacing
    | DesignTypeScale
    | DesignOverflow
    | DesignStates
    | DesignDensity
    | DesignInset
    | DesignAlignment
    | DesignWordBreaks
    | DesignClippedText
    | DesignGaps
    | DesignFieldIcons
    | DesignAccessibility
    | DesignHandMade
    | DesignRepeated
    | DesignBehaviour
    | DesignCarbon

designCheckDecoder : Decode.Decoder DesignCheck
designCheckDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "contrast" ->
                        Decode.succeed DesignContrast

                    "hierarchy" ->
                        Decode.succeed DesignHierarchy

                    "spacing" ->
                        Decode.succeed DesignSpacing

                    "type_scale" ->
                        Decode.succeed DesignTypeScale

                    "overflow" ->
                        Decode.succeed DesignOverflow

                    "states" ->
                        Decode.succeed DesignStates

                    "density" ->
                        Decode.succeed DesignDensity

                    "inset" ->
                        Decode.succeed DesignInset

                    "alignment" ->
                        Decode.succeed DesignAlignment

                    "word_breaks" ->
                        Decode.succeed DesignWordBreaks

                    "clipped_text" ->
                        Decode.succeed DesignClippedText

                    "gaps" ->
                        Decode.succeed DesignGaps

                    "field_icons" ->
                        Decode.succeed DesignFieldIcons

                    "accessibility" ->
                        Decode.succeed DesignAccessibility

                    "hand_made" ->
                        Decode.succeed DesignHandMade

                    "repeated" ->
                        Decode.succeed DesignRepeated

                    "behaviour" ->
                        Decode.succeed DesignBehaviour

                    "carbon" ->
                        Decode.succeed DesignCarbon

                    _ ->
                        Decode.fail ("unknown design_check " ++ constructor)
            )

type DesignSeverity
    = MustFix
    | ShouldFix
    | ConsiderFixing
    | VerifyYourself

designSeverityDecoder : Decode.Decoder DesignSeverity
designSeverityDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "must_fix" ->
                        Decode.succeed MustFix

                    "should_fix" ->
                        Decode.succeed ShouldFix

                    "consider" ->
                        Decode.succeed ConsiderFixing

                    "verify" ->
                        Decode.succeed VerifyYourself

                    _ ->
                        Decode.fail ("unknown design_severity " ++ constructor)
            )

type BrowserTarget
    = BrowserElement { node : Int }
    | BrowserRegion { count : Int }

browserTargetDecoder : Decode.Decoder BrowserTarget
browserTargetDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "element" ->
                        Decode.index 1
                            (Decode.map
                                (\node -> BrowserElement { node = node })
                                (Decode.field "node" Decode.int)
                            )

                    "region" ->
                        Decode.index 1
                            (Decode.map
                                (\count -> BrowserRegion { count = count })
                                (Decode.field "count" Decode.int)
                            )

                    _ ->
                        Decode.fail ("unknown browser_target " ++ constructor)
            )

type BrowserPart
    = PartSelector
    | PartHtml
    | PartStyles
    | PartCrop
    | PartSource

browserPartDecoder : Decode.Decoder BrowserPart
browserPartDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "selector" ->
                        Decode.succeed PartSelector

                    "html" ->
                        Decode.succeed PartHtml

                    "styles" ->
                        Decode.succeed PartStyles

                    "crop" ->
                        Decode.succeed PartCrop

                    "source" ->
                        Decode.succeed PartSource

                    _ ->
                        Decode.fail ("unknown browser_part " ++ constructor)
            )

type BrowserDriver
    = NobodyDrives
    | AgentDrives { agent : String }
    | PersonDrives { by : Steerer }

browserDriverDecoder : Decode.Decoder BrowserDriver
browserDriverDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "nobody" ->
                        Decode.succeed NobodyDrives

                    "agent" ->
                        Decode.index 1
                            (Decode.map
                                (\agent -> AgentDrives { agent = agent })
                                (Decode.field "agent" Decode.string)
                            )

                    "person" ->
                        Decode.index 1
                            (Decode.map
                                (\by -> PersonDrives { by = by })
                                (Decode.field "by" steererDecoder)
                            )

                    _ ->
                        Decode.fail ("unknown browser_driver " ++ constructor)
            )

type BrowserAt
    = AtPoint { x : Float, y : Float }
    | AtRegion { box : BrowserBox }
    | AtNode { node : Int }

browserAtDecoder : Decode.Decoder BrowserAt
browserAtDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "point" ->
                        Decode.index 1
                            (Decode.map2
                                (\x y -> AtPoint { x = x, y = y })
                                (Decode.field "x" Decode.float)
                                (Decode.field "y" Decode.float)
                            )

                    "region" ->
                        Decode.index 1
                            (Decode.map
                                (\box -> AtRegion { box = box })
                                (Decode.field "box" browserBoxDecoder)
                            )

                    "node" ->
                        Decode.index 1
                            (Decode.map
                                (\node -> AtNode { node = node })
                                (Decode.field "node" Decode.int)
                            )

                    _ ->
                        Decode.fail ("unknown browser_at " ++ constructor)
            )

type BrowserAim
    = AimPointing
    | AimPicking
    | AimBanding { box : BrowserBox }

browserAimDecoder : Decode.Decoder BrowserAim
browserAimDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "pointing" ->
                        Decode.succeed AimPointing

                    "picking" ->
                        Decode.succeed AimPicking

                    "banding" ->
                        Decode.index 1
                            (Decode.map
                                (\box -> AimBanding { box = box })
                                (Decode.field "box" browserBoxDecoder)
                            )

                    _ ->
                        Decode.fail ("unknown browser_aim " ++ constructor)
            )

type BrowserInput
    = InputDown { x : Float, y : Float }
    | InputUp { x : Float, y : Float }
    | InputMove { x : Float, y : Float }
    | InputWheel { x : Float, y : Float, dx : Float, dy : Float }
    | InputText { text : String }
    | InputKey { key : String }
    | InputEdit { edit : BrowserEdit }

browserInputDecoder : Decode.Decoder BrowserInput
browserInputDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "down" ->
                        Decode.index 1
                            (Decode.map2
                                (\x y -> InputDown { x = x, y = y })
                                (Decode.field "x" Decode.float)
                                (Decode.field "y" Decode.float)
                            )

                    "up" ->
                        Decode.index 1
                            (Decode.map2
                                (\x y -> InputUp { x = x, y = y })
                                (Decode.field "x" Decode.float)
                                (Decode.field "y" Decode.float)
                            )

                    "move" ->
                        Decode.index 1
                            (Decode.map2
                                (\x y -> InputMove { x = x, y = y })
                                (Decode.field "x" Decode.float)
                                (Decode.field "y" Decode.float)
                            )

                    "wheel" ->
                        Decode.index 1
                            (Decode.map4
                                (\x y dx dy -> InputWheel { x = x, y = y, dx = dx, dy = dy })
                                (Decode.field "x" Decode.float)
                                (Decode.field "y" Decode.float)
                                (Decode.field "dx" Decode.float)
                                (Decode.field "dy" Decode.float)
                            )

                    "text" ->
                        Decode.index 1
                            (Decode.map
                                (\text -> InputText { text = text })
                                (Decode.field "text" Decode.string)
                            )

                    "key" ->
                        Decode.index 1
                            (Decode.map
                                (\key -> InputKey { key = key })
                                (Decode.field "key" Decode.string)
                            )

                    "edit" ->
                        Decode.index 1
                            (Decode.map
                                (\edit -> InputEdit { edit = edit })
                                (Decode.field "edit" browserEditDecoder)
                            )

                    _ ->
                        Decode.fail ("unknown browser_input " ++ constructor)
            )

type BrowserEdit
    = EditSelectAll
    | EditUndo
    | EditRedo

browserEditDecoder : Decode.Decoder BrowserEdit
browserEditDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "select_all" ->
                        Decode.succeed EditSelectAll

                    "undo" ->
                        Decode.succeed EditUndo

                    "redo" ->
                        Decode.succeed EditRedo

                    _ ->
                        Decode.fail ("unknown browser_edit " ++ constructor)
            )

type BrowserTake
    = TakeCopy
    | TakeCut

browserTakeDecoder : Decode.Decoder BrowserTake
browserTakeDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "copy" ->
                        Decode.succeed TakeCopy

                    "cut" ->
                        Decode.succeed TakeCut

                    _ ->
                        Decode.fail ("unknown browser_take " ++ constructor)
            )

type BrowserGo
    = GoBack
    | GoForward
    | GoReload

browserGoDecoder : Decode.Decoder BrowserGo
browserGoDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "back" ->
                        Decode.succeed GoBack

                    "forward" ->
                        Decode.succeed GoForward

                    "reload" ->
                        Decode.succeed GoReload

                    _ ->
                        Decode.fail ("unknown browser_go " ++ constructor)
            )

type PinResolver
    = ResolvedByPerson { by : Steerer }
    | ResolvedByAgent { agent : String }

pinResolverDecoder : Decode.Decoder PinResolver
pinResolverDecoder =
    constructorDecoder
        |> Decode.andThen
            (\constructor ->
                case constructor of
                    "person" ->
                        Decode.index 1
                            (Decode.map
                                (\by -> ResolvedByPerson { by = by })
                                (Decode.field "by" steererDecoder)
                            )

                    "agent" ->
                        Decode.index 1
                            (Decode.map
                                (\agent -> ResolvedByAgent { agent = agent })
                                (Decode.field "agent" Decode.string)
                            )

                    _ ->
                        Decode.fail ("unknown pin_resolver " ++ constructor)
            )

encodeTeamRole : TeamRole -> Encode.Value
encodeTeamRole value =
    case value of
        RoleGuest ->
            Encode.string "guest"

        RoleMember ->
            Encode.string "member"

        RoleBuilder ->
            Encode.string "builder"

        RoleApprover ->
            Encode.string "approver"


encodeAccessAnswer : AccessAnswer -> Encode.Value
encodeAccessAnswer value =
    case value of
        AllowAccess ->
            Encode.string "allow"

        DenyAccess ->
            Encode.string "deny"


encodeWifiSwitch : WifiSwitch -> Encode.Value
encodeWifiSwitch value =
    case value of
        WifiOn ->
            Encode.string "on"

        WifiOff ->
            Encode.string "off"


encodeCloudWay : CloudWay -> Encode.Value
encodeCloudWay value =
    case value of
        CloudWith fields ->
            Encode.list identity [ Encode.string "with", Encode.object [ ( "provider", Encode.string fields.provider ) ] ]

        CloudAtWork fields ->
            Encode.list identity [ Encode.string "at_work", Encode.object [ ( "email", Encode.string fields.email ) ] ]

        CloudByName fields ->
            Encode.list identity [ Encode.string "by_name", Encode.object [ ( "name", Encode.string fields.name ) ] ]


encodeInviteAudience : InviteAudience -> Encode.Value
encodeInviteAudience value =
    case value of
        AudienceAnyone ->
            Encode.string "anyone"

        AudienceCompany ->
            Encode.string "company"


encodeCompanyRule : CompanyRule -> Encode.Value
encodeCompanyRule value =
    case value of
        CompanyUnlessChosen ->
            Encode.string "unless_chosen"

        CompanyOnly ->
            Encode.string "only_company"


encodeCompanyAct : CompanyAct -> Encode.Value
encodeCompanyAct value =
    case value of
        CompanyFound fields ->
            Encode.list identity [ Encode.string "found", Encode.object [ ( "name", Encode.string fields.name ), ( "email", Encode.string fields.email ) ] ]

        CompanyCheck ->
            Encode.string "check"

        CompanyRuled fields ->
            Encode.list identity [ Encode.string "rule", Encode.object [ ( "rule", (encodeCompanyRule fields.rule) ) ] ]

        CompanyAdmin fields ->
            Encode.list identity [ Encode.string "admin", Encode.object [ ( "email", Encode.string fields.email ) ] ]


encodeTypingState : TypingState -> Encode.Value
encodeTypingState value =
    case value of
        TypingIn fields ->
            Encode.list identity [ Encode.string "typing", Encode.object [ ( "item", Encode.string fields.item ) ] ]

        TypingStopped ->
            Encode.string "stopped"


encodeInviteScope : InviteScope -> Encode.Value
encodeInviteScope value =
    case value of
        ScopeProject ->
            Encode.string "project"

        ScopeChat fields ->
            Encode.list identity [ Encode.string "chat", Encode.object [ ( "chat", Encode.string fields.chat ) ] ]


encodeProviderAction : ProviderAction -> Encode.Value
encodeProviderAction value =
    case value of
        ReviewWorkingTree ->
            Encode.string "review_working_tree"


encodeConfiguredModel : ConfiguredModel -> Encode.Value
encodeConfiguredModel value =
    case value of
        CodexModel fields ->
            Encode.list identity [ Encode.string "codex_model", Encode.object [ ( "model", Encode.string fields.model ), ( "effort", Encode.string fields.effort ) ] ]

        ClaudeModel fields ->
            Encode.list identity [ Encode.string "claude_model", Encode.object [ ( "model", Encode.string fields.model ) ] ]

        AnthropicModel fields ->
            Encode.list identity [ Encode.string "anthropic_model", Encode.object [ ( "model", Encode.string fields.model ) ] ]

        BrandModel fields ->
            Encode.list identity [ Encode.string "brand_model", Encode.object [ ( "brand", (encodeModelBrand fields.brand) ), ( "model", Encode.string fields.model ) ] ]

        OpenaiModel fields ->
            Encode.list identity [ Encode.string "openai_model", Encode.object [ ( "base_url", Encode.string fields.baseUrl ), ( "model", Encode.string fields.model ) ] ]

        CommandModel fields ->
            Encode.list identity [ Encode.string "command_model", Encode.object [ ( "command", Encode.string fields.command ), ( "args", (Encode.list (\item -> Encode.string item) fields.args) ) ] ]

        ReplayModel fields ->
            Encode.list identity [ Encode.string "replay_model", Encode.object [ ( "script", Encode.string fields.script ) ] ]


encodeGroomStep : GroomStep -> Encode.Value
encodeGroomStep value =
    case value of
        GroomBegin ->
            Encode.string "begin"

        GroomDecline ->
            Encode.string "decline"

        GroomAnswer fields ->
            Encode.list identity [ Encode.string "answer", Encode.object [ ( "options", (Encode.list (\item -> Encode.int item) fields.options) ) ] ]

        GroomDecide ->
            Encode.string "decide"

        GroomChange ->
            Encode.string "change"

        GroomStart ->
            Encode.string "start"

        GroomStop ->
            Encode.string "stop"


encodeModelBrand : ModelBrand -> Encode.Value
encodeModelBrand value =
    case value of
        BrandOpenai ->
            Encode.string "openai"

        BrandOpenrouter ->
            Encode.string "openrouter"

        BrandQwen ->
            Encode.string "qwen"

        BrandDeepseek ->
            Encode.string "deepseek"

        BrandGemini ->
            Encode.string "gemini"


encodeBroughtRuntime : BroughtRuntime -> Encode.Value
encodeBroughtRuntime value =
    case value of
        RuntimeCodex ->
            Encode.string "codex"

        RuntimeClaudeCode ->
            Encode.string "claude_code"


encodeEvidenceScope : EvidenceScope -> Encode.Value
encodeEvidenceScope value =
    case value of
        EvidenceThisMonth ->
            Encode.string "this_month"

        EvidenceLastMonth ->
            Encode.string "last_month"

        EvidencePeriod fields ->
            Encode.list identity [ Encode.string "period", Encode.object [ ( "from", Encode.string fields.from ), ( "until", Encode.string fields.until ) ] ]

        EvidenceChange fields ->
            Encode.list identity [ Encode.string "change", Encode.object [ ( "diff", Encode.string (diffIdToString fields.diff) ) ] ]


encodeIntegrationSide : IntegrationSide -> Encode.Value
encodeIntegrationSide value =
    case value of
        DemoSide ->
            Encode.string "demo"

        LiveSide ->
            Encode.string "live"

        OffSide ->
            Encode.string "off"


encodeSessionRef : SessionRef -> Encode.Value
encodeSessionRef value =
    case value of
        GoalSession fields ->
            Encode.list identity [ Encode.string "goal", Encode.object [ ( "goal", Encode.string (goalIdToString fields.goal) ) ] ]

        ThreadSession fields ->
            Encode.list identity [ Encode.string "thread", Encode.object [ ( "conversation", Encode.string (conversationIdToString fields.conversation) ) ] ]


encodeChatDelivery : ChatDelivery -> Encode.Value
encodeChatDelivery value =
    case value of
        AfterTurn ->
            Encode.string "after_turn"

        SendNow ->
            Encode.string "send_now"

        SendQueued fields ->
            Encode.list identity [ Encode.string "send_queued", Encode.object [ ( "number", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.int present) fields.number)) ) ] ]

        RaiseQueued fields ->
            Encode.list identity [ Encode.string "raise_queued", Encode.object [ ( "number", Encode.int fields.number ) ] ]

        RemoveQueued fields ->
            Encode.list identity [ Encode.string "remove_queued", Encode.object [ ( "number", Encode.int fields.number ) ] ]


encodeSubjectKind : SubjectKind -> Encode.Value
encodeSubjectKind value =
    case value of
        SubjectFileChanged ->
            Encode.string "file.changed"

        SubjectFileRead ->
            Encode.string "file.read"

        SubjectChanges ->
            Encode.string "changes"

        SubjectLink ->
            Encode.string "link"

        SubjectCommandRan ->
            Encode.string "command.ran"


encodeChatSubject : ChatSubject -> Encode.Value
encodeChatSubject value =
    case value of
        FileChangedSubject fields ->
            Encode.list identity [ Encode.string "file.changed", Encode.object [ ( "checkout", Encode.string fields.checkout ), ( "path", Encode.string fields.path ), ( "before", Encode.string fields.before ), ( "after", Encode.string fields.after ), ( "standing", (encodeChangeStanding fields.standing) ) ] ]

        FileReadSubject fields ->
            Encode.list identity [ Encode.string "file.read", Encode.object [ ( "checkout", Encode.string fields.checkout ), ( "path", Encode.string fields.path ), ( "line", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.int present) fields.line)) ) ] ]

        ChangesSubject fields ->
            Encode.list identity [ Encode.string "changes", Encode.object [ ( "chat", (encodeSessionRef fields.chat) ) ] ]

        LinkSubject fields ->
            Encode.list identity [ Encode.string "link", Encode.object [ ( "url", Encode.string fields.url ) ] ]

        CommandRanSubject fields ->
            Encode.list identity [ Encode.string "command.ran", Encode.object [ ( "command", Encode.string fields.command ), ( "outcome", (encodeRanOutcome fields.outcome) ) ] ]


encodeBarStanding : BarStanding -> Encode.Value
encodeBarStanding value =
    case value of
        InBar ->
            Encode.string "in_bar"

        OutOfBar ->
            Encode.string "out_of_bar"


encodeRunReply : RunReply -> Encode.Value
encodeRunReply value =
    case value of
        RunAllowed ->
            Encode.string "allowed"

        RunNotNow ->
            Encode.string "not_now"


encodeCapabilityReply : CapabilityReply -> Encode.Value
encodeCapabilityReply value =
    case value of
        CapabilityOnce ->
            Encode.string "once"

        CapabilityAlways ->
            Encode.string "always"

        CapabilityNotNow ->
            Encode.string "not_now"


encodeNewChatPlace : NewChatPlace -> Encode.Value
encodeNewChatPlace value =
    case value of
        NewInGeneral ->
            Encode.string "general"

        NewInProject fields ->
            Encode.list identity [ Encode.string "in_project", Encode.object [ ( "folder", Encode.string fields.folder ) ] ]


encodePlaceChange : PlaceChange -> Encode.Value
encodePlaceChange value =
    case value of
        ChangeCheckout fields ->
            Encode.list identity [ Encode.string "checkout", Encode.object [ ( "path", Encode.string fields.path ) ] ]

        ChangeNewWorktree fields ->
            Encode.list identity [ Encode.string "new_worktree", Encode.object [ ( "name", Encode.string fields.name ), ( "base", Encode.string fields.base ) ] ]

        ChangeMove fields ->
            Encode.list identity [ Encode.string "move", Encode.object [ ( "folder", Encode.string fields.folder ) ] ]

        ChangeKeepGeneral ->
            Encode.string "keep_general"


encodeWorktreeWork : WorktreeWork -> Encode.Value
encodeWorktreeWork value =
    case value of
        WorkMerged ->
            Encode.string "merged"

        WorkDiscarded ->
            Encode.string "discarded"


encodeDictationStep : DictationStep -> Encode.Value
encodeDictationStep value =
    case value of
        TakeStart ->
            Encode.string "start"

        TakeChunk fields ->
            Encode.list identity [ Encode.string "chunk", Encode.object [ ( "number", Encode.int fields.number ), ( "pcm", Encode.string fields.pcm ) ] ]

        TakeFinish fields ->
            Encode.list identity [ Encode.string "finish", Encode.object [ ( "chunks", Encode.int fields.chunks ) ] ]

        TakeCancel ->
            Encode.string "cancel"


encodeBroughtRunning : BroughtRunning -> Encode.Value
encodeBroughtRunning value =
    case value of
        RunningAsksMe ->
            Encode.string "asks_me"

        RunningAsksItsOwner ->
            Encode.string "asks_its_owner"

        RunningAllowedInLane ->
            Encode.string "allowed_in_lane"


encodeProjectSkills : ProjectSkills -> Encode.Value
encodeProjectSkills value =
    case value of
        ProjectSkillsOn ->
            Encode.string "on"

        ProjectSkillsOff ->
            Encode.string "off"


encodeOwnSkills : OwnSkills -> Encode.Value
encodeOwnSkills value =
    case value of
        OwnSkillsAllowed ->
            Encode.string "allowed"

        OwnSkillsNotHere ->
            Encode.string "not_here"


encodeRoomAgents : RoomAgents -> Encode.Value
encodeRoomAgents value =
    case value of
        RoomAgentOnly ->
            Encode.string "room_agent_only"

        BringOwn fields ->
            Encode.list identity [ Encode.string "bring_own", Encode.object [ ( "rules", (encodeBroughtRules fields.rules) ) ] ]


encodeBroughtSight : BroughtSight -> Encode.Value
encodeBroughtSight value =
    case value of
        SightThisChat ->
            Encode.string "this_chat"

        SightEveryChat ->
            Encode.string "every_chat"


encodeBroughtRequests : BroughtRequests -> Encode.Value
encodeBroughtRequests value =
    case value of
        RequestsAskMe ->
            Encode.string "ask_me"

        RequestsAllowed ->
            Encode.string "allowed"

        RequestsNotTaken ->
            Encode.string "not_taken"


encodeBroughtSkills : BroughtSkills -> Encode.Value
encodeBroughtSkills value =
    case value of
        SkillsUsedNotShown ->
            Encode.string "used_not_shown"

        SkillsShared ->
            Encode.string "shared"

        SkillsOff ->
            Encode.string "off"


encodeBroughtJoining : BroughtJoining -> Encode.Value
encodeBroughtJoining value =
    case value of
        JoiningSummary ->
            Encode.string "summary"

        JoiningWholeChat ->
            Encode.string "whole_chat"

        JoiningFromNow ->
            Encode.string "from_now"


encodeOwnerAnswer : OwnerAnswer -> Encode.Value
encodeOwnerAnswer value =
    case value of
        OwnerYes ->
            Encode.string "yes"

        OwnerNo ->
            Encode.string "no"

        OwnerAlways ->
            Encode.string "always"


encodeBroughtState : BroughtState -> Encode.Value
encodeBroughtState value =
    case value of
        BroughtWorking ->
            Encode.string "working"

        BroughtPaused ->
            Encode.string "paused"


encodeRanOutcome : RanOutcome -> Encode.Value
encodeRanOutcome value =
    case value of
        RanDone fields ->
            Encode.list identity [ Encode.string "done", Encode.object [ ( "seconds", Encode.float fields.seconds ) ] ]

        RanFailed fields ->
            Encode.list identity [ Encode.string "failed", Encode.object [ ( "code", Encode.int fields.code ) ] ]

        RanSkipped fields ->
            Encode.list identity [ Encode.string "skipped", Encode.object [ ( "seconds", Encode.float fields.seconds ) ] ]


encodeLayoutFold : LayoutFold -> Encode.Value
encodeLayoutFold value =
    case value of
        PaneOpen ->
            Encode.string "open"

        PaneShut ->
            Encode.string "shut"


encodeVisibility : Visibility -> Encode.Value
encodeVisibility value =
    case value of
        Shown ->
            Encode.string "shown"

        Hidden ->
            Encode.string "hidden"


encodePress : Press -> Encode.Value
encodePress value =
    case value of
        PressDown ->
            Encode.string "down"

        PressUp ->
            Encode.string "up"

        PressMove ->
            Encode.string "move"


encodeDeviceForm : DeviceForm -> Encode.Value
encodeDeviceForm value =
    case value of
        DesktopForm ->
            Encode.string "desktop"

        TabletForm ->
            Encode.string "tablet"

        PhoneForm ->
            Encode.string "phone"


encodeFramePane : FramePane -> Encode.Value
encodeFramePane value =
    case value of
        LeftPane ->
            Encode.string "left"

        RightPane ->
            Encode.string "right"

        BottomPane ->
            Encode.string "bottom"

        EditorsPane ->
            Encode.string "editors"


encodeLayoutPlace : LayoutPlace -> Encode.Value
encodeLayoutPlace value =
    case value of
        PlacedInStack fields ->
            Encode.list identity [ Encode.string "stacked", Encode.object [ ( "stack", Encode.string fields.stack ), ( "index", Encode.int fields.index ) ] ]

        PlacedFloating fields ->
            Encode.list identity [ Encode.string "floating", Encode.object [ ( "x", Encode.int fields.x ), ( "y", Encode.int fields.y ), ( "width", Encode.int fields.width ), ( "height", Encode.int fields.height ) ] ]


encodeTiler : Tiler -> Encode.Value
encodeTiler value =
    case value of
        TiledDwindle ->
            Encode.string "dwindle"

        TiledMaster ->
            Encode.string "master"

        TiledEven ->
            Encode.string "even"


encodeTileAxis : TileAxis -> Encode.Value
encodeTileAxis value =
    case value of
        TilesAcross ->
            Encode.string "across"

        TilesDown ->
            Encode.string "down"


encodeTileZoom : TileZoom -> Encode.Value
encodeTileZoom value =
    case value of
        TilesLaid ->
            Encode.string "tiled"

        TilesMonocle ->
            Encode.string "monocle"


encodeTileSize : TileSize -> Encode.Value
encodeTileSize value =
    case value of
        TileSmall ->
            Encode.string "small"

        TileMedium ->
            Encode.string "medium"

        TileWide ->
            Encode.string "wide"

        TileLarge ->
            Encode.string "large"


encodeFileRuling : FileRuling -> Encode.Value
encodeFileRuling value =
    case value of
        FileAccept ->
            Encode.string "accept"

        FileDiscard ->
            Encode.string "discard"


encodeEditsChoice : EditsChoice -> Encode.Value
encodeEditsChoice value =
    case value of
        EditsReviewEach ->
            Encode.string "review_each"

        EditsTrustChat ->
            Encode.string "trust_chat"

        EditsTrustAll ->
            Encode.string "trust_all"


encodePullLine : PullLine -> Encode.Value
encodePullLine value =
    case value of
        OldLine fields ->
            Encode.list identity [ Encode.string "old", Encode.object [ ( "line", Encode.int fields.line ) ] ]

        NewLine fields ->
            Encode.list identity [ Encode.string "new", Encode.object [ ( "line", Encode.int fields.line ) ] ]


encodeReviewAnswer : ReviewAnswer -> Encode.Value
encodeReviewAnswer value =
    case value of
        ReviewComment ->
            Encode.string "comment"

        ReviewApprove ->
            Encode.string "approve"

        ReviewChanges ->
            Encode.string "ask_changes"


encodeChangeStanding : ChangeStanding -> Encode.Value
encodeChangeStanding value =
    case value of
        ChangeUndecided ->
            Encode.string "undecided"

        ChangeAccepted ->
            Encode.string "accepted"

        ChangeDiscarded ->
            Encode.string "discarded"

        ChangeUncommitted ->
            Encode.string "uncommitted"

        ChangePulled ->
            Encode.string "pulled"


encodeViewedMark : ViewedMark -> Encode.Value
encodeViewedMark value =
    case value of
        FileViewed ->
            Encode.string "viewed"

        FileUnviewed ->
            Encode.string "unviewed"


encodeLayoutChange : LayoutChange -> Encode.Value
encodeLayoutChange value =
    case value of
        LayoutResized fields ->
            Encode.list identity [ Encode.string "resized", Encode.object [ ( "split", Encode.string fields.split ), ( "sizes", (Encode.list (\item -> (encodePaneSize item)) fields.sizes) ) ] ]

        LayoutFolded fields ->
            Encode.list identity [ Encode.string "folded", Encode.object [ ( "pane", Encode.string fields.pane ), ( "fold", (encodeLayoutFold fields.fold) ) ] ]

        LayoutPicked fields ->
            Encode.list identity [ Encode.string "picked", Encode.object [ ( "host", Encode.string fields.host ), ( "item", Encode.string fields.item ) ] ]

        LayoutArranged fields ->
            Encode.list identity [ Encode.string "arranged", Encode.object [ ( "groups", (Encode.list (\item -> (encodeTabGroup item)) fields.groups) ), ( "focused", Encode.int fields.focused ) ] ]

        LayoutMarked fields ->
            Encode.list identity [ Encode.string "marked", Encode.object [ ( "review", Encode.string fields.review ), ( "file", Encode.string fields.file ), ( "mark", (encodeViewedMark fields.mark) ) ] ]

        LayoutPlaced fields ->
            Encode.list identity [ Encode.string "placed", Encode.object [ ( "view", Encode.string fields.view ), ( "place", (encodeLayoutPlace fields.place) ) ] ]

        LayoutUnplaced fields ->
            Encode.list identity [ Encode.string "unplaced", Encode.object [ ( "view", Encode.string fields.view ) ] ]

        LayoutMaximized fields ->
            Encode.list identity [ Encode.string "maximized", Encode.object [ ( "pane", (encodeFramePane fields.pane) ) ] ]

        LayoutTiled fields ->
            Encode.list identity [ Encode.string "tiled", Encode.object [ ( "spaces", (Encode.list (\item -> (encodeTileSpace item)) fields.spaces) ), ( "current", Encode.int fields.current ) ] ]

        LayoutStart fields ->
            Encode.list identity [ Encode.string "start", Encode.object [ ( "groups", (Encode.list (\item -> (encodeStartGroup item)) fields.groups) ) ] ]

        LayoutHome fields ->
            Encode.list identity [ Encode.string "home", Encode.object [ ( "hidden", (Encode.list (\item -> Encode.string item) fields.hidden) ), ( "added", (Encode.list (\item -> (encodeStartTile item)) fields.added) ) ] ]

        LayoutRestored ->
            Encode.string "restored"

        LayoutReset ->
            Encode.string "reset"


encodeConversationSetting : ConversationSetting -> Encode.Value
encodeConversationSetting value =
    case value of
        SetTitle fields ->
            Encode.list identity [ Encode.string "title", Encode.object [ ( "title", Encode.string fields.title ) ] ]

        SetPinned ->
            Encode.string "pin"

        SetUnpinned ->
            Encode.string "unpin"

        SetArchived ->
            Encode.string "archive"

        SetRestored ->
            Encode.string "restore"

        SetShared ->
            Encode.string "share"

        SetPrivate ->
            Encode.string "unshare"

        SetDeleted ->
            Encode.string "delete"


encodePullRuling : PullRuling -> Encode.Value
encodePullRuling value =
    case value of
        ApprovePull ->
            Encode.string "approve"

        AskChanges fields ->
            Encode.list identity [ Encode.string "request_changes", Encode.object [ ( "note", Encode.string fields.note ) ] ]

        CommentPull fields ->
            Encode.list identity [ Encode.string "comment", Encode.object [ ( "note", Encode.string fields.note ) ] ]


encodeBrowserPart : BrowserPart -> Encode.Value
encodeBrowserPart value =
    case value of
        PartSelector ->
            Encode.string "selector"

        PartHtml ->
            Encode.string "html"

        PartStyles ->
            Encode.string "styles"

        PartCrop ->
            Encode.string "crop"

        PartSource ->
            Encode.string "source"


encodeBrowserAt : BrowserAt -> Encode.Value
encodeBrowserAt value =
    case value of
        AtPoint fields ->
            Encode.list identity [ Encode.string "point", Encode.object [ ( "x", Encode.float fields.x ), ( "y", Encode.float fields.y ) ] ]

        AtRegion fields ->
            Encode.list identity [ Encode.string "region", Encode.object [ ( "box", (encodeBrowserBox fields.box) ) ] ]

        AtNode fields ->
            Encode.list identity [ Encode.string "node", Encode.object [ ( "node", Encode.int fields.node ) ] ]


encodeBrowserAim : BrowserAim -> Encode.Value
encodeBrowserAim value =
    case value of
        AimPointing ->
            Encode.string "pointing"

        AimPicking ->
            Encode.string "picking"

        AimBanding fields ->
            Encode.list identity [ Encode.string "banding", Encode.object [ ( "box", (encodeBrowserBox fields.box) ) ] ]


encodeBrowserInput : BrowserInput -> Encode.Value
encodeBrowserInput value =
    case value of
        InputDown fields ->
            Encode.list identity [ Encode.string "down", Encode.object [ ( "x", Encode.float fields.x ), ( "y", Encode.float fields.y ) ] ]

        InputUp fields ->
            Encode.list identity [ Encode.string "up", Encode.object [ ( "x", Encode.float fields.x ), ( "y", Encode.float fields.y ) ] ]

        InputMove fields ->
            Encode.list identity [ Encode.string "move", Encode.object [ ( "x", Encode.float fields.x ), ( "y", Encode.float fields.y ) ] ]

        InputWheel fields ->
            Encode.list identity [ Encode.string "wheel", Encode.object [ ( "x", Encode.float fields.x ), ( "y", Encode.float fields.y ), ( "dx", Encode.float fields.dx ), ( "dy", Encode.float fields.dy ) ] ]

        InputText fields ->
            Encode.list identity [ Encode.string "text", Encode.object [ ( "text", Encode.string fields.text ) ] ]

        InputKey fields ->
            Encode.list identity [ Encode.string "key", Encode.object [ ( "key", Encode.string fields.key ) ] ]

        InputEdit fields ->
            Encode.list identity [ Encode.string "edit", Encode.object [ ( "edit", (encodeBrowserEdit fields.edit) ) ] ]


encodeBrowserEdit : BrowserEdit -> Encode.Value
encodeBrowserEdit value =
    case value of
        EditSelectAll ->
            Encode.string "select_all"

        EditUndo ->
            Encode.string "undo"

        EditRedo ->
            Encode.string "redo"


encodeBrowserTake : BrowserTake -> Encode.Value
encodeBrowserTake value =
    case value of
        TakeCopy ->
            Encode.string "copy"

        TakeCut ->
            Encode.string "cut"


encodeBrowserGo : BrowserGo -> Encode.Value
encodeBrowserGo value =
    case value of
        GoBack ->
            Encode.string "back"

        GoForward ->
            Encode.string "forward"

        GoReload ->
            Encode.string "reload"


encodePaneSize : PaneSize -> Encode.Value
encodePaneSize value =
    Encode.object [ ( "pane", Encode.string value.pane ), ( "size", Encode.int value.size ) ]

encodeTabGroup : TabGroup -> Encode.Value
encodeTabGroup value =
    Encode.object [ ( "tabs", (Encode.list (\item -> Encode.string item) value.tabs) ), ( "active", Encode.string value.active ) ]

encodeTileSpace : TileSpace -> Encode.Value
encodeTileSpace value =
    Encode.object [ ( "space", Encode.int value.space ), ( "tiler", (encodeTiler value.tiler) ), ( "axis", (encodeTileAxis value.axis) ), ( "zoom", (encodeTileZoom value.zoom) ), ( "tiles", (Encode.list (\item -> Encode.string item) value.tiles) ), ( "focus", Encode.int value.focus ) ]

encodeStartTile : StartTile -> Encode.Value
encodeStartTile value =
    Encode.object [ ( "key", Encode.string value.key ), ( "size", (encodeTileSize value.size) ) ]

encodeStartGroup : StartGroup -> Encode.Value
encodeStartGroup value =
    Encode.object [ ( "name", Encode.string value.name ), ( "tiles", (Encode.list (\item -> (encodeStartTile item)) value.tiles) ) ]

encodeChatUpload : ChatUpload -> Encode.Value
encodeChatUpload value =
    Encode.object [ ( "name", Encode.string value.name ), ( "media", Encode.string value.media ), ( "data", Encode.string value.data ) ]

encodeWidgetRevision : WidgetRevision -> Encode.Value
encodeWidgetRevision value =
    Encode.object [ ( "widget", Encode.string (widgetIdToString value.widget) ), ( "version", Encode.int value.version ) ]

encodeBroughtRules : BroughtRules -> Encode.Value
encodeBroughtRules value =
    Encode.object [ ( "running", (encodeBroughtRunning value.running) ), ( "project_skills", (encodeProjectSkills value.projectSkills) ), ( "own_skills", (encodeOwnSkills value.ownSkills) ), ( "cap", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.int present) value.cap)) ) ]

encodeBroughtTerms : BroughtTerms -> Encode.Value
encodeBroughtTerms value =
    Encode.object [ ( "sight", (encodeBroughtSight value.sight) ), ( "requests", (encodeBroughtRequests value.requests) ), ( "skills", (encodeBroughtSkills value.skills) ), ( "spend", Encode.int value.spend ), ( "joining", (Maybe.withDefault Encode.null (Maybe.map (\present -> (encodeBroughtJoining present)) value.joining)) ) ]

encodeHeld : Held -> Encode.Value
encodeHeld value =
    Encode.object [ ( "surface", Encode.string (widgetIdToString value.surface) ), ( "have", Encode.int value.have ) ]

encodePainted : Painted -> Encode.Value
encodePainted value =
    Encode.object [ ( "surface", Encode.string (widgetIdToString value.surface) ), ( "version", Encode.int value.version ) ]

encodePointer : Pointer -> Encode.Value
encodePointer value =
    Encode.object [ ( "press", (encodePress value.press) ), ( "x", Encode.float value.x ), ( "y", Encode.float value.y ) ]

encodeBrowserBox : BrowserBox -> Encode.Value
encodeBrowserBox value =
    Encode.object [ ( "x", Encode.float value.x ), ( "y", Encode.float value.y ), ( "width", Encode.float value.width ), ( "height", Encode.float value.height ) ]

type alias Event =
    { seq : Int, ts : Float, session : SessionId, body : Body }

type Body
    = GoalCreated { goal : GoalId, text : String }
    | AgentSpawned { agent : AgentId, goal : GoalId, parent : Maybe AgentId, task : String, title : Maybe String, role : Maybe AgentRole }
    | AgentStep { agent : AgentId, step : Int, description : String }
    | AgentMessage { agent : AgentId, turn : Int, text : String }
    | AgentActed { agent : AgentId, action : ChatAction }
    | AgentFinished { agent : AgentId, summary : String }
    | AgentFailed { agent : AgentId, reason : String, report : Maybe String }
    | BudgetTick { agent : AgentId, inputTokens : Int, outputTokens : Int, counted : Maybe TokenCount, cachedTokens : Maybe Int, writtenTokens : Maybe Int, model : Maybe String, step : Maybe TurnStep, over : Maybe Int }
    | DiffStaged { diff : DiffId, author : Author, claim : String, hunks : List Hunk, unshown : Maybe (List UnshownFile) }
    | WorkspaceSuggested { goal : GoalId, project : String, choices : List WorkspaceChoice, direct : Maybe String }
    | DiffAccepted { diff : DiffId }
    | DiffReturned { diff : DiffId, note : String }
    | DiffRejected { diff : DiffId }
    | DiffFileRuled { diff : DiffId, file : String, ruling : FileRuling }
    | DiffApplied { diff : DiffId, checkout : String, files : List AppliedFile }
    | DecisionAsked { decision : DecisionId, agent : AgentId, question : String, options : List String, elsewhere : Maybe Elsewhere, command : Maybe String }
    | DecisionAnswered { decision : DecisionId, choice : String, by : Maybe Steerer }
    | WidgetInstalled { widget : WidgetId, title : String, source : String, path : Maybe String, config : Maybe String }
    | WidgetFailed { widget : WidgetId, failure : WidgetFailure }
    | WidgetKept { widget : WidgetId, failure : WidgetFailure }
    | WidgetWaiting { widget : WidgetId, integration : String }
    | WidgetDropped { widget : WidgetId, config : Maybe String }
    | MountOnline { mount : String, widget : Maybe WidgetId }
    | AppInstalled { app : String, version : String, hash : String, seal : AppSeal, source : String, rights : List String }
    | AppUpdated { app : String, from : String, version : String, hash : String, seal : AppSeal, source : String, grown : List String }
    | AppRemoved { app : String, version : String, data : AppData }
    | MountOffline { mount : String, widget : Maybe WidgetId, why : String }
    | MachineConnected { machine : String, target : String, path : String, mount : String, access : MachineAccess }
    | MachineDisconnected { machine : String }
    | WidgetLive { widget : WidgetId, shape : WidgetShape, parts : List WidgetPart }
    | PersonInvited { person : PersonId, name : String, colour : String, role : Role }
    | DevicePaired { device : DeviceId, name : String, pairing : String }
    | DeviceAsked { pairing : String, name : String, expires : Float }
    | DeviceDeclined { pairing : String }
    | DeviceRevoked { device : DeviceId, by : Revoker }
    | PushSubscribed { device : DeviceId }
    | PushUnsubscribed { device : DeviceId, ending : PushEnding }
    | CommentAdded { comment : CommentId, thread : Maybe CommentId, target : Target, author : PersonId, text : String }
    | ThreadResolved { thread : CommentId, by : PersonId }
    | GoalLaunched { goal : GoalId, budget : Int, branch : String, model : String }
    | GoalEnded { goal : GoalId, ending : GoalEnding }
    | GoalMeasured { goal : GoalId, turns : Int, inputTokens : Int, cachedTokens : Int, outputTokens : Int, seconds : Float, waitedSeconds : Maybe Float }
    | AgentTouched { agent : AgentId, read : List String, changed : List String }
    | AgentRan { agent : AgentId, command : String, code : Int }
    | AgentNoted { agent : AgentId, notes : List AgentNote }
    | AgentStopped { agent : AgentId, cause : StopCause }
    | GoalBudgetRaised { goal : GoalId, previous : Int, budget : Int, by : String }
    | AgentResumed { agent : AgentId, replayed : Int }
    | AgentThought { agent : AgentId, thinking : String, seconds : Float }
    | GoalRouted { goal : GoalId, target : GoalTarget, by : Routing }
    | AgentFaulted { agent : AgentId, fault : AgentFault }
    | ConsentAsked { consent : ConsentId, asker : Asker, call : ConsentCall, steered : Maybe Steering, reach : Maybe CallReach, said : Maybe String, control : Maybe Decode.Value, binds : Maybe ShellGrant, question : Maybe QuestionId }
    | ConsentAnswered { consent : ConsentId, grant : Grant, by : Maybe Steerer }
    | IntegrationCalled { asker : Asker, call : ConsentCall, by : Maybe Steerer }
    | DiffMerged { diff : DiffId, goal : GoalId, commit : String }
    | MergeConflicted { diff : DiffId, goal : GoalId, files : List String }
    | MergeResolved { diff : DiffId, side : Side }
    | ScheduleCreated { schedule : ScheduleId, text : String, everyMinutes : Int, runs : Maybe Int }
    | SchedulePaused { schedule : ScheduleId }
    | ScheduleResumed { schedule : ScheduleId }
    | ScheduleDeleted { schedule : ScheduleId }
    | ScheduleFired { schedule : ScheduleId, firing : Firing }
    | GoalContexted { goal : GoalId, items : List ContextItem }
    | AgentRuled { agent : AgentId, rules : List RuleApplied }
    | QuestionAsked { question : QuestionId, text : String, items : List ContextItem, conversation : Maybe ConversationId, turn : Maybe String }
    | QuestionStep { question : QuestionId, step : Int, description : String }
    | QuestionTouched { question : QuestionId, read : List String }
    | QuestionMessage { question : QuestionId, text : String, item : Maybe String }
    | QuestionActed { question : QuestionId, action : ChatAction }
    | QuestionHelped { question : QuestionId, helpers : List HelperBegun }
    | QuestionPlanned { question : QuestionId, steps : List PlanStep }
    | QuestionWidget { question : QuestionId, widget : WidgetId, source : String, previous : Maybe String }
    | QuestionWidgetPreview { preview : ChatWidgetPreview }
    | QuestionWidgetUndone { question : QuestionId, widget : WidgetId }
    | QuestionAnswered { question : QuestionId, answer : String, sources : List Citation, tokens : Int, costUsd : Maybe Float }
    | GroomChanged { groom : Groom }
    | QuestionFailed { question : QuestionId, fault : QuestionFault }
    | ViewerSet { viewer : String, setting : ViewerSetting }
    | LayoutCommitted { viewer : String, layout : String, change : LayoutChange }
    | ArrangementCommitted { person : PersonId, device : String, form : DeviceForm, layout : String, changes : List LayoutChange }
    | PackInstalled { widget : WidgetId, pack : String }
    | WorkspaceBuilt { stack : List LayerEntry, mode : StackMode }
    | WorkspaceFailed { scope : LayerScope, path : String, failure : LayerFailure }
    | WorkspaceFellBack { fallback : Fallback, stack : List LayerEntry }
    | LayerProposed { proposal : ProposalId, scope : LayerScope, path : String, source : String, changes : List LayerChange, before : List StatusFact, after : List StatusFact, capabilities : List Capability }
    | LayerAccepted { proposal : ProposalId, path : String }
    | LayerDeclined { proposal : ProposalId }
    | PullLanded { snapshot : PullSnapshot }
    | PullRuled { pull : PullId, revision : String, ruling : PullRuling, by : PersonId, name : String, review : String }
    | PullEnded { pull : PullId, ending : PullEnding }
    | MemberJoined { person : String, name : String, role : String, team : String }
    | AccessRequested { access : AccessId, capability : String, reason : String, approvers : List String }
    | AccessAsked { access : AccessId, person : String, name : String, capability : String, reason : String }
    | AccessGranted { access : AccessId, by : String }
    | AccessDenied { access : AccessId, by : String, note : String }
    | WorkImported { source : String, path : String, objects : Int, links : Int }
    | ReviewRuled { item : ReviewItem, by : String, name : String, role : TeamRole, verdict : Verdict, stamp : String }
    | ReviewStood { item : ReviewItem, standing : ReviewStanding }
    | GoalAsked { goal : GoalId, by : String, name : String }
    | InviteIssued { invite : String, person : String, name : String, role : TeamRole, expires : Int, by : String, scope : Maybe InviteScope }
    | InviteRevoked { invite : String, by : String }
    | MemberSignedIn { person : String, name : String, role : TeamRole, entry : Entry }
    | MemberDeparted { person : String, by : String }
    | GithubConnected { person : String, login : String }
    | DesignShot { shot : ShotId, agent : Maybe AgentId, target : DesignTarget, width : Int, height : Int, label : String }
    | GoalFollowed { goal : GoalId, turn : Int, text : String, target : FollowTarget, by : Maybe Steerer, comment : Maybe CommentId }
    | WheelTaken { goal : GoalId, by : Steerer }
    | WheelHanded { goal : GoalId, by : Steerer, holder : Steerer }
    | WheelInterjected { goal : GoalId, interjection : InterjectionId, agent : Maybe AgentId, by : Steerer, text : String, source : InterjectionSource }
    | WheelLetIn { interjection : InterjectionId, by : LetInBy }
    | WheelReached { interjection : InterjectionId, agent : AgentId }
    | ChatQueued { chat : SessionRef, by : Steerer, text : String, attachments : Maybe (List ChatAttachment), before : Maybe Int }
    | ChatQueueStarted { number : Int }
    | ChatQueueFinished { number : Int, failure : Maybe String, withdrawn : Maybe Steerer }
    | ChatPlaced { session : SessionRef, place : ChatLocation }
    | ChatEditsChosen { session : SessionRef, choice : EditsChoice }
    | PullReviewOpened { session : SessionRef, pull : Pulled }
    | PullReviewRemarked { session : SessionRef, remark : PullRemark }
    | PullReviewDropped { session : SessionRef, remark : RemarkId }
    | PullReviewWorded { session : SessionRef, answer : ReviewAnswer, words : String }
    | PullReviewSent { session : SessionRef, answer : ReviewAnswer, words : String, remarks : List RemarkId, url : String }
    | ChatMoved { session : SessionRef, into : String, by : ChatMover }
    | ChatAppeared { widget : WidgetId, place : ChatPlace }
    | ChatVanished { widget : WidgetId }
    | ClipChanged { widget : WidgetId, clip : ClipId, change : ClipChange }
    | ChatAccessGranted { app : String, widget : WidgetId, title : String, rights : List String, opens : List SubjectKind }
    | ChatAccessRemoved { app : String }
    | BarPlaced { app : String, standing : BarStanding }
    | ChatOpenerSet { subject : SubjectKind, widget : Maybe WidgetId }
    | ChatHanded { widget : WidgetId, subject : ChatSubject }
    | WorktreeRetired { path : String, work : WorktreeWork }
    | RunAsked { ask : DecisionId, agent : AgentId, commands : List String, folder : String }
    | RunAnswered { ask : DecisionId, answer : RunReply }
    | CapabilityAsked { ask : DecisionId, asker : CapabilityAsker, capability : TurnCapability, why : String, command : Maybe String }
    | CapabilityAnswered { ask : DecisionId, answer : CapabilityReply }
    | GoalRewound { goal : GoalId, turn : Int }
    | SessionSet { goal : GoalId, setting : SessionSetting, by : String }
    | SessionUndone { goal : GoalId, by : String }
    | SessionMarked { session : SessionRef, pin : SessionPin }
    | LogRepaired { backup : String, lines : List Int }
    | LogSetAside { kind : Maybe String, reason : SetAside, bytes : Int, file : String }
    | WidgetAimed { goal : GoalId, aim : WidgetAim, by : AimedBy, reason : String }
    | WidgetMade { goal : GoalId, widget : WidgetId, path : String, previous : Maybe String, source : Maybe String, config : Maybe String }
    | GoalArranged { goal : GoalId, ops : List ArrangementOp, said : String, before : List LayoutSheet, audience : Maybe Audience }
    | GoalUnarranged { goal : GoalId }
    | QuestionArranged { question : QuestionId, ops : List ArrangementOp, said : String, audience : Maybe Audience }
    | AgentUnresponsive { agent : AgentId, minutes : Int, waiting : AgentWait }
    | AgentResponding { agent : AgentId }
    | AgentRetried { agent : AgentId, replayed : Int }
    | RoomOpened { conversation : ConversationId, branch : String, head : String, owner : Steerer }
    | RoomJoined { conversation : ConversationId, agent : RoomAgent }
    | RoomRoles { conversation : ConversationId, agent : String, roles : List RoomRole }
    | RoomAgentsSet { conversation : ConversationId, agents : RoomAgents, by : Steerer }
    | RoomAgentPaused { conversation : ConversationId, agent : String, state : BroughtState, by : Steerer }
    | RoomOwnerAsked { conversation : ConversationId, agent : String, name : String, ask : Int, owner : Steerer, about : OwnerAbout }
    | RoomOwnerAnswered { conversation : ConversationId, agent : String, ask : Int, answer : OwnerAnswer, by : Steerer }
    | RoomAgentLeft { conversation : ConversationId, agent : String, by : Steerer }
    | RoomSpent { conversation : ConversationId, agent : String, payer : Steerer, tokens : Int, cost : Maybe Float }
    | RoomNarrowed { conversation : ConversationId, agent : String, allowed : Maybe (List RoomRole) }
    | RoomTaskWritten { conversation : ConversationId, title : String, by : RoomParty }
    | RoomTaskTitled { conversation : ConversationId, task : Int, title : String }
    | RoomClaimed { conversation : ConversationId, task : Int, agent : String, holds : List String, by : RoomParty, seen : Maybe Int }
    | RoomSaid { conversation : ConversationId, from : String, addressed : String, text : String, hops : Int }
    | RoomTurnBegan { conversation : ConversationId, agent : String, answering : RoomParty, hops : Int }
    | RoomStepped { conversation : ConversationId, agent : String, step : String }
    | RoomActed { conversation : ConversationId, agent : String, action : ChatAction }
    | RoomEdited { conversation : ConversationId, agent : String, path : String, added : Int, removed : Int }
    | RoomSpoke { conversation : ConversationId, agent : String, answering : Maybe RoomParty, text : String }
    | RoomTurnEnded { conversation : ConversationId, agent : String, failure : Maybe String }
    | RoomCaughtUp { conversation : ConversationId, agent : String, head : String }
    | RoomCheckpoint { conversation : ConversationId, agent : String, number : Int, commit : String, files : Int, turn : Int, outcome : CheckpointOutcome, git : List String }
    | DesignCritiqued { shot : ShotId, scale : String, findings : List DesignFinding }
    | BrowserPinned { pin : PagePin }
    | BrowserPinResolved { pin : Int, by : PinResolver }
    | BrowserDriven { driver : BrowserDriver, said : String }
    | Unknown String

type Command
    = InputSubmit { text : String }
    | LogSince { seq : Int }
    | DiffAccept { diff : DiffId }
    | DiffReturn { diff : DiffId, note : String }
    | DiffReject { diff : DiffId }
    | DiffFileRule { diff : DiffId, file : String, ruling : FileRuling }
    | DecisionAnswer { decision : DecisionId, choice : String }
    | FileList { query : String }
    | FileOpen { path : String }
    | FileSave { path : String, base : String, text : String }
    | FileExternal { path : String }
    | WidgetEvent { widget : WidgetId, version : Maybe Int, path : Decode.Value, text : Maybe String }
    | WidgetPointer { widget : WidgetId, version : Maybe Int, path : Decode.Value, pointer : Pointer }
    | ToolCall { call : String, integration : String, tool : String, arguments : Decode.Value }
    | WidgetCreate { name : Maybe String, integration : String, tool : String, arguments : Decode.Value }
    | WidgetCreateFromBus { name : Maybe String, source : String }
    | WidgetUndo { question : QuestionId, widget : WidgetId }
    | CommentOnFile { room : String, anchor : String, head : String, quote : String, text : String }
    | CommentOnWidget { widget : WidgetId, text : String }
    | CommentOnNode { node : String, text : String }
    | CommentReply { thread : CommentId, text : String }
    | ThreadResolve { thread : CommentId }
    | PersonInvite { name : String, role : Maybe TeamRole, hours : Maybe Int, scope : Maybe InviteScope, audience : Maybe InviteAudience }
    | InviteRevoke { invite : String }
    | RoomAgentsRule { conversation : ConversationId, agents : RoomAgents }
    | RoomAgentPause { conversation : ConversationId, agent : String, state : BroughtState }
    | RoomAgentRemove { conversation : ConversationId, agent : String }
    | RoomBring { conversation : ConversationId, runtime : BroughtRuntime, terms : BroughtTerms }
    | RoomOffers { conversation : ConversationId }
    | RoomOwnerAnswer { conversation : ConversationId, agent : String, ask : Int, answer : OwnerAnswer }
    | GithubConnect { token : String }
    | IntegrationSecret { integration : String, variable : String, value : String }
    | IntegrationUse { integration : String, use : IntegrationSide }
    | WidgetDrop { widget : WidgetId }
    | WidgetRestore { widget : WidgetId }
    | DevicePair { replaces : Maybe String }
    | DeviceRevoke { device : DeviceId }
    | DeviceAsks {}
    | DeviceDecline { pairing : String }
    | WifiSet { switch : WifiSwitch }
    | PushSubscribe { subscription : Decode.Value }
    | PushUnsubscribe { endpoint : String }
    | PushTest { device : DeviceId }
    | CloudSignIn { way : CloudWay }
    | CloudSignInStop {}
    | CloudSignInReopen {}
    | CloudSignOut {}
    | CloudRevoke { device : String }
    | CloudCompany { act : CompanyAct }
    | SourceWatch { sources : List String }
    | AutoView { call : String, value : Decode.Value }
    | GoalStop { goal : GoalId }
    | QuestionStop { question : QuestionId, keep : Maybe WidgetRevision }
    | QuestionLook { question : QuestionId }
    | QuestionSkip { question : QuestionId, command : String }
    | ChatAction { action : ProviderAction }
    | GoalContinue { goal : GoalId, budget : Int }
    | AgentStop { agent : AgentId }
    | AgentRetry { agent : AgentId }
    | ConsentAnswer { consent : ConsentId, grant : String }
    | ConsentRevoke { consent : ConsentId }
    | MergeResolve { diff : DiffId, side : String }
    | EditorFocused { path : Maybe String }
    | RefFocused { ref : Maybe String }
    | ConversationAsk { question : String, context : Decode.Value }
    | ConversationReply { conversation : ConversationId, text : String, context : Decode.Value }
    | ConversationFork { conversation : ConversationId, turn : String }
    | ChatSay { text : String, session : Maybe SessionRef, delivery : Maybe ChatDelivery, attachments : Maybe (List ChatUpload), addressed : Maybe String, groomWith : Maybe ConfiguredModel }
    | GroomStep { conversation : ConversationId, groom : GroomId, step : GroomStep }
    | ChatStart { conversation : ConversationId, text : String }
    | ChatNew { text : String, place : NewChatPlace, attachments : Maybe (List ChatUpload), waiting : Maybe String, groomWith : Maybe ConfiguredModel }
    | ChatPlace { session : SessionRef, change : PlaceChange }
    | ChatEditsChoose { session : SessionRef, choice : EditsChoice }
    | ReviewRemark { session : SessionRef, remark : Maybe RemarkId, path : String, line : PullLine, text : String }
    | ReviewDrop { session : SessionRef, remark : RemarkId }
    | ReviewSend { session : SessionRef, answer : ReviewAnswer, words : String }
    | ChatRelay { project : String, command : Decode.Value }
    | ChatPresent { session : Maybe SessionRef }
    | PersonActive {}
    | BarPlace { app : String, standing : BarStanding }
    | ChatAccessRemove { app : String }
    | ChatOpener { subject : SubjectKind, widget : Maybe WidgetId }
    | ChatOpen { widget : WidgetId, subject : ChatSubject }
    | DictationPrepare {}
    | DictationConfigure { baseUrl : String, model : String, key : Maybe String }
    | DictationAudio { take : String, step : DictationStep }
    | WorktreeRetire { path : String, work : WorktreeWork }
    | ModelSettings { session : Maybe SessionRef }
    | ModelConfigure { choice : ConfiguredModel, key : Maybe String }
    | ChatModel { session : SessionRef, choice : Maybe ConfiguredModel }
    | DisplayAttach { surfaces : List Held }
    | DisplayAcks { acks : List Painted }
    | SurfaceVisibility { surface : WidgetId, visibility : Visibility }
    | ConversationSet { conversation : ConversationId, setting : ConversationSetting }
    | LayoutAttach { device : String, form : DeviceForm }
    | LayoutCommit { device : String, form : DeviceForm, layout : String, changes : List LayoutChange }
    | LayoutSave { pack : String, name : String, frame : Decode.Value }
    | LayerAccept { proposal : ProposalId }
    | LayerDecline { proposal : ProposalId }
    | PullRule { pull : PullId, ruling : PullRuling }
    | AccessAnswer { access : AccessId, answer : AccessAnswer, note : String }
    | TrustGrant { runs : List String }
    | TrustReview { session : Maybe SessionRef }
    | RunAnswer { ask : DecisionId, answer : RunReply }
    | CapabilityAnswer { ask : DecisionId, answer : CapabilityReply }
    | EvidenceExport { scope : EvidenceScope }
    | PresenceRead {}
    | PresenceTyping { state : TypingState }
    | QueueList { session : SessionRef }
    | QueueRaise { session : SessionRef, number : Int }
    | QueueSend { session : SessionRef, number : Int }
    | QueueRemove { session : SessionRef, number : Int }
    | SpendRead { conversation : ConversationId }
    | PlanRead { conversation : ConversationId }
    | PlanWrite { conversation : ConversationId, title : String }
    | PlanRetitle { conversation : ConversationId, task : Int, title : String }
    | PlanGive { conversation : ConversationId, task : Int, agent : String, lease : Maybe Int }
    | BrowserLook { after : Int }
    | BrowserFit { width : Int, height : Int }
    | BrowserOpen { url : String }
    | BrowserInput { input : BrowserInput }
    | BrowserGo { go : BrowserGo }
    | BrowserCopy { take : BrowserTake }
    | BrowserHandBack {}
    | BrowserHover { x : Float, y : Float, aim : BrowserAim }
    | BrowserPick { at : BrowserAt }
    | BrowserPin { words : String, parts : List BrowserPart, session : SessionRef, addressed : Maybe String }
    | BrowserResolve { pin : Int }
    | BrowserLogs {}
    | BrowserPins {}
    | BrowserForget { origin : Maybe String }

type Reply
    = Problem { problem : Problem }
    | Info { info : Info }
    | FileListed { query : String, paths : List String }
    | TrustAsked { runs : List String, folder : Maybe String }
    | DictationOffered { offer : DictationOffer }
    | DictationHeard { take : String, text : String, stage : DictationStage }
    | FileOpened { path : String, text : String, version : String, access : FileAccess }
    | ToolAnswered { call : String, result : Decode.Value }
    | ToolRefused { call : String, problem : Problem }
    | PersonAdmitted { person : PersonId, name : String, colour : String, role : Role }
    | EditorOpen { path : String, line : Maybe Int, column : Maybe Int, changes : Maybe Baseline }
    | InviteMinted { person : PersonId, name : String, link : String, invite : String, role : TeamRole, expires : Int, scope : Maybe InviteScope, company : Maybe String }
    | MemberAdmitted { person : String, name : String, role : TeamRole, seat : Seat, rights : List String, github : Maybe String, invitation : Maybe Invitation }
    | PairingAsks { asks : List PhoneAsk }
    | PairingMinted { pairing : String, code : String, link : String, qr : String, lifetime : Int, reach : Reach }
    | CloudSignedIn { name : String, device : String, beside : Maybe String }
    | CloudSigningIn { code : String, left : Int }
    | SourceChanged { source : String, value : Decode.Value }
    | AutoViewed { call : String, tree : Decode.Value }
    | DisplayFrame { surface : WidgetId, version : Int, base : Int, edits : Decode.Value }
    | ConversationStarted { conversation : ConversationId, turn : String }
    | ChatOpened { session : SessionRef }
    | RoomOffered { conversation : ConversationId, device : Maybe String, offers : List AgentOffer, rules : RoomAgents }
    | ModelSettingsRead { settings : ProjectModels, session : Maybe SessionRef, choice : Maybe ConfiguredModel, actions : Maybe (List ProviderAction), agents : List CallableAgent }
    | ModelConfigured { settings : ProjectModels, actions : Maybe (List ProviderAction) }
    | ChatModelChanged { session : SessionRef, choice : Maybe ConfiguredModel }
    | ModelSettingsRefused { reason : String }
    | ConversationRecorded { conversation : ConversationId, event : Decode.Value }
    | ArrangementLoaded { sheets : List LayoutSheet, documents : Maybe TabDocuments }
    | LayoutSaved { pack : String, name : String, path : String }
    | QuestionLooked { question : QuestionId, commands : List LiveCommand }
    | PresenceListed { people : List PresencePerson }
    | QueueListed { session : SessionRef, queued : List QueuedChatMessage }
    | SpendListed { conversation : ConversationId, spent : List SpendLine }
    | PlanListed { conversation : ConversationId, tasks : List RoomTask, nextLease : Int }
    | PlanChanged { conversation : ConversationId, task : Int, lease : Maybe Int }
    | BrowserFrame { project : Maybe String, seq : Int, image : Maybe String, width : Int, height : Int, url : String, title : String, driver : BrowserDriver, pointers : List BrowserPointer, marks : List BrowserMark, pins : Int, console : Int, network : Int }
    | BrowserHit { outline : Maybe BrowserOutline }
    | BrowserCopied { text : String }
    | BrowserPicked { pick : PagePick }
    | BrowserPinnedAll { project : Maybe String, pins : List PagePinned }
    | BrowserLogged { console : List BrowserLine, network : List BrowserRequest, sites : List BrowserSite }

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
bodyDecoder messageKind =
    case messageKind of
        "goal.created" ->
            Decode.map2
                (\goal text -> GoalCreated { goal = goal, text = text })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "text" Decode.string)
        "agent.spawned" ->
            Decode.map6
                (\agent goal parent task title role -> AgentSpawned { agent = agent, goal = goal, parent = parent, task = task, title = title, role = role })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.oneOf [ Decode.field "parent" (Decode.nullable (Decode.map AgentId Decode.string)), Decode.succeed Nothing ])
                (Decode.field "task" Decode.string)
                (Decode.oneOf [ Decode.field "title" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "role" (Decode.nullable agentRoleDecoder), Decode.succeed Nothing ])
        "agent.step" ->
            Decode.map3
                (\agent step description -> AgentStep { agent = agent, step = step, description = description })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "step" Decode.int)
                (Decode.field "description" Decode.string)
        "agent.message" ->
            Decode.map3
                (\agent turn text -> AgentMessage { agent = agent, turn = turn, text = text })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "turn" Decode.int)
                (Decode.field "text" Decode.string)
        "agent.acted" ->
            Decode.map2
                (\agent action -> AgentActed { agent = agent, action = action })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "action" chatActionDecoder)
        "agent.finished" ->
            Decode.map2
                (\agent summary -> AgentFinished { agent = agent, summary = summary })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "summary" Decode.string)
        "agent.failed" ->
            Decode.map3
                (\agent reason report -> AgentFailed { agent = agent, reason = reason, report = report })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "reason" Decode.string)
                (Decode.oneOf [ Decode.field "report" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        "budget.tick" ->
            (Decode.succeed
                (\agent inputTokens outputTokens counted cachedTokens writtenTokens model step over -> BudgetTick { agent = agent, inputTokens = inputTokens, outputTokens = outputTokens, counted = counted, cachedTokens = cachedTokens, writtenTokens = writtenTokens, model = model, step = step, over = over })
                |> Decode.map2 (|>) (Decode.field "agent" (Decode.map AgentId Decode.string))
                |> Decode.map2 (|>) (Decode.field "input_tokens" Decode.int)
                |> Decode.map2 (|>) (Decode.field "output_tokens" Decode.int)
                |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "counted" (Decode.nullable tokenCountDecoder), Decode.succeed Nothing ])
                |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "cached_tokens" (Decode.nullable Decode.int), Decode.succeed Nothing ])
                |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "written_tokens" (Decode.nullable Decode.int), Decode.succeed Nothing ])
                |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "model" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "step" (Decode.nullable turnStepDecoder), Decode.succeed Nothing ])
                |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "over" (Decode.nullable Decode.int), Decode.succeed Nothing ])
            )
        "diff.staged" ->
            Decode.map5
                (\diff author claim hunks unshown -> DiffStaged { diff = diff, author = author, claim = claim, hunks = hunks, unshown = unshown })
                (Decode.field "diff" (Decode.map DiffId Decode.string))
                (Decode.field "author" authorDecoder)
                (Decode.field "claim" Decode.string)
                (Decode.field "hunks" (Decode.list hunkDecoder))
                (Decode.oneOf [ Decode.field "unshown" (Decode.nullable (Decode.list unshownFileDecoder)), Decode.succeed Nothing ])
        "workspace.suggested" ->
            Decode.map4
                (\goal project choices direct -> WorkspaceSuggested { goal = goal, project = project, choices = choices, direct = direct })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "project" Decode.string)
                (Decode.field "choices" (Decode.list workspaceChoiceDecoder))
                (Decode.oneOf [ Decode.field "direct" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        "diff.accepted" ->
            Decode.map
                (\diff -> DiffAccepted { diff = diff })
                (Decode.field "diff" (Decode.map DiffId Decode.string))
        "diff.returned" ->
            Decode.map2
                (\diff note -> DiffReturned { diff = diff, note = note })
                (Decode.field "diff" (Decode.map DiffId Decode.string))
                (Decode.field "note" Decode.string)
        "diff.rejected" ->
            Decode.map
                (\diff -> DiffRejected { diff = diff })
                (Decode.field "diff" (Decode.map DiffId Decode.string))
        "diff.file_ruled" ->
            Decode.map3
                (\diff file ruling -> DiffFileRuled { diff = diff, file = file, ruling = ruling })
                (Decode.field "diff" (Decode.map DiffId Decode.string))
                (Decode.field "file" Decode.string)
                (Decode.field "ruling" fileRulingDecoder)
        "diff.applied" ->
            Decode.map3
                (\diff checkout files -> DiffApplied { diff = diff, checkout = checkout, files = files })
                (Decode.field "diff" (Decode.map DiffId Decode.string))
                (Decode.field "checkout" Decode.string)
                (Decode.field "files" (Decode.list appliedFileDecoder))
        "decision.asked" ->
            Decode.map6
                (\decision agent question options elsewhere command -> DecisionAsked { decision = decision, agent = agent, question = question, options = options, elsewhere = elsewhere, command = command })
                (Decode.field "decision" (Decode.map DecisionId Decode.string))
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "question" Decode.string)
                (Decode.field "options" (Decode.list Decode.string))
                (Decode.oneOf [ Decode.field "elsewhere" (Decode.nullable elsewhereDecoder), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "command" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        "decision.answered" ->
            Decode.map3
                (\decision choice by -> DecisionAnswered { decision = decision, choice = choice, by = by })
                (Decode.field "decision" (Decode.map DecisionId Decode.string))
                (Decode.field "choice" Decode.string)
                (Decode.oneOf [ Decode.field "by" (Decode.nullable steererDecoder), Decode.succeed Nothing ])
        "widget.installed" ->
            Decode.map5
                (\widget title source path config -> WidgetInstalled { widget = widget, title = title, source = source, path = path, config = config })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "title" Decode.string)
                (Decode.field "source" Decode.string)
                (Decode.oneOf [ Decode.field "path" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "config" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        "widget.failed" ->
            Decode.map2
                (\widget failure -> WidgetFailed { widget = widget, failure = failure })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "failure" widgetFailureDecoder)
        "widget.kept" ->
            Decode.map2
                (\widget failure -> WidgetKept { widget = widget, failure = failure })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "failure" widgetFailureDecoder)
        "widget.waiting" ->
            Decode.map2
                (\widget integration -> WidgetWaiting { widget = widget, integration = integration })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "integration" Decode.string)
        "widget.dropped" ->
            Decode.map2
                (\widget config -> WidgetDropped { widget = widget, config = config })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.oneOf [ Decode.field "config" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        "mount.online" ->
            Decode.map2
                (\mount widget -> MountOnline { mount = mount, widget = widget })
                (Decode.field "mount" Decode.string)
                (Decode.oneOf [ Decode.field "widget" (Decode.nullable (Decode.map WidgetId Decode.string)), Decode.succeed Nothing ])
        "app.installed" ->
            Decode.map6
                (\app version hash seal source rights -> AppInstalled { app = app, version = version, hash = hash, seal = seal, source = source, rights = rights })
                (Decode.field "app" Decode.string)
                (Decode.field "version" Decode.string)
                (Decode.field "hash" Decode.string)
                (Decode.field "seal" appSealDecoder)
                (Decode.field "source" Decode.string)
                (Decode.field "rights" (Decode.list Decode.string))
        "app.updated" ->
            Decode.map7
                (\app from version hash seal source grown -> AppUpdated { app = app, from = from, version = version, hash = hash, seal = seal, source = source, grown = grown })
                (Decode.field "app" Decode.string)
                (Decode.field "from" Decode.string)
                (Decode.field "version" Decode.string)
                (Decode.field "hash" Decode.string)
                (Decode.field "seal" appSealDecoder)
                (Decode.field "source" Decode.string)
                (Decode.field "grown" (Decode.list Decode.string))
        "app.removed" ->
            Decode.map3
                (\app version data -> AppRemoved { app = app, version = version, data = data })
                (Decode.field "app" Decode.string)
                (Decode.field "version" Decode.string)
                (Decode.field "data" appDataDecoder)
        "mount.offline" ->
            Decode.map3
                (\mount widget why -> MountOffline { mount = mount, widget = widget, why = why })
                (Decode.field "mount" Decode.string)
                (Decode.oneOf [ Decode.field "widget" (Decode.nullable (Decode.map WidgetId Decode.string)), Decode.succeed Nothing ])
                (Decode.field "why" Decode.string)
        "machine.connected" ->
            Decode.map5
                (\machine target path mount access -> MachineConnected { machine = machine, target = target, path = path, mount = mount, access = access })
                (Decode.field "machine" Decode.string)
                (Decode.field "target" Decode.string)
                (Decode.field "path" Decode.string)
                (Decode.field "mount" Decode.string)
                (Decode.field "access" machineAccessDecoder)
        "machine.disconnected" ->
            Decode.map
                (\machine -> MachineDisconnected { machine = machine })
                (Decode.field "machine" Decode.string)
        "widget.live" ->
            Decode.map3
                (\widget shape parts -> WidgetLive { widget = widget, shape = shape, parts = parts })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "shape" widgetShapeDecoder)
                (Decode.field "parts" (Decode.list widgetPartDecoder))
        "person.invited" ->
            Decode.map4
                (\person name colour role -> PersonInvited { person = person, name = name, colour = colour, role = role })
                (Decode.field "person" (Decode.map PersonId Decode.string))
                (Decode.field "name" Decode.string)
                (Decode.field "colour" Decode.string)
                (Decode.field "role" roleDecoder)
        "device.paired" ->
            Decode.map3
                (\device name pairing -> DevicePaired { device = device, name = name, pairing = pairing })
                (Decode.field "device" (Decode.map DeviceId Decode.string))
                (Decode.field "name" Decode.string)
                (Decode.field "pairing" Decode.string)
        "device.asked" ->
            Decode.map3
                (\pairing name expires -> DeviceAsked { pairing = pairing, name = name, expires = expires })
                (Decode.field "pairing" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "expires" Decode.float)
        "device.declined" ->
            Decode.map
                (\pairing -> DeviceDeclined { pairing = pairing })
                (Decode.field "pairing" Decode.string)
        "device.revoked" ->
            Decode.map2
                (\device by -> DeviceRevoked { device = device, by = by })
                (Decode.field "device" (Decode.map DeviceId Decode.string))
                (Decode.field "by" revokerDecoder)
        "push.subscribed" ->
            Decode.map
                (\device -> PushSubscribed { device = device })
                (Decode.field "device" (Decode.map DeviceId Decode.string))
        "push.unsubscribed" ->
            Decode.map2
                (\device ending -> PushUnsubscribed { device = device, ending = ending })
                (Decode.field "device" (Decode.map DeviceId Decode.string))
                (Decode.field "ending" pushEndingDecoder)
        "comment.added" ->
            Decode.map5
                (\comment thread target author text -> CommentAdded { comment = comment, thread = thread, target = target, author = author, text = text })
                (Decode.field "comment" (Decode.map CommentId Decode.string))
                (Decode.oneOf [ Decode.field "thread" (Decode.nullable (Decode.map CommentId Decode.string)), Decode.succeed Nothing ])
                (Decode.field "target" targetDecoder)
                (Decode.field "author" (Decode.map PersonId Decode.string))
                (Decode.field "text" Decode.string)
        "thread.resolved" ->
            Decode.map2
                (\thread by -> ThreadResolved { thread = thread, by = by })
                (Decode.field "thread" (Decode.map CommentId Decode.string))
                (Decode.field "by" (Decode.map PersonId Decode.string))
        "goal.launched" ->
            Decode.map4
                (\goal budget branch model -> GoalLaunched { goal = goal, budget = budget, branch = branch, model = model })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "budget" Decode.int)
                (Decode.field "branch" Decode.string)
                (Decode.field "model" Decode.string)
        "goal.ended" ->
            Decode.map2
                (\goal ending -> GoalEnded { goal = goal, ending = ending })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "ending" goalEndingDecoder)
        "goal.measured" ->
            Decode.map7
                (\goal turns inputTokens cachedTokens outputTokens seconds waitedSeconds -> GoalMeasured { goal = goal, turns = turns, inputTokens = inputTokens, cachedTokens = cachedTokens, outputTokens = outputTokens, seconds = seconds, waitedSeconds = waitedSeconds })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "turns" Decode.int)
                (Decode.field "input_tokens" Decode.int)
                (Decode.field "cached_tokens" Decode.int)
                (Decode.field "output_tokens" Decode.int)
                (Decode.field "seconds" Decode.float)
                (Decode.oneOf [ Decode.field "waited_seconds" (Decode.nullable Decode.float), Decode.succeed Nothing ])
        "agent.touched" ->
            Decode.map3
                (\agent read changed -> AgentTouched { agent = agent, read = read, changed = changed })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "read" (Decode.list Decode.string))
                (Decode.field "changed" (Decode.list Decode.string))
        "agent.ran" ->
            Decode.map3
                (\agent command code -> AgentRan { agent = agent, command = command, code = code })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "command" Decode.string)
                (Decode.field "code" Decode.int)
        "agent.noted" ->
            Decode.map2
                (\agent notes -> AgentNoted { agent = agent, notes = notes })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "notes" (Decode.list agentNoteDecoder))
        "agent.stopped" ->
            Decode.map2
                (\agent cause -> AgentStopped { agent = agent, cause = cause })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "cause" stopCauseDecoder)
        "goal.budget_raised" ->
            Decode.map4
                (\goal previous budget by -> GoalBudgetRaised { goal = goal, previous = previous, budget = budget, by = by })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "previous" Decode.int)
                (Decode.field "budget" Decode.int)
                (Decode.field "by" Decode.string)
        "agent.resumed" ->
            Decode.map2
                (\agent replayed -> AgentResumed { agent = agent, replayed = replayed })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "replayed" Decode.int)
        "agent.thought" ->
            Decode.map3
                (\agent thinking seconds -> AgentThought { agent = agent, thinking = thinking, seconds = seconds })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "thinking" Decode.string)
                (Decode.field "seconds" Decode.float)
        "goal.routed" ->
            Decode.map3
                (\goal target by -> GoalRouted { goal = goal, target = target, by = by })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "target" goalTargetDecoder)
                (Decode.field "by" routingDecoder)
        "agent.faulted" ->
            Decode.map2
                (\agent fault -> AgentFaulted { agent = agent, fault = fault })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "fault" agentFaultDecoder)
        "consent.asked" ->
            (Decode.succeed
                (\consent asker call steered reach said control binds question -> ConsentAsked { consent = consent, asker = asker, call = call, steered = steered, reach = reach, said = said, control = control, binds = binds, question = question })
                |> Decode.map2 (|>) (Decode.field "consent" (Decode.map ConsentId Decode.string))
                |> Decode.map2 (|>) (Decode.field "asker" askerDecoder)
                |> Decode.map2 (|>) (Decode.field "call" consentCallDecoder)
                |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "steered" (Decode.nullable steeringDecoder), Decode.succeed Nothing ])
                |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "reach" (Decode.nullable callReachDecoder), Decode.succeed Nothing ])
                |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "said" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "control" (Decode.nullable Decode.value), Decode.succeed Nothing ])
                |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "binds" (Decode.nullable shellGrantDecoder), Decode.succeed Nothing ])
                |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "question" (Decode.nullable (Decode.map QuestionId Decode.string)), Decode.succeed Nothing ])
            )
        "consent.answered" ->
            Decode.map3
                (\consent grant by -> ConsentAnswered { consent = consent, grant = grant, by = by })
                (Decode.field "consent" (Decode.map ConsentId Decode.string))
                (Decode.field "grant" grantDecoder)
                (Decode.oneOf [ Decode.field "by" (Decode.nullable steererDecoder), Decode.succeed Nothing ])
        "integration.called" ->
            Decode.map3
                (\asker call by -> IntegrationCalled { asker = asker, call = call, by = by })
                (Decode.field "asker" askerDecoder)
                (Decode.field "call" consentCallDecoder)
                (Decode.oneOf [ Decode.field "by" (Decode.nullable steererDecoder), Decode.succeed Nothing ])
        "diff.merged" ->
            Decode.map3
                (\diff goal commit -> DiffMerged { diff = diff, goal = goal, commit = commit })
                (Decode.field "diff" (Decode.map DiffId Decode.string))
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "commit" Decode.string)
        "merge.conflicted" ->
            Decode.map3
                (\diff goal files -> MergeConflicted { diff = diff, goal = goal, files = files })
                (Decode.field "diff" (Decode.map DiffId Decode.string))
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "files" (Decode.list Decode.string))
        "merge.resolved" ->
            Decode.map2
                (\diff side -> MergeResolved { diff = diff, side = side })
                (Decode.field "diff" (Decode.map DiffId Decode.string))
                (Decode.field "side" sideDecoder)
        "schedule.created" ->
            Decode.map4
                (\schedule text everyMinutes runs -> ScheduleCreated { schedule = schedule, text = text, everyMinutes = everyMinutes, runs = runs })
                (Decode.field "schedule" (Decode.map ScheduleId Decode.string))
                (Decode.field "text" Decode.string)
                (Decode.field "every_minutes" Decode.int)
                (Decode.oneOf [ Decode.field "runs" (Decode.nullable Decode.int), Decode.succeed Nothing ])
        "schedule.paused" ->
            Decode.map
                (\schedule -> SchedulePaused { schedule = schedule })
                (Decode.field "schedule" (Decode.map ScheduleId Decode.string))
        "schedule.resumed" ->
            Decode.map
                (\schedule -> ScheduleResumed { schedule = schedule })
                (Decode.field "schedule" (Decode.map ScheduleId Decode.string))
        "schedule.deleted" ->
            Decode.map
                (\schedule -> ScheduleDeleted { schedule = schedule })
                (Decode.field "schedule" (Decode.map ScheduleId Decode.string))
        "schedule.fired" ->
            Decode.map2
                (\schedule firing -> ScheduleFired { schedule = schedule, firing = firing })
                (Decode.field "schedule" (Decode.map ScheduleId Decode.string))
                (Decode.field "firing" firingDecoder)
        "goal.contexted" ->
            Decode.map2
                (\goal items -> GoalContexted { goal = goal, items = items })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "items" (Decode.list contextItemDecoder))
        "agent.ruled" ->
            Decode.map2
                (\agent rules -> AgentRuled { agent = agent, rules = rules })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "rules" (Decode.list ruleAppliedDecoder))
        "question.asked" ->
            Decode.map5
                (\question text items conversation turn -> QuestionAsked { question = question, text = text, items = items, conversation = conversation, turn = turn })
                (Decode.field "question" (Decode.map QuestionId Decode.string))
                (Decode.field "text" Decode.string)
                (Decode.field "items" (Decode.list contextItemDecoder))
                (Decode.oneOf [ Decode.field "conversation" (Decode.nullable (Decode.map ConversationId Decode.string)), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "turn" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        "question.step" ->
            Decode.map3
                (\question step description -> QuestionStep { question = question, step = step, description = description })
                (Decode.field "question" (Decode.map QuestionId Decode.string))
                (Decode.field "step" Decode.int)
                (Decode.field "description" Decode.string)
        "question.touched" ->
            Decode.map2
                (\question read -> QuestionTouched { question = question, read = read })
                (Decode.field "question" (Decode.map QuestionId Decode.string))
                (Decode.field "read" (Decode.list Decode.string))
        "question.message" ->
            Decode.map3
                (\question text item -> QuestionMessage { question = question, text = text, item = item })
                (Decode.field "question" (Decode.map QuestionId Decode.string))
                (Decode.field "text" Decode.string)
                (Decode.oneOf [ Decode.field "item" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        "question.acted" ->
            Decode.map2
                (\question action -> QuestionActed { question = question, action = action })
                (Decode.field "question" (Decode.map QuestionId Decode.string))
                (Decode.field "action" chatActionDecoder)
        "question.helped" ->
            Decode.map2
                (\question helpers -> QuestionHelped { question = question, helpers = helpers })
                (Decode.field "question" (Decode.map QuestionId Decode.string))
                (Decode.field "helpers" (Decode.list helperBegunDecoder))
        "question.planned" ->
            Decode.map2
                (\question steps -> QuestionPlanned { question = question, steps = steps })
                (Decode.field "question" (Decode.map QuestionId Decode.string))
                (Decode.field "steps" (Decode.list planStepDecoder))
        "question.widget" ->
            Decode.map4
                (\question widget source previous -> QuestionWidget { question = question, widget = widget, source = source, previous = previous })
                (Decode.field "question" (Decode.map QuestionId Decode.string))
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "source" Decode.string)
                (Decode.oneOf [ Decode.field "previous" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        "question.widget_preview" ->
            Decode.map
                (\preview -> QuestionWidgetPreview { preview = preview })
                (Decode.field "preview" chatWidgetPreviewDecoder)
        "question.widget_undone" ->
            Decode.map2
                (\question widget -> QuestionWidgetUndone { question = question, widget = widget })
                (Decode.field "question" (Decode.map QuestionId Decode.string))
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
        "question.answered" ->
            Decode.map5
                (\question answer sources tokens costUsd -> QuestionAnswered { question = question, answer = answer, sources = sources, tokens = tokens, costUsd = costUsd })
                (Decode.field "question" (Decode.map QuestionId Decode.string))
                (Decode.field "answer" Decode.string)
                (Decode.field "sources" (Decode.list citationDecoder))
                (Decode.field "tokens" Decode.int)
                (Decode.oneOf [ Decode.field "cost_usd" (Decode.nullable Decode.float), Decode.succeed Nothing ])
        "groom.changed" ->
            Decode.map
                (\groom -> GroomChanged { groom = groom })
                (Decode.field "groom" groomDecoder)
        "question.failed" ->
            Decode.map2
                (\question fault -> QuestionFailed { question = question, fault = fault })
                (Decode.field "question" (Decode.map QuestionId Decode.string))
                (Decode.field "fault" questionFaultDecoder)
        "viewer.set" ->
            Decode.map2
                (\viewer setting -> ViewerSet { viewer = viewer, setting = setting })
                (Decode.field "viewer" Decode.string)
                (Decode.field "setting" viewerSettingDecoder)
        "layout.committed" ->
            Decode.map3
                (\viewer layout change -> LayoutCommitted { viewer = viewer, layout = layout, change = change })
                (Decode.field "viewer" Decode.string)
                (Decode.field "layout" Decode.string)
                (Decode.field "change" layoutChangeDecoder)
        "arrangement.committed" ->
            Decode.map5
                (\person device form layout changes -> ArrangementCommitted { person = person, device = device, form = form, layout = layout, changes = changes })
                (Decode.field "person" (Decode.map PersonId Decode.string))
                (Decode.field "device" Decode.string)
                (Decode.field "form" deviceFormDecoder)
                (Decode.field "layout" Decode.string)
                (Decode.field "changes" (Decode.list layoutChangeDecoder))
        "pack.installed" ->
            Decode.map2
                (\widget pack -> PackInstalled { widget = widget, pack = pack })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "pack" Decode.string)
        "workspace.built" ->
            Decode.map2
                (\stack mode -> WorkspaceBuilt { stack = stack, mode = mode })
                (Decode.field "stack" (Decode.list layerEntryDecoder))
                (Decode.field "mode" stackModeDecoder)
        "workspace.failed" ->
            Decode.map3
                (\scope path failure -> WorkspaceFailed { scope = scope, path = path, failure = failure })
                (Decode.field "scope" layerScopeDecoder)
                (Decode.field "path" Decode.string)
                (Decode.field "failure" layerFailureDecoder)
        "workspace.fell_back" ->
            Decode.map2
                (\fallback stack -> WorkspaceFellBack { fallback = fallback, stack = stack })
                (Decode.field "fallback" fallbackDecoder)
                (Decode.field "stack" (Decode.list layerEntryDecoder))
        "layer.proposed" ->
            Decode.map8
                (\proposal scope path source changes before after capabilities -> LayerProposed { proposal = proposal, scope = scope, path = path, source = source, changes = changes, before = before, after = after, capabilities = capabilities })
                (Decode.field "proposal" (Decode.map ProposalId Decode.string))
                (Decode.field "scope" layerScopeDecoder)
                (Decode.field "path" Decode.string)
                (Decode.field "source" Decode.string)
                (Decode.field "changes" (Decode.list layerChangeDecoder))
                (Decode.field "before" (Decode.list statusFactDecoder))
                (Decode.field "after" (Decode.list statusFactDecoder))
                (Decode.field "capabilities" (Decode.list capabilityDecoder))
        "layer.accepted" ->
            Decode.map2
                (\proposal path -> LayerAccepted { proposal = proposal, path = path })
                (Decode.field "proposal" (Decode.map ProposalId Decode.string))
                (Decode.field "path" Decode.string)
        "layer.declined" ->
            Decode.map
                (\proposal -> LayerDeclined { proposal = proposal })
                (Decode.field "proposal" (Decode.map ProposalId Decode.string))
        "pull.landed" ->
            Decode.map
                (\snapshot -> PullLanded { snapshot = snapshot })
                (Decode.field "snapshot" pullSnapshotDecoder)
        "pull.ruled" ->
            Decode.map6
                (\pull revision ruling by name review -> PullRuled { pull = pull, revision = revision, ruling = ruling, by = by, name = name, review = review })
                (Decode.field "pull" (Decode.map PullId Decode.string))
                (Decode.field "revision" Decode.string)
                (Decode.field "ruling" pullRulingDecoder)
                (Decode.field "by" (Decode.map PersonId Decode.string))
                (Decode.field "name" Decode.string)
                (Decode.field "review" Decode.string)
        "pull.ended" ->
            Decode.map2
                (\pull ending -> PullEnded { pull = pull, ending = ending })
                (Decode.field "pull" (Decode.map PullId Decode.string))
                (Decode.field "ending" pullEndingDecoder)
        "member.joined" ->
            Decode.map4
                (\person name role team -> MemberJoined { person = person, name = name, role = role, team = team })
                (Decode.field "person" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "role" Decode.string)
                (Decode.field "team" Decode.string)
        "access.requested" ->
            Decode.map4
                (\access capability reason approvers -> AccessRequested { access = access, capability = capability, reason = reason, approvers = approvers })
                (Decode.field "access" (Decode.map AccessId Decode.string))
                (Decode.field "capability" Decode.string)
                (Decode.field "reason" Decode.string)
                (Decode.field "approvers" (Decode.list Decode.string))
        "access.asked" ->
            Decode.map5
                (\access person name capability reason -> AccessAsked { access = access, person = person, name = name, capability = capability, reason = reason })
                (Decode.field "access" (Decode.map AccessId Decode.string))
                (Decode.field "person" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "capability" Decode.string)
                (Decode.field "reason" Decode.string)
        "access.granted" ->
            Decode.map2
                (\access by -> AccessGranted { access = access, by = by })
                (Decode.field "access" (Decode.map AccessId Decode.string))
                (Decode.field "by" Decode.string)
        "access.denied" ->
            Decode.map3
                (\access by note -> AccessDenied { access = access, by = by, note = note })
                (Decode.field "access" (Decode.map AccessId Decode.string))
                (Decode.field "by" Decode.string)
                (Decode.field "note" Decode.string)
        "work.imported" ->
            Decode.map4
                (\source path objects links -> WorkImported { source = source, path = path, objects = objects, links = links })
                (Decode.field "source" Decode.string)
                (Decode.field "path" Decode.string)
                (Decode.field "objects" Decode.int)
                (Decode.field "links" Decode.int)
        "review.ruled" ->
            Decode.map6
                (\item by name role verdict stamp -> ReviewRuled { item = item, by = by, name = name, role = role, verdict = verdict, stamp = stamp })
                (Decode.field "item" reviewItemDecoder)
                (Decode.field "by" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "role" teamRoleDecoder)
                (Decode.field "verdict" verdictDecoder)
                (Decode.field "stamp" Decode.string)
        "review.stood" ->
            Decode.map2
                (\item standing -> ReviewStood { item = item, standing = standing })
                (Decode.field "item" reviewItemDecoder)
                (Decode.field "standing" reviewStandingDecoder)
        "goal.asked" ->
            Decode.map3
                (\goal by name -> GoalAsked { goal = goal, by = by, name = name })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "by" Decode.string)
                (Decode.field "name" Decode.string)
        "invite.issued" ->
            Decode.map7
                (\invite person name role expires by scope -> InviteIssued { invite = invite, person = person, name = name, role = role, expires = expires, by = by, scope = scope })
                (Decode.field "invite" Decode.string)
                (Decode.field "person" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "role" teamRoleDecoder)
                (Decode.field "expires" Decode.int)
                (Decode.field "by" Decode.string)
                (Decode.oneOf [ Decode.field "scope" (Decode.nullable inviteScopeDecoder), Decode.succeed Nothing ])
        "invite.revoked" ->
            Decode.map2
                (\invite by -> InviteRevoked { invite = invite, by = by })
                (Decode.field "invite" Decode.string)
                (Decode.field "by" Decode.string)
        "member.signed_in" ->
            Decode.map4
                (\person name role entry -> MemberSignedIn { person = person, name = name, role = role, entry = entry })
                (Decode.field "person" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "role" teamRoleDecoder)
                (Decode.field "entry" entryDecoder)
        "member.departed" ->
            Decode.map2
                (\person by -> MemberDeparted { person = person, by = by })
                (Decode.field "person" Decode.string)
                (Decode.field "by" Decode.string)
        "github.connected" ->
            Decode.map2
                (\person login -> GithubConnected { person = person, login = login })
                (Decode.field "person" Decode.string)
                (Decode.field "login" Decode.string)
        "design.shot" ->
            Decode.map6
                (\shot agent target width height label -> DesignShot { shot = shot, agent = agent, target = target, width = width, height = height, label = label })
                (Decode.field "shot" (Decode.map ShotId Decode.string))
                (Decode.oneOf [ Decode.field "agent" (Decode.nullable (Decode.map AgentId Decode.string)), Decode.succeed Nothing ])
                (Decode.field "target" designTargetDecoder)
                (Decode.field "width" Decode.int)
                (Decode.field "height" Decode.int)
                (Decode.field "label" Decode.string)
        "goal.followed" ->
            Decode.map6
                (\goal turn text target by comment -> GoalFollowed { goal = goal, turn = turn, text = text, target = target, by = by, comment = comment })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "turn" Decode.int)
                (Decode.field "text" Decode.string)
                (Decode.field "target" followTargetDecoder)
                (Decode.oneOf [ Decode.field "by" (Decode.nullable steererDecoder), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "comment" (Decode.nullable (Decode.map CommentId Decode.string)), Decode.succeed Nothing ])
        "wheel.taken" ->
            Decode.map2
                (\goal by -> WheelTaken { goal = goal, by = by })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "by" steererDecoder)
        "wheel.handed" ->
            Decode.map3
                (\goal by holder -> WheelHanded { goal = goal, by = by, holder = holder })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "by" steererDecoder)
                (Decode.field "holder" steererDecoder)
        "wheel.interjected" ->
            Decode.map6
                (\goal interjection agent by text source -> WheelInterjected { goal = goal, interjection = interjection, agent = agent, by = by, text = text, source = source })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "interjection" (Decode.map InterjectionId Decode.string))
                (Decode.oneOf [ Decode.field "agent" (Decode.nullable (Decode.map AgentId Decode.string)), Decode.succeed Nothing ])
                (Decode.field "by" steererDecoder)
                (Decode.field "text" Decode.string)
                (Decode.field "source" interjectionSourceDecoder)
        "wheel.let_in" ->
            Decode.map2
                (\interjection by -> WheelLetIn { interjection = interjection, by = by })
                (Decode.field "interjection" (Decode.map InterjectionId Decode.string))
                (Decode.field "by" letInByDecoder)
        "wheel.reached" ->
            Decode.map2
                (\interjection agent -> WheelReached { interjection = interjection, agent = agent })
                (Decode.field "interjection" (Decode.map InterjectionId Decode.string))
                (Decode.field "agent" (Decode.map AgentId Decode.string))
        "chat.queued" ->
            Decode.map5
                (\chat by text attachments before -> ChatQueued { chat = chat, by = by, text = text, attachments = attachments, before = before })
                (Decode.field "chat" sessionRefDecoder)
                (Decode.field "by" steererDecoder)
                (Decode.field "text" Decode.string)
                (Decode.oneOf [ Decode.field "attachments" (Decode.nullable (Decode.list chatAttachmentDecoder)), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "before" (Decode.nullable Decode.int), Decode.succeed Nothing ])
        "chat.queue_started" ->
            Decode.map
                (\number -> ChatQueueStarted { number = number })
                (Decode.field "number" Decode.int)
        "chat.queue_finished" ->
            Decode.map3
                (\number failure withdrawn -> ChatQueueFinished { number = number, failure = failure, withdrawn = withdrawn })
                (Decode.field "number" Decode.int)
                (Decode.oneOf [ Decode.field "failure" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "withdrawn" (Decode.nullable steererDecoder), Decode.succeed Nothing ])
        "chat.placed" ->
            Decode.map2
                (\session place -> ChatPlaced { session = session, place = place })
                (Decode.field "session" sessionRefDecoder)
                (Decode.field "place" chatLocationDecoder)
        "chat.edits_chosen" ->
            Decode.map2
                (\session choice -> ChatEditsChosen { session = session, choice = choice })
                (Decode.field "session" sessionRefDecoder)
                (Decode.field "choice" editsChoiceDecoder)
        "pull_review.opened" ->
            Decode.map2
                (\session pull -> PullReviewOpened { session = session, pull = pull })
                (Decode.field "session" sessionRefDecoder)
                (Decode.field "pull" pulledDecoder)
        "pull_review.remarked" ->
            Decode.map2
                (\session remark -> PullReviewRemarked { session = session, remark = remark })
                (Decode.field "session" sessionRefDecoder)
                (Decode.field "remark" pullRemarkDecoder)
        "pull_review.dropped" ->
            Decode.map2
                (\session remark -> PullReviewDropped { session = session, remark = remark })
                (Decode.field "session" sessionRefDecoder)
                (Decode.field "remark" (Decode.map RemarkId Decode.string))
        "pull_review.worded" ->
            Decode.map3
                (\session answer words -> PullReviewWorded { session = session, answer = answer, words = words })
                (Decode.field "session" sessionRefDecoder)
                (Decode.field "answer" reviewAnswerDecoder)
                (Decode.field "words" Decode.string)
        "pull_review.sent" ->
            Decode.map5
                (\session answer words remarks url -> PullReviewSent { session = session, answer = answer, words = words, remarks = remarks, url = url })
                (Decode.field "session" sessionRefDecoder)
                (Decode.field "answer" reviewAnswerDecoder)
                (Decode.field "words" Decode.string)
                (Decode.field "remarks" (Decode.list (Decode.map RemarkId Decode.string)))
                (Decode.field "url" Decode.string)
        "chat.moved" ->
            Decode.map3
                (\session into by -> ChatMoved { session = session, into = into, by = by })
                (Decode.field "session" sessionRefDecoder)
                (Decode.field "into" Decode.string)
                (Decode.field "by" chatMoverDecoder)
        "chat.appeared" ->
            Decode.map2
                (\widget place -> ChatAppeared { widget = widget, place = place })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "place" chatPlaceDecoder)
        "chat.vanished" ->
            Decode.map
                (\widget -> ChatVanished { widget = widget })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
        "clip.changed" ->
            Decode.map3
                (\widget clip change -> ClipChanged { widget = widget, clip = clip, change = change })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "clip" (Decode.map ClipId Decode.string))
                (Decode.field "change" clipChangeDecoder)
        "chat.access_granted" ->
            Decode.map5
                (\app widget title rights opens -> ChatAccessGranted { app = app, widget = widget, title = title, rights = rights, opens = opens })
                (Decode.field "app" Decode.string)
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "title" Decode.string)
                (Decode.field "rights" (Decode.list Decode.string))
                (Decode.field "opens" (Decode.list subjectKindDecoder))
        "chat.access_removed" ->
            Decode.map
                (\app -> ChatAccessRemoved { app = app })
                (Decode.field "app" Decode.string)
        "bar.placed" ->
            Decode.map2
                (\app standing -> BarPlaced { app = app, standing = standing })
                (Decode.field "app" Decode.string)
                (Decode.field "standing" barStandingDecoder)
        "chat.opener_set" ->
            Decode.map2
                (\subject widget -> ChatOpenerSet { subject = subject, widget = widget })
                (Decode.field "subject" subjectKindDecoder)
                (Decode.oneOf [ Decode.field "widget" (Decode.nullable (Decode.map WidgetId Decode.string)), Decode.succeed Nothing ])
        "chat.handed" ->
            Decode.map2
                (\widget subject -> ChatHanded { widget = widget, subject = subject })
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "subject" chatSubjectDecoder)
        "worktree.retired" ->
            Decode.map2
                (\path work -> WorktreeRetired { path = path, work = work })
                (Decode.field "path" Decode.string)
                (Decode.field "work" worktreeWorkDecoder)
        "run.asked" ->
            Decode.map4
                (\ask agent commands folder -> RunAsked { ask = ask, agent = agent, commands = commands, folder = folder })
                (Decode.field "ask" (Decode.map DecisionId Decode.string))
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "commands" (Decode.list Decode.string))
                (Decode.field "folder" Decode.string)
        "run.answered" ->
            Decode.map2
                (\ask answer -> RunAnswered { ask = ask, answer = answer })
                (Decode.field "ask" (Decode.map DecisionId Decode.string))
                (Decode.field "answer" runReplyDecoder)
        "capability.asked" ->
            Decode.map5
                (\ask asker capability why command -> CapabilityAsked { ask = ask, asker = asker, capability = capability, why = why, command = command })
                (Decode.field "ask" (Decode.map DecisionId Decode.string))
                (Decode.field "asker" capabilityAskerDecoder)
                (Decode.field "capability" turnCapabilityDecoder)
                (Decode.field "why" Decode.string)
                (Decode.oneOf [ Decode.field "command" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        "capability.answered" ->
            Decode.map2
                (\ask answer -> CapabilityAnswered { ask = ask, answer = answer })
                (Decode.field "ask" (Decode.map DecisionId Decode.string))
                (Decode.field "answer" capabilityReplyDecoder)
        "goal.rewound" ->
            Decode.map2
                (\goal turn -> GoalRewound { goal = goal, turn = turn })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "turn" Decode.int)
        "session.set" ->
            Decode.map3
                (\goal setting by -> SessionSet { goal = goal, setting = setting, by = by })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "setting" sessionSettingDecoder)
                (Decode.field "by" Decode.string)
        "session.undone" ->
            Decode.map2
                (\goal by -> SessionUndone { goal = goal, by = by })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "by" Decode.string)
        "session.marked" ->
            Decode.map2
                (\session pin -> SessionMarked { session = session, pin = pin })
                (Decode.field "session" sessionRefDecoder)
                (Decode.field "pin" sessionPinDecoder)
        "log.repaired" ->
            Decode.map2
                (\backup lines -> LogRepaired { backup = backup, lines = lines })
                (Decode.field "backup" Decode.string)
                (Decode.field "lines" (Decode.list Decode.int))
        "log.set_aside" ->
            Decode.map4
                (\kind reason bytes file -> LogSetAside { kind = kind, reason = reason, bytes = bytes, file = file })
                (Decode.oneOf [ Decode.field "kind" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.field "reason" setAsideDecoder)
                (Decode.field "bytes" Decode.int)
                (Decode.field "file" Decode.string)
        "widget.aimed" ->
            Decode.map4
                (\goal aim by reason -> WidgetAimed { goal = goal, aim = aim, by = by, reason = reason })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "aim" widgetAimDecoder)
                (Decode.field "by" aimedByDecoder)
                (Decode.field "reason" Decode.string)
        "widget.made" ->
            Decode.map6
                (\goal widget path previous source config -> WidgetMade { goal = goal, widget = widget, path = path, previous = previous, source = source, config = config })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "widget" (Decode.map WidgetId Decode.string))
                (Decode.field "path" Decode.string)
                (Decode.oneOf [ Decode.field "previous" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "source" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "config" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        "goal.arranged" ->
            Decode.map5
                (\goal ops said before audience -> GoalArranged { goal = goal, ops = ops, said = said, before = before, audience = audience })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
                (Decode.field "ops" (Decode.list arrangementOpDecoder))
                (Decode.field "said" Decode.string)
                (Decode.field "before" (Decode.list layoutSheetDecoder))
                (Decode.oneOf [ Decode.field "audience" (Decode.nullable audienceDecoder), Decode.succeed Nothing ])
        "goal.unarranged" ->
            Decode.map
                (\goal -> GoalUnarranged { goal = goal })
                (Decode.field "goal" (Decode.map GoalId Decode.string))
        "question.arranged" ->
            Decode.map4
                (\question ops said audience -> QuestionArranged { question = question, ops = ops, said = said, audience = audience })
                (Decode.field "question" (Decode.map QuestionId Decode.string))
                (Decode.field "ops" (Decode.list arrangementOpDecoder))
                (Decode.field "said" Decode.string)
                (Decode.oneOf [ Decode.field "audience" (Decode.nullable audienceDecoder), Decode.succeed Nothing ])
        "agent.unresponsive" ->
            Decode.map3
                (\agent minutes waiting -> AgentUnresponsive { agent = agent, minutes = minutes, waiting = waiting })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "minutes" Decode.int)
                (Decode.field "waiting" agentWaitDecoder)
        "agent.responding" ->
            Decode.map
                (\agent -> AgentResponding { agent = agent })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
        "agent.retried" ->
            Decode.map2
                (\agent replayed -> AgentRetried { agent = agent, replayed = replayed })
                (Decode.field "agent" (Decode.map AgentId Decode.string))
                (Decode.field "replayed" Decode.int)
        "room.opened" ->
            Decode.map4
                (\conversation branch head owner -> RoomOpened { conversation = conversation, branch = branch, head = head, owner = owner })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "branch" Decode.string)
                (Decode.field "head" Decode.string)
                (Decode.field "owner" steererDecoder)
        "room.joined" ->
            Decode.map2
                (\conversation agent -> RoomJoined { conversation = conversation, agent = agent })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" roomAgentDecoder)
        "room.roles" ->
            Decode.map3
                (\conversation agent roles -> RoomRoles { conversation = conversation, agent = agent, roles = roles })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.field "roles" (Decode.list roomRoleDecoder))
        "room.agents_set" ->
            Decode.map3
                (\conversation agents by -> RoomAgentsSet { conversation = conversation, agents = agents, by = by })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agents" roomAgentsDecoder)
                (Decode.field "by" steererDecoder)
        "room.agent_paused" ->
            Decode.map4
                (\conversation agent state by -> RoomAgentPaused { conversation = conversation, agent = agent, state = state, by = by })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.field "state" broughtStateDecoder)
                (Decode.field "by" steererDecoder)
        "room.owner_asked" ->
            Decode.map6
                (\conversation agent name ask owner about -> RoomOwnerAsked { conversation = conversation, agent = agent, name = name, ask = ask, owner = owner, about = about })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "ask" Decode.int)
                (Decode.field "owner" steererDecoder)
                (Decode.field "about" ownerAboutDecoder)
        "room.owner_answered" ->
            Decode.map5
                (\conversation agent ask answer by -> RoomOwnerAnswered { conversation = conversation, agent = agent, ask = ask, answer = answer, by = by })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.field "ask" Decode.int)
                (Decode.field "answer" ownerAnswerDecoder)
                (Decode.field "by" steererDecoder)
        "room.agent_left" ->
            Decode.map3
                (\conversation agent by -> RoomAgentLeft { conversation = conversation, agent = agent, by = by })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.field "by" steererDecoder)
        "room.spent" ->
            Decode.map5
                (\conversation agent payer tokens cost -> RoomSpent { conversation = conversation, agent = agent, payer = payer, tokens = tokens, cost = cost })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.field "payer" steererDecoder)
                (Decode.field "tokens" Decode.int)
                (Decode.oneOf [ Decode.field "cost" (Decode.nullable Decode.float), Decode.succeed Nothing ])
        "room.narrowed" ->
            Decode.map3
                (\conversation agent allowed -> RoomNarrowed { conversation = conversation, agent = agent, allowed = allowed })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.oneOf [ Decode.field "allowed" (Decode.nullable (Decode.list roomRoleDecoder)), Decode.succeed Nothing ])
        "room.task_written" ->
            Decode.map3
                (\conversation title by -> RoomTaskWritten { conversation = conversation, title = title, by = by })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "title" Decode.string)
                (Decode.field "by" roomPartyDecoder)
        "room.task_titled" ->
            Decode.map3
                (\conversation task title -> RoomTaskTitled { conversation = conversation, task = task, title = title })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "task" Decode.int)
                (Decode.field "title" Decode.string)
        "room.claimed" ->
            Decode.map6
                (\conversation task agent holds by seen -> RoomClaimed { conversation = conversation, task = task, agent = agent, holds = holds, by = by, seen = seen })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "task" Decode.int)
                (Decode.field "agent" Decode.string)
                (Decode.field "holds" (Decode.list Decode.string))
                (Decode.field "by" roomPartyDecoder)
                (Decode.oneOf [ Decode.field "seen" (Decode.nullable Decode.int), Decode.succeed Nothing ])
        "room.said" ->
            Decode.map5
                (\conversation from addressed text hops -> RoomSaid { conversation = conversation, from = from, addressed = addressed, text = text, hops = hops })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "from" Decode.string)
                (Decode.field "addressed" Decode.string)
                (Decode.field "text" Decode.string)
                (Decode.field "hops" Decode.int)
        "room.turn_began" ->
            Decode.map4
                (\conversation agent answering hops -> RoomTurnBegan { conversation = conversation, agent = agent, answering = answering, hops = hops })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.field "answering" roomPartyDecoder)
                (Decode.field "hops" Decode.int)
        "room.stepped" ->
            Decode.map3
                (\conversation agent step -> RoomStepped { conversation = conversation, agent = agent, step = step })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.field "step" Decode.string)
        "room.acted" ->
            Decode.map3
                (\conversation agent action -> RoomActed { conversation = conversation, agent = agent, action = action })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.field "action" chatActionDecoder)
        "room.edited" ->
            Decode.map5
                (\conversation agent path added removed -> RoomEdited { conversation = conversation, agent = agent, path = path, added = added, removed = removed })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.field "path" Decode.string)
                (Decode.field "added" Decode.int)
                (Decode.field "removed" Decode.int)
        "room.spoke" ->
            Decode.map4
                (\conversation agent answering text -> RoomSpoke { conversation = conversation, agent = agent, answering = answering, text = text })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.oneOf [ Decode.field "answering" (Decode.nullable roomPartyDecoder), Decode.succeed Nothing ])
                (Decode.field "text" Decode.string)
        "room.turn_ended" ->
            Decode.map3
                (\conversation agent failure -> RoomTurnEnded { conversation = conversation, agent = agent, failure = failure })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.oneOf [ Decode.field "failure" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        "room.caught_up" ->
            Decode.map3
                (\conversation agent head -> RoomCaughtUp { conversation = conversation, agent = agent, head = head })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.field "head" Decode.string)
        "room.checkpoint" ->
            Decode.map8
                (\conversation agent number commit files turn outcome git -> RoomCheckpoint { conversation = conversation, agent = agent, number = number, commit = commit, files = files, turn = turn, outcome = outcome, git = git })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "agent" Decode.string)
                (Decode.field "number" Decode.int)
                (Decode.field "commit" Decode.string)
                (Decode.field "files" Decode.int)
                (Decode.field "turn" Decode.int)
                (Decode.field "outcome" checkpointOutcomeDecoder)
                (Decode.field "git" (Decode.list Decode.string))
        "design.critiqued" ->
            Decode.map3
                (\shot scale findings -> DesignCritiqued { shot = shot, scale = scale, findings = findings })
                (Decode.field "shot" (Decode.map ShotId Decode.string))
                (Decode.field "scale" Decode.string)
                (Decode.field "findings" (Decode.list designFindingDecoder))
        "browser.pinned" ->
            Decode.map
                (\pin -> BrowserPinned { pin = pin })
                (Decode.field "pin" pagePinDecoder)
        "browser.pin_resolved" ->
            Decode.map2
                (\pin by -> BrowserPinResolved { pin = pin, by = by })
                (Decode.field "pin" Decode.int)
                (Decode.field "by" pinResolverDecoder)
        "browser.driven" ->
            Decode.map2
                (\driver said -> BrowserDriven { driver = driver, said = said })
                (Decode.field "driver" browserDriverDecoder)
                (Decode.field "said" Decode.string)
        _ ->
            Decode.succeed (Unknown messageKind)

replyDecoder : String -> Decode.Decoder Reply
replyDecoder messageKind =
    case messageKind of
        "problem" ->
            Decode.map
                (\problem -> Problem { problem = problem })
                (Decode.field "problem" problemDecoder)
        "info" ->
            Decode.map
                (\info -> Info { info = info })
                (Decode.field "info" infoDecoder)
        "file.listed" ->
            Decode.map2
                (\query paths -> FileListed { query = query, paths = paths })
                (Decode.field "query" Decode.string)
                (Decode.field "paths" (Decode.list Decode.string))
        "trust.asked" ->
            Decode.map2
                (\runs folder -> TrustAsked { runs = runs, folder = folder })
                (Decode.field "runs" (Decode.list Decode.string))
                (Decode.oneOf [ Decode.field "folder" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        "dictation.offered" ->
            Decode.map
                (\offer -> DictationOffered { offer = offer })
                (Decode.field "offer" dictationOfferDecoder)
        "dictation.heard" ->
            Decode.map3
                (\take text stage -> DictationHeard { take = take, text = text, stage = stage })
                (Decode.field "take" Decode.string)
                (Decode.field "text" Decode.string)
                (Decode.field "stage" dictationStageDecoder)
        "file.opened" ->
            Decode.map4
                (\path text version access -> FileOpened { path = path, text = text, version = version, access = access })
                (Decode.field "path" Decode.string)
                (Decode.field "text" Decode.string)
                (Decode.field "version" Decode.string)
                (Decode.field "access" fileAccessDecoder)
        "tool.answered" ->
            Decode.map2
                (\call result -> ToolAnswered { call = call, result = result })
                (Decode.field "call" Decode.string)
                (Decode.field "result" Decode.value)
        "tool.refused" ->
            Decode.map2
                (\call problem -> ToolRefused { call = call, problem = problem })
                (Decode.field "call" Decode.string)
                (Decode.field "problem" problemDecoder)
        "person.admitted" ->
            Decode.map4
                (\person name colour role -> PersonAdmitted { person = person, name = name, colour = colour, role = role })
                (Decode.field "person" (Decode.map PersonId Decode.string))
                (Decode.field "name" Decode.string)
                (Decode.field "colour" Decode.string)
                (Decode.field "role" roleDecoder)
        "editor.open" ->
            Decode.map4
                (\path line column changes -> EditorOpen { path = path, line = line, column = column, changes = changes })
                (Decode.field "path" Decode.string)
                (Decode.oneOf [ Decode.field "line" (Decode.nullable Decode.int), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "column" (Decode.nullable Decode.int), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "changes" (Decode.nullable baselineDecoder), Decode.succeed Nothing ])
        "invite.minted" ->
            Decode.map8
                (\person name link invite role expires scope company -> InviteMinted { person = person, name = name, link = link, invite = invite, role = role, expires = expires, scope = scope, company = company })
                (Decode.field "person" (Decode.map PersonId Decode.string))
                (Decode.field "name" Decode.string)
                (Decode.field "link" Decode.string)
                (Decode.field "invite" Decode.string)
                (Decode.field "role" teamRoleDecoder)
                (Decode.field "expires" Decode.int)
                (Decode.oneOf [ Decode.field "scope" (Decode.nullable inviteScopeDecoder), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "company" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        "member.admitted" ->
            Decode.map7
                (\person name role seat rights github invitation -> MemberAdmitted { person = person, name = name, role = role, seat = seat, rights = rights, github = github, invitation = invitation })
                (Decode.field "person" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "role" teamRoleDecoder)
                (Decode.field "seat" seatDecoder)
                (Decode.field "rights" (Decode.list Decode.string))
                (Decode.oneOf [ Decode.field "github" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "invitation" (Decode.nullable invitationDecoder), Decode.succeed Nothing ])
        "pairing.asks" ->
            Decode.map
                (\asks -> PairingAsks { asks = asks })
                (Decode.field "asks" (Decode.list phoneAskDecoder))
        "pairing.minted" ->
            Decode.map6
                (\pairing code link qr lifetime reach -> PairingMinted { pairing = pairing, code = code, link = link, qr = qr, lifetime = lifetime, reach = reach })
                (Decode.field "pairing" Decode.string)
                (Decode.field "code" Decode.string)
                (Decode.field "link" Decode.string)
                (Decode.field "qr" Decode.string)
                (Decode.field "lifetime" Decode.int)
                (Decode.field "reach" reachDecoder)
        "cloud.signed_in" ->
            Decode.map3
                (\name device beside -> CloudSignedIn { name = name, device = device, beside = beside })
                (Decode.field "name" Decode.string)
                (Decode.field "device" Decode.string)
                (Decode.oneOf [ Decode.field "beside" (Decode.nullable Decode.string), Decode.succeed Nothing ])
        "cloud.signing_in" ->
            Decode.map2
                (\code left -> CloudSigningIn { code = code, left = left })
                (Decode.field "code" Decode.string)
                (Decode.field "left" Decode.int)
        "source.changed" ->
            Decode.map2
                (\source value -> SourceChanged { source = source, value = value })
                (Decode.field "source" Decode.string)
                (Decode.field "value" Decode.value)
        "auto.viewed" ->
            Decode.map2
                (\call tree -> AutoViewed { call = call, tree = tree })
                (Decode.field "call" Decode.string)
                (Decode.field "tree" Decode.value)
        "display.frame" ->
            Decode.map4
                (\surface version base edits -> DisplayFrame { surface = surface, version = version, base = base, edits = edits })
                (Decode.field "surface" (Decode.map WidgetId Decode.string))
                (Decode.field "version" Decode.int)
                (Decode.field "base" Decode.int)
                (Decode.field "edits" Decode.value)
        "conversation.started" ->
            Decode.map2
                (\conversation turn -> ConversationStarted { conversation = conversation, turn = turn })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "turn" Decode.string)
        "chat.opened" ->
            Decode.map
                (\session -> ChatOpened { session = session })
                (Decode.field "session" sessionRefDecoder)
        "room.offered" ->
            Decode.map4
                (\conversation device offers rules -> RoomOffered { conversation = conversation, device = device, offers = offers, rules = rules })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.oneOf [ Decode.field "device" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.field "offers" (Decode.list agentOfferDecoder))
                (Decode.field "rules" roomAgentsDecoder)
        "model.settings_read" ->
            Decode.map5
                (\settings session choice actions agents -> ModelSettingsRead { settings = settings, session = session, choice = choice, actions = actions, agents = agents })
                (Decode.field "settings" projectModelsDecoder)
                (Decode.oneOf [ Decode.field "session" (Decode.nullable sessionRefDecoder), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "choice" (Decode.nullable configuredModelDecoder), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "actions" (Decode.nullable (Decode.list providerActionDecoder)), Decode.succeed Nothing ])
                (Decode.field "agents" (Decode.list callableAgentDecoder))
        "model.configured" ->
            Decode.map2
                (\settings actions -> ModelConfigured { settings = settings, actions = actions })
                (Decode.field "settings" projectModelsDecoder)
                (Decode.oneOf [ Decode.field "actions" (Decode.nullable (Decode.list providerActionDecoder)), Decode.succeed Nothing ])
        "chat.model_changed" ->
            Decode.map2
                (\session choice -> ChatModelChanged { session = session, choice = choice })
                (Decode.field "session" sessionRefDecoder)
                (Decode.oneOf [ Decode.field "choice" (Decode.nullable configuredModelDecoder), Decode.succeed Nothing ])
        "model.settings_refused" ->
            Decode.map
                (\reason -> ModelSettingsRefused { reason = reason })
                (Decode.field "reason" Decode.string)
        "conversation.recorded" ->
            Decode.map2
                (\conversation event -> ConversationRecorded { conversation = conversation, event = event })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "event" Decode.value)
        "arrangement.loaded" ->
            Decode.map2
                (\sheets documents -> ArrangementLoaded { sheets = sheets, documents = documents })
                (Decode.field "sheets" (Decode.list layoutSheetDecoder))
                (Decode.oneOf [ Decode.field "documents" (Decode.nullable tabDocumentsDecoder), Decode.succeed Nothing ])
        "layout.saved" ->
            Decode.map3
                (\pack name path -> LayoutSaved { pack = pack, name = name, path = path })
                (Decode.field "pack" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "path" Decode.string)
        "question.looked" ->
            Decode.map2
                (\question commands -> QuestionLooked { question = question, commands = commands })
                (Decode.field "question" (Decode.map QuestionId Decode.string))
                (Decode.field "commands" (Decode.list liveCommandDecoder))
        "presence.listed" ->
            Decode.map
                (\people -> PresenceListed { people = people })
                (Decode.field "people" (Decode.list presencePersonDecoder))
        "queue.listed" ->
            Decode.map2
                (\session queued -> QueueListed { session = session, queued = queued })
                (Decode.field "session" sessionRefDecoder)
                (Decode.field "queued" (Decode.list queuedChatMessageDecoder))
        "spend.listed" ->
            Decode.map2
                (\conversation spent -> SpendListed { conversation = conversation, spent = spent })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "spent" (Decode.list spendLineDecoder))
        "plan.listed" ->
            Decode.map3
                (\conversation tasks nextLease -> PlanListed { conversation = conversation, tasks = tasks, nextLease = nextLease })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "tasks" (Decode.list roomTaskDecoder))
                (Decode.field "next_lease" Decode.int)
        "plan.changed" ->
            Decode.map3
                (\conversation task lease -> PlanChanged { conversation = conversation, task = task, lease = lease })
                (Decode.field "conversation" (Decode.map ConversationId Decode.string))
                (Decode.field "task" Decode.int)
                (Decode.oneOf [ Decode.field "lease" (Decode.nullable Decode.int), Decode.succeed Nothing ])
        "browser.frame" ->
            (Decode.succeed
                (\project seq image width height url title driver pointers marks pins console network -> BrowserFrame { project = project, seq = seq, image = image, width = width, height = height, url = url, title = title, driver = driver, pointers = pointers, marks = marks, pins = pins, console = console, network = network })
                |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "project" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                |> Decode.map2 (|>) (Decode.field "seq" Decode.int)
                |> Decode.map2 (|>) (Decode.oneOf [ Decode.field "image" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                |> Decode.map2 (|>) (Decode.field "width" Decode.int)
                |> Decode.map2 (|>) (Decode.field "height" Decode.int)
                |> Decode.map2 (|>) (Decode.field "url" Decode.string)
                |> Decode.map2 (|>) (Decode.field "title" Decode.string)
                |> Decode.map2 (|>) (Decode.field "driver" browserDriverDecoder)
                |> Decode.map2 (|>) (Decode.field "pointers" (Decode.list browserPointerDecoder))
                |> Decode.map2 (|>) (Decode.field "marks" (Decode.list browserMarkDecoder))
                |> Decode.map2 (|>) (Decode.field "pins" Decode.int)
                |> Decode.map2 (|>) (Decode.field "console" Decode.int)
                |> Decode.map2 (|>) (Decode.field "network" Decode.int)
            )
        "browser.hit" ->
            Decode.map
                (\outline -> BrowserHit { outline = outline })
                (Decode.oneOf [ Decode.field "outline" (Decode.nullable browserOutlineDecoder), Decode.succeed Nothing ])
        "browser.copied" ->
            Decode.map
                (\text -> BrowserCopied { text = text })
                (Decode.field "text" Decode.string)
        "browser.picked" ->
            Decode.map
                (\pick -> BrowserPicked { pick = pick })
                (Decode.field "pick" pagePickDecoder)
        "browser.pinned_all" ->
            Decode.map2
                (\project pins -> BrowserPinnedAll { project = project, pins = pins })
                (Decode.oneOf [ Decode.field "project" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.field "pins" (Decode.list pagePinnedDecoder))
        "browser.logged" ->
            Decode.map3
                (\console network sites -> BrowserLogged { console = console, network = network, sites = sites })
                (Decode.field "console" (Decode.list browserLineDecoder))
                (Decode.field "network" (Decode.list browserRequestDecoder))
                (Decode.field "sites" (Decode.list browserSiteDecoder))
        _ ->
            Decode.fail ("unknown reply " ++ messageKind)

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
        DiffReject payload ->
            Encode.object
                [ ( "kind", Encode.string "diff.reject" )
                , ( "payload", Encode.object [ ( "diff", Encode.string (diffIdToString payload.diff) ) ] )
                ]
        DiffFileRule payload ->
            Encode.object
                [ ( "kind", Encode.string "diff.file_rule" )
                , ( "payload", Encode.object [ ( "diff", Encode.string (diffIdToString payload.diff) ), ( "file", Encode.string payload.file ), ( "ruling", (encodeFileRuling payload.ruling) ) ] )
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
                , ( "payload", Encode.object [ ( "widget", Encode.string (widgetIdToString payload.widget) ), ( "version", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.int present) payload.version)) ), ( "path", payload.path ), ( "text", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string present) payload.text)) ) ] )
                ]
        WidgetPointer payload ->
            Encode.object
                [ ( "kind", Encode.string "widget.pointer" )
                , ( "payload", Encode.object [ ( "widget", Encode.string (widgetIdToString payload.widget) ), ( "version", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.int present) payload.version)) ), ( "path", payload.path ), ( "pointer", (encodePointer payload.pointer) ) ] )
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
        WidgetUndo payload ->
            Encode.object
                [ ( "kind", Encode.string "widget.undo" )
                , ( "payload", Encode.object [ ( "question", Encode.string (questionIdToString payload.question) ), ( "widget", Encode.string (widgetIdToString payload.widget) ) ] )
                ]
        CommentOnFile payload ->
            Encode.object
                [ ( "kind", Encode.string "comment.on_file" )
                , ( "payload", Encode.object [ ( "room", Encode.string payload.room ), ( "anchor", Encode.string payload.anchor ), ( "head", Encode.string payload.head ), ( "quote", Encode.string payload.quote ), ( "text", Encode.string payload.text ) ] )
                ]
        CommentOnWidget payload ->
            Encode.object
                [ ( "kind", Encode.string "comment.on_widget" )
                , ( "payload", Encode.object [ ( "widget", Encode.string (widgetIdToString payload.widget) ), ( "text", Encode.string payload.text ) ] )
                ]
        CommentOnNode payload ->
            Encode.object
                [ ( "kind", Encode.string "comment.on_node" )
                , ( "payload", Encode.object [ ( "node", Encode.string payload.node ), ( "text", Encode.string payload.text ) ] )
                ]
        CommentReply payload ->
            Encode.object
                [ ( "kind", Encode.string "comment.reply" )
                , ( "payload", Encode.object [ ( "thread", Encode.string (commentIdToString payload.thread) ), ( "text", Encode.string payload.text ) ] )
                ]
        ThreadResolve payload ->
            Encode.object
                [ ( "kind", Encode.string "thread.resolve" )
                , ( "payload", Encode.object [ ( "thread", Encode.string (commentIdToString payload.thread) ) ] )
                ]
        PersonInvite payload ->
            Encode.object
                [ ( "kind", Encode.string "person.invite" )
                , ( "payload", Encode.object [ ( "name", Encode.string payload.name ), ( "role", (Maybe.withDefault Encode.null (Maybe.map (\present -> (encodeTeamRole present)) payload.role)) ), ( "hours", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.int present) payload.hours)) ), ( "scope", (Maybe.withDefault Encode.null (Maybe.map (\present -> (encodeInviteScope present)) payload.scope)) ), ( "audience", (Maybe.withDefault Encode.null (Maybe.map (\present -> (encodeInviteAudience present)) payload.audience)) ) ] )
                ]
        InviteRevoke payload ->
            Encode.object
                [ ( "kind", Encode.string "invite.revoke" )
                , ( "payload", Encode.object [ ( "invite", Encode.string payload.invite ) ] )
                ]
        RoomAgentsRule payload ->
            Encode.object
                [ ( "kind", Encode.string "room.agents_rule" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ), ( "agents", (encodeRoomAgents payload.agents) ) ] )
                ]
        RoomAgentPause payload ->
            Encode.object
                [ ( "kind", Encode.string "room.agent_pause" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ), ( "agent", Encode.string payload.agent ), ( "state", (encodeBroughtState payload.state) ) ] )
                ]
        RoomAgentRemove payload ->
            Encode.object
                [ ( "kind", Encode.string "room.agent_remove" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ), ( "agent", Encode.string payload.agent ) ] )
                ]
        RoomBring payload ->
            Encode.object
                [ ( "kind", Encode.string "room.bring" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ), ( "runtime", (encodeBroughtRuntime payload.runtime) ), ( "terms", (encodeBroughtTerms payload.terms) ) ] )
                ]
        RoomOffers payload ->
            Encode.object
                [ ( "kind", Encode.string "room.offers" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ) ] )
                ]
        RoomOwnerAnswer payload ->
            Encode.object
                [ ( "kind", Encode.string "room.owner_answer" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ), ( "agent", Encode.string payload.agent ), ( "ask", Encode.int payload.ask ), ( "answer", (encodeOwnerAnswer payload.answer) ) ] )
                ]
        GithubConnect payload ->
            Encode.object
                [ ( "kind", Encode.string "github.connect" )
                , ( "payload", Encode.object [ ( "token", Encode.string payload.token ) ] )
                ]
        IntegrationSecret payload ->
            Encode.object
                [ ( "kind", Encode.string "integration.secret" )
                , ( "payload", Encode.object [ ( "integration", Encode.string payload.integration ), ( "variable", Encode.string payload.variable ), ( "value", Encode.string payload.value ) ] )
                ]
        IntegrationUse payload ->
            Encode.object
                [ ( "kind", Encode.string "integration.use" )
                , ( "payload", Encode.object [ ( "integration", Encode.string payload.integration ), ( "use", (encodeIntegrationSide payload.use) ) ] )
                ]
        WidgetDrop payload ->
            Encode.object
                [ ( "kind", Encode.string "widget.drop" )
                , ( "payload", Encode.object [ ( "widget", Encode.string (widgetIdToString payload.widget) ) ] )
                ]
        WidgetRestore payload ->
            Encode.object
                [ ( "kind", Encode.string "widget.restore" )
                , ( "payload", Encode.object [ ( "widget", Encode.string (widgetIdToString payload.widget) ) ] )
                ]
        DevicePair payload ->
            Encode.object
                [ ( "kind", Encode.string "device.pair" )
                , ( "payload", Encode.object [ ( "replaces", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string present) payload.replaces)) ) ] )
                ]
        DeviceRevoke payload ->
            Encode.object
                [ ( "kind", Encode.string "device.revoke" )
                , ( "payload", Encode.object [ ( "device", Encode.string (deviceIdToString payload.device) ) ] )
                ]
        DeviceAsks payload ->
            Encode.object
                [ ( "kind", Encode.string "device.asks" )
                , ( "payload", Encode.object [  ] )
                ]
        DeviceDecline payload ->
            Encode.object
                [ ( "kind", Encode.string "device.decline" )
                , ( "payload", Encode.object [ ( "pairing", Encode.string payload.pairing ) ] )
                ]
        WifiSet payload ->
            Encode.object
                [ ( "kind", Encode.string "wifi.set" )
                , ( "payload", Encode.object [ ( "switch", (encodeWifiSwitch payload.switch) ) ] )
                ]
        PushSubscribe payload ->
            Encode.object
                [ ( "kind", Encode.string "push.subscribe" )
                , ( "payload", Encode.object [ ( "subscription", payload.subscription ) ] )
                ]
        PushUnsubscribe payload ->
            Encode.object
                [ ( "kind", Encode.string "push.unsubscribe" )
                , ( "payload", Encode.object [ ( "endpoint", Encode.string payload.endpoint ) ] )
                ]
        PushTest payload ->
            Encode.object
                [ ( "kind", Encode.string "push.test" )
                , ( "payload", Encode.object [ ( "device", Encode.string (deviceIdToString payload.device) ) ] )
                ]
        CloudSignIn payload ->
            Encode.object
                [ ( "kind", Encode.string "cloud.sign_in" )
                , ( "payload", Encode.object [ ( "way", (encodeCloudWay payload.way) ) ] )
                ]
        CloudSignInStop payload ->
            Encode.object
                [ ( "kind", Encode.string "cloud.sign_in_stop" )
                , ( "payload", Encode.object [  ] )
                ]
        CloudSignInReopen payload ->
            Encode.object
                [ ( "kind", Encode.string "cloud.sign_in_reopen" )
                , ( "payload", Encode.object [  ] )
                ]
        CloudSignOut payload ->
            Encode.object
                [ ( "kind", Encode.string "cloud.sign_out" )
                , ( "payload", Encode.object [  ] )
                ]
        CloudRevoke payload ->
            Encode.object
                [ ( "kind", Encode.string "cloud.revoke" )
                , ( "payload", Encode.object [ ( "device", Encode.string payload.device ) ] )
                ]
        CloudCompany payload ->
            Encode.object
                [ ( "kind", Encode.string "cloud.company" )
                , ( "payload", Encode.object [ ( "act", (encodeCompanyAct payload.act) ) ] )
                ]
        SourceWatch payload ->
            Encode.object
                [ ( "kind", Encode.string "source.watch" )
                , ( "payload", Encode.object [ ( "sources", (Encode.list (\item -> Encode.string item) payload.sources) ) ] )
                ]
        AutoView payload ->
            Encode.object
                [ ( "kind", Encode.string "auto.view" )
                , ( "payload", Encode.object [ ( "call", Encode.string payload.call ), ( "value", payload.value ) ] )
                ]
        GoalStop payload ->
            Encode.object
                [ ( "kind", Encode.string "goal.stop" )
                , ( "payload", Encode.object [ ( "goal", Encode.string (goalIdToString payload.goal) ) ] )
                ]
        QuestionStop payload ->
            Encode.object
                [ ( "kind", Encode.string "question.stop" )
                , ( "payload", Encode.object [ ( "question", Encode.string (questionIdToString payload.question) ), ( "keep", (Maybe.withDefault Encode.null (Maybe.map (\present -> (encodeWidgetRevision present)) payload.keep)) ) ] )
                ]
        QuestionLook payload ->
            Encode.object
                [ ( "kind", Encode.string "question.look" )
                , ( "payload", Encode.object [ ( "question", Encode.string (questionIdToString payload.question) ) ] )
                ]
        QuestionSkip payload ->
            Encode.object
                [ ( "kind", Encode.string "question.skip" )
                , ( "payload", Encode.object [ ( "question", Encode.string (questionIdToString payload.question) ), ( "command", Encode.string payload.command ) ] )
                ]
        ChatAction payload ->
            Encode.object
                [ ( "kind", Encode.string "chat.action" )
                , ( "payload", Encode.object [ ( "action", (encodeProviderAction payload.action) ) ] )
                ]
        GoalContinue payload ->
            Encode.object
                [ ( "kind", Encode.string "goal.continue" )
                , ( "payload", Encode.object [ ( "goal", Encode.string (goalIdToString payload.goal) ), ( "budget", Encode.int payload.budget ) ] )
                ]
        AgentStop payload ->
            Encode.object
                [ ( "kind", Encode.string "agent.stop" )
                , ( "payload", Encode.object [ ( "agent", Encode.string (agentIdToString payload.agent) ) ] )
                ]
        AgentRetry payload ->
            Encode.object
                [ ( "kind", Encode.string "agent.retry" )
                , ( "payload", Encode.object [ ( "agent", Encode.string (agentIdToString payload.agent) ) ] )
                ]
        ConsentAnswer payload ->
            Encode.object
                [ ( "kind", Encode.string "consent.answer" )
                , ( "payload", Encode.object [ ( "consent", Encode.string (consentIdToString payload.consent) ), ( "grant", Encode.string payload.grant ) ] )
                ]
        ConsentRevoke payload ->
            Encode.object
                [ ( "kind", Encode.string "consent.revoke" )
                , ( "payload", Encode.object [ ( "consent", Encode.string (consentIdToString payload.consent) ) ] )
                ]
        MergeResolve payload ->
            Encode.object
                [ ( "kind", Encode.string "merge.resolve" )
                , ( "payload", Encode.object [ ( "diff", Encode.string (diffIdToString payload.diff) ), ( "side", Encode.string payload.side ) ] )
                ]
        EditorFocused payload ->
            Encode.object
                [ ( "kind", Encode.string "editor.focused" )
                , ( "payload", Encode.object [ ( "path", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string present) payload.path)) ) ] )
                ]
        RefFocused payload ->
            Encode.object
                [ ( "kind", Encode.string "ref.focused" )
                , ( "payload", Encode.object [ ( "ref", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string present) payload.ref)) ) ] )
                ]
        ConversationAsk payload ->
            Encode.object
                [ ( "kind", Encode.string "conversation.ask" )
                , ( "payload", Encode.object [ ( "question", Encode.string payload.question ), ( "context", payload.context ) ] )
                ]
        ConversationReply payload ->
            Encode.object
                [ ( "kind", Encode.string "conversation.reply" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ), ( "text", Encode.string payload.text ), ( "context", payload.context ) ] )
                ]
        ConversationFork payload ->
            Encode.object
                [ ( "kind", Encode.string "conversation.fork" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ), ( "turn", Encode.string payload.turn ) ] )
                ]
        ChatSay payload ->
            Encode.object
                [ ( "kind", Encode.string "chat.say" )
                , ( "payload", Encode.object [ ( "text", Encode.string payload.text ), ( "session", (Maybe.withDefault Encode.null (Maybe.map (\present -> (encodeSessionRef present)) payload.session)) ), ( "delivery", (Maybe.withDefault Encode.null (Maybe.map (\present -> (encodeChatDelivery present)) payload.delivery)) ), ( "attachments", (Maybe.withDefault Encode.null (Maybe.map (\present -> (Encode.list (\item -> (encodeChatUpload item)) present)) payload.attachments)) ), ( "addressed", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string present) payload.addressed)) ), ( "groom_with", (Maybe.withDefault Encode.null (Maybe.map (\present -> (encodeConfiguredModel present)) payload.groomWith)) ) ] )
                ]
        GroomStep payload ->
            Encode.object
                [ ( "kind", Encode.string "groom.step" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ), ( "groom", Encode.string (groomIdToString payload.groom) ), ( "step", (encodeGroomStep payload.step) ) ] )
                ]
        ChatStart payload ->
            Encode.object
                [ ( "kind", Encode.string "chat.start" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ), ( "text", Encode.string payload.text ) ] )
                ]
        ChatNew payload ->
            Encode.object
                [ ( "kind", Encode.string "chat.new" )
                , ( "payload", Encode.object [ ( "text", Encode.string payload.text ), ( "place", (encodeNewChatPlace payload.place) ), ( "attachments", (Maybe.withDefault Encode.null (Maybe.map (\present -> (Encode.list (\item -> (encodeChatUpload item)) present)) payload.attachments)) ), ( "waiting", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string present) payload.waiting)) ), ( "groom_with", (Maybe.withDefault Encode.null (Maybe.map (\present -> (encodeConfiguredModel present)) payload.groomWith)) ) ] )
                ]
        ChatPlace payload ->
            Encode.object
                [ ( "kind", Encode.string "chat.place" )
                , ( "payload", Encode.object [ ( "session", (encodeSessionRef payload.session) ), ( "change", (encodePlaceChange payload.change) ) ] )
                ]
        ChatEditsChoose payload ->
            Encode.object
                [ ( "kind", Encode.string "chat.edits_choose" )
                , ( "payload", Encode.object [ ( "session", (encodeSessionRef payload.session) ), ( "choice", (encodeEditsChoice payload.choice) ) ] )
                ]
        ReviewRemark payload ->
            Encode.object
                [ ( "kind", Encode.string "review.remark" )
                , ( "payload", Encode.object [ ( "session", (encodeSessionRef payload.session) ), ( "remark", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string (remarkIdToString present)) payload.remark)) ), ( "path", Encode.string payload.path ), ( "line", (encodePullLine payload.line) ), ( "text", Encode.string payload.text ) ] )
                ]
        ReviewDrop payload ->
            Encode.object
                [ ( "kind", Encode.string "review.drop" )
                , ( "payload", Encode.object [ ( "session", (encodeSessionRef payload.session) ), ( "remark", Encode.string (remarkIdToString payload.remark) ) ] )
                ]
        ReviewSend payload ->
            Encode.object
                [ ( "kind", Encode.string "review.send" )
                , ( "payload", Encode.object [ ( "session", (encodeSessionRef payload.session) ), ( "answer", (encodeReviewAnswer payload.answer) ), ( "words", Encode.string payload.words ) ] )
                ]
        ChatRelay payload ->
            Encode.object
                [ ( "kind", Encode.string "chat.relay" )
                , ( "payload", Encode.object [ ( "project", Encode.string payload.project ), ( "command", payload.command ) ] )
                ]
        ChatPresent payload ->
            Encode.object
                [ ( "kind", Encode.string "chat.present" )
                , ( "payload", Encode.object [ ( "session", (Maybe.withDefault Encode.null (Maybe.map (\present -> (encodeSessionRef present)) payload.session)) ) ] )
                ]
        PersonActive payload ->
            Encode.object
                [ ( "kind", Encode.string "person.active" )
                , ( "payload", Encode.object [  ] )
                ]
        BarPlace payload ->
            Encode.object
                [ ( "kind", Encode.string "bar.place" )
                , ( "payload", Encode.object [ ( "app", Encode.string payload.app ), ( "standing", (encodeBarStanding payload.standing) ) ] )
                ]
        ChatAccessRemove payload ->
            Encode.object
                [ ( "kind", Encode.string "chat.access_remove" )
                , ( "payload", Encode.object [ ( "app", Encode.string payload.app ) ] )
                ]
        ChatOpener payload ->
            Encode.object
                [ ( "kind", Encode.string "chat.opener" )
                , ( "payload", Encode.object [ ( "subject", (encodeSubjectKind payload.subject) ), ( "widget", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string (widgetIdToString present)) payload.widget)) ) ] )
                ]
        ChatOpen payload ->
            Encode.object
                [ ( "kind", Encode.string "chat.open" )
                , ( "payload", Encode.object [ ( "widget", Encode.string (widgetIdToString payload.widget) ), ( "subject", (encodeChatSubject payload.subject) ) ] )
                ]
        DictationPrepare payload ->
            Encode.object
                [ ( "kind", Encode.string "dictation.prepare" )
                , ( "payload", Encode.object [  ] )
                ]
        DictationConfigure payload ->
            Encode.object
                [ ( "kind", Encode.string "dictation.configure" )
                , ( "payload", Encode.object [ ( "base_url", Encode.string payload.baseUrl ), ( "model", Encode.string payload.model ), ( "key", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string present) payload.key)) ) ] )
                ]
        DictationAudio payload ->
            Encode.object
                [ ( "kind", Encode.string "dictation.audio" )
                , ( "payload", Encode.object [ ( "take", Encode.string payload.take ), ( "step", (encodeDictationStep payload.step) ) ] )
                ]
        WorktreeRetire payload ->
            Encode.object
                [ ( "kind", Encode.string "worktree.retire" )
                , ( "payload", Encode.object [ ( "path", Encode.string payload.path ), ( "work", (encodeWorktreeWork payload.work) ) ] )
                ]
        ModelSettings payload ->
            Encode.object
                [ ( "kind", Encode.string "model.settings" )
                , ( "payload", Encode.object [ ( "session", (Maybe.withDefault Encode.null (Maybe.map (\present -> (encodeSessionRef present)) payload.session)) ) ] )
                ]
        ModelConfigure payload ->
            Encode.object
                [ ( "kind", Encode.string "model.configure" )
                , ( "payload", Encode.object [ ( "choice", (encodeConfiguredModel payload.choice) ), ( "key", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string present) payload.key)) ) ] )
                ]
        ChatModel payload ->
            Encode.object
                [ ( "kind", Encode.string "chat.model" )
                , ( "payload", Encode.object [ ( "session", (encodeSessionRef payload.session) ), ( "choice", (Maybe.withDefault Encode.null (Maybe.map (\present -> (encodeConfiguredModel present)) payload.choice)) ) ] )
                ]
        DisplayAttach payload ->
            Encode.object
                [ ( "kind", Encode.string "display.attach" )
                , ( "payload", Encode.object [ ( "surfaces", (Encode.list (\item -> (encodeHeld item)) payload.surfaces) ) ] )
                ]
        DisplayAcks payload ->
            Encode.object
                [ ( "kind", Encode.string "display.acks" )
                , ( "payload", Encode.object [ ( "acks", (Encode.list (\item -> (encodePainted item)) payload.acks) ) ] )
                ]
        SurfaceVisibility payload ->
            Encode.object
                [ ( "kind", Encode.string "surface.visibility" )
                , ( "payload", Encode.object [ ( "surface", Encode.string (widgetIdToString payload.surface) ), ( "visibility", (encodeVisibility payload.visibility) ) ] )
                ]
        ConversationSet payload ->
            Encode.object
                [ ( "kind", Encode.string "conversation.set" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ), ( "setting", (encodeConversationSetting payload.setting) ) ] )
                ]
        LayoutAttach payload ->
            Encode.object
                [ ( "kind", Encode.string "layout.attach" )
                , ( "payload", Encode.object [ ( "device", Encode.string payload.device ), ( "form", (encodeDeviceForm payload.form) ) ] )
                ]
        LayoutCommit payload ->
            Encode.object
                [ ( "kind", Encode.string "layout.commit" )
                , ( "payload", Encode.object [ ( "device", Encode.string payload.device ), ( "form", (encodeDeviceForm payload.form) ), ( "layout", Encode.string payload.layout ), ( "changes", (Encode.list (\item -> (encodeLayoutChange item)) payload.changes) ) ] )
                ]
        LayoutSave payload ->
            Encode.object
                [ ( "kind", Encode.string "layout.save" )
                , ( "payload", Encode.object [ ( "pack", Encode.string payload.pack ), ( "name", Encode.string payload.name ), ( "frame", payload.frame ) ] )
                ]
        LayerAccept payload ->
            Encode.object
                [ ( "kind", Encode.string "layer.accept" )
                , ( "payload", Encode.object [ ( "proposal", Encode.string (proposalIdToString payload.proposal) ) ] )
                ]
        LayerDecline payload ->
            Encode.object
                [ ( "kind", Encode.string "layer.decline" )
                , ( "payload", Encode.object [ ( "proposal", Encode.string (proposalIdToString payload.proposal) ) ] )
                ]
        PullRule payload ->
            Encode.object
                [ ( "kind", Encode.string "pull.rule" )
                , ( "payload", Encode.object [ ( "pull", Encode.string (pullIdToString payload.pull) ), ( "ruling", (encodePullRuling payload.ruling) ) ] )
                ]
        AccessAnswer payload ->
            Encode.object
                [ ( "kind", Encode.string "access.answer" )
                , ( "payload", Encode.object [ ( "access", Encode.string (accessIdToString payload.access) ), ( "answer", (encodeAccessAnswer payload.answer) ), ( "note", Encode.string payload.note ) ] )
                ]
        TrustGrant payload ->
            Encode.object
                [ ( "kind", Encode.string "trust.grant" )
                , ( "payload", Encode.object [ ( "runs", (Encode.list (\item -> Encode.string item) payload.runs) ) ] )
                ]
        TrustReview payload ->
            Encode.object
                [ ( "kind", Encode.string "trust.review" )
                , ( "payload", Encode.object [ ( "session", (Maybe.withDefault Encode.null (Maybe.map (\present -> (encodeSessionRef present)) payload.session)) ) ] )
                ]
        RunAnswer payload ->
            Encode.object
                [ ( "kind", Encode.string "run.answer" )
                , ( "payload", Encode.object [ ( "ask", Encode.string (decisionIdToString payload.ask) ), ( "answer", (encodeRunReply payload.answer) ) ] )
                ]
        CapabilityAnswer payload ->
            Encode.object
                [ ( "kind", Encode.string "capability.answer" )
                , ( "payload", Encode.object [ ( "ask", Encode.string (decisionIdToString payload.ask) ), ( "answer", (encodeCapabilityReply payload.answer) ) ] )
                ]
        EvidenceExport payload ->
            Encode.object
                [ ( "kind", Encode.string "evidence.export" )
                , ( "payload", Encode.object [ ( "scope", (encodeEvidenceScope payload.scope) ) ] )
                ]
        PresenceRead payload ->
            Encode.object
                [ ( "kind", Encode.string "presence.read" )
                , ( "payload", Encode.object [  ] )
                ]
        PresenceTyping payload ->
            Encode.object
                [ ( "kind", Encode.string "presence.typing" )
                , ( "payload", Encode.object [ ( "state", (encodeTypingState payload.state) ) ] )
                ]
        QueueList payload ->
            Encode.object
                [ ( "kind", Encode.string "queue.list" )
                , ( "payload", Encode.object [ ( "session", (encodeSessionRef payload.session) ) ] )
                ]
        QueueRaise payload ->
            Encode.object
                [ ( "kind", Encode.string "queue.raise" )
                , ( "payload", Encode.object [ ( "session", (encodeSessionRef payload.session) ), ( "number", Encode.int payload.number ) ] )
                ]
        QueueSend payload ->
            Encode.object
                [ ( "kind", Encode.string "queue.send" )
                , ( "payload", Encode.object [ ( "session", (encodeSessionRef payload.session) ), ( "number", Encode.int payload.number ) ] )
                ]
        QueueRemove payload ->
            Encode.object
                [ ( "kind", Encode.string "queue.remove" )
                , ( "payload", Encode.object [ ( "session", (encodeSessionRef payload.session) ), ( "number", Encode.int payload.number ) ] )
                ]
        SpendRead payload ->
            Encode.object
                [ ( "kind", Encode.string "spend.read" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ) ] )
                ]
        PlanRead payload ->
            Encode.object
                [ ( "kind", Encode.string "plan.read" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ) ] )
                ]
        PlanWrite payload ->
            Encode.object
                [ ( "kind", Encode.string "plan.write" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ), ( "title", Encode.string payload.title ) ] )
                ]
        PlanRetitle payload ->
            Encode.object
                [ ( "kind", Encode.string "plan.retitle" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ), ( "task", Encode.int payload.task ), ( "title", Encode.string payload.title ) ] )
                ]
        PlanGive payload ->
            Encode.object
                [ ( "kind", Encode.string "plan.give" )
                , ( "payload", Encode.object [ ( "conversation", Encode.string (conversationIdToString payload.conversation) ), ( "task", Encode.int payload.task ), ( "agent", Encode.string payload.agent ), ( "lease", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.int present) payload.lease)) ) ] )
                ]
        BrowserLook payload ->
            Encode.object
                [ ( "kind", Encode.string "browser.look" )
                , ( "payload", Encode.object [ ( "after", Encode.int payload.after ) ] )
                ]
        BrowserFit payload ->
            Encode.object
                [ ( "kind", Encode.string "browser.fit" )
                , ( "payload", Encode.object [ ( "width", Encode.int payload.width ), ( "height", Encode.int payload.height ) ] )
                ]
        BrowserOpen payload ->
            Encode.object
                [ ( "kind", Encode.string "browser.open" )
                , ( "payload", Encode.object [ ( "url", Encode.string payload.url ) ] )
                ]
        BrowserInput payload ->
            Encode.object
                [ ( "kind", Encode.string "browser.input" )
                , ( "payload", Encode.object [ ( "input", (encodeBrowserInput payload.input) ) ] )
                ]
        BrowserGo payload ->
            Encode.object
                [ ( "kind", Encode.string "browser.go" )
                , ( "payload", Encode.object [ ( "go", (encodeBrowserGo payload.go) ) ] )
                ]
        BrowserCopy payload ->
            Encode.object
                [ ( "kind", Encode.string "browser.copy" )
                , ( "payload", Encode.object [ ( "take", (encodeBrowserTake payload.take) ) ] )
                ]
        BrowserHandBack payload ->
            Encode.object
                [ ( "kind", Encode.string "browser.hand_back" )
                , ( "payload", Encode.object [  ] )
                ]
        BrowserHover payload ->
            Encode.object
                [ ( "kind", Encode.string "browser.hover" )
                , ( "payload", Encode.object [ ( "x", Encode.float payload.x ), ( "y", Encode.float payload.y ), ( "aim", (encodeBrowserAim payload.aim) ) ] )
                ]
        BrowserPick payload ->
            Encode.object
                [ ( "kind", Encode.string "browser.pick" )
                , ( "payload", Encode.object [ ( "at", (encodeBrowserAt payload.at) ) ] )
                ]
        BrowserPin payload ->
            Encode.object
                [ ( "kind", Encode.string "browser.pin" )
                , ( "payload", Encode.object [ ( "words", Encode.string payload.words ), ( "parts", (Encode.list (\item -> (encodeBrowserPart item)) payload.parts) ), ( "session", (encodeSessionRef payload.session) ), ( "addressed", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string present) payload.addressed)) ) ] )
                ]
        BrowserResolve payload ->
            Encode.object
                [ ( "kind", Encode.string "browser.resolve" )
                , ( "payload", Encode.object [ ( "pin", Encode.int payload.pin ) ] )
                ]
        BrowserLogs payload ->
            Encode.object
                [ ( "kind", Encode.string "browser.logs" )
                , ( "payload", Encode.object [  ] )
                ]
        BrowserPins payload ->
            Encode.object
                [ ( "kind", Encode.string "browser.pins" )
                , ( "payload", Encode.object [  ] )
                ]
        BrowserForget payload ->
            Encode.object
                [ ( "kind", Encode.string "browser.forget" )
                , ( "payload", Encode.object [ ( "origin", (Maybe.withDefault Encode.null (Maybe.map (\present -> Encode.string present) payload.origin)) ) ] )
                ]
