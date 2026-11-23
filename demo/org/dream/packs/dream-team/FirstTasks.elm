module FirstTasks exposing (main)

{-| Good first issues of the organization's native tracker (imported from Jira, keys and links kept): each with its status and links, its description and comments once picked, and Start, which makes it a goal with the issue as its text.
-}

import Action exposing (Action(..), Ref(..))
import Agents
import Bus
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget
import Work


type alias Row =
    { id : String, key : String, title : String, status : String, category : String, assignee : Maybe String, links : Int }


{-| A linked issue as the tracker names it, and how it relates.
-}
type alias Linked =
    { relation : String, key : String, title : Maybe String }


type alias Comment =
    { author : String, text : String }


type alias Issue =
    { key : String, title : String, body : String, url : String, linked : List Linked, thread : List Comment }


{-| What became of Start.
-}
type Handover
    = Idle
    | Handing String
    | Started String String
    | Declined String String


type Model
    = Model { rows : Feed (List Row), picked : Maybe String, issue : Feed Issue, handover : Handover }


type Msg
    = GotRows Decode.Value
    | Pick String
    | GotIssue (Result String Decode.Value)
    | Start Issue
    | Handed String (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { rows = Waiting, picked = Nothing, issue = Waiting, handover = Idle }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Work.issuesFeed (Encode.object [ ( "label", Encode.string "good-first-issue" ) ]) GotRows
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotRows value ->
            let
                row =
                    Decode.map7 Row
                        (Decode.field "id" Decode.string)
                        (Decode.field "key" Decode.string)
                        (Decode.field "title" Decode.string)
                        (Decode.field "status" Decode.string)
                        (Decode.field "category" Decode.string)
                        (Decode.field "assignee" (Decode.nullable Decode.string))
                        (Decode.field "links" Decode.int)
            in
            ( Model { model | rows = Feed.decode (Decode.field "issues" (Decode.list row)) value }, Cmd.none )

        Pick id ->
            ( Model { model | picked = Just id, issue = Waiting }, Live.attempt GotIssue (Work.issue (Encode.object [ ( "id", Encode.string id ) ])) )

        GotIssue (Ok value) ->
            let
                linked =
                    Decode.map3 Linked (Decode.field "relation" Decode.string) (Decode.field "key" Decode.string) (Decode.field "title" (Decode.nullable Decode.string))

                comment =
                    Decode.map2 Comment (Decode.field "author" Decode.string) (Decode.field "text" Decode.string)

                issue =
                    Decode.map6 Issue
                        (Decode.field "key" Decode.string)
                        (Decode.field "title" Decode.string)
                        (Decode.field "body" Decode.string)
                        (Decode.field "url" Decode.string)
                        (Decode.field "linked" (Decode.list linked))
                        (Decode.field "thread" (Decode.list comment))
            in
            ( Model { model | issue = Feed.decode issue value }, Cmd.none )

        GotIssue (Err why) ->
            ( Model { model | issue = Refused (Encode.string why) }, Cmd.none )

        Start issue ->
            let
                goal =
                    issue.key ++ ": " ++ issue.title ++ "\n\n" ++ issue.body
            in
            ( Model { model | handover = Handing issue.key }, Live.attempt (Handed issue.key) (Agents.startGoal (Encode.object [ ( "text", Encode.string goal ) ])) )

        Handed key (Ok value) ->
            ( Model { model | handover = Started key (Result.withDefault "" (Decode.decodeValue (Decode.field "goal" Decode.string) value)) }, Cmd.none )

        Handed key (Err why) ->
            ( Model { model | handover = Declined key why }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        failed title feed =
            case feed of
                Refused error ->
                    Widget.notification Widget.Error title (Result.withDefault (Encode.encode 0 error) (Decode.decodeValue Decode.string error))

                Garbled report ->
                    Widget.notification Widget.Error title report

                Waiting ->
                    Widget.skeleton 3

                Ready _ ->
                    Widget.none

        state category =
            case category of
                "done" ->
                    Bus.Done

                "in_progress" ->
                    Bus.Running

                _ ->
                    Bus.Queued

        rows =
            case model.rows of
                Ready [] ->
                    Widget.muted "No issue is labelled good-first-issue."

                Ready found ->
                    Widget.column
                        (List.map
                            (\row ->
                                Widget.row
                                    { icon =
                                        Just
                                            (case state row.category of
                                                Bus.Done ->
                                                    Widget.SuccessIcon

                                                Bus.Running ->
                                                    Widget.RunningIcon

                                                _ ->
                                                    Widget.NotRunIcon
                                            )
                                    , title = row.key ++ " " ++ row.title
                                    , detail = row.status ++ Maybe.withDefault "" (Maybe.map (\who -> " · " ++ who) row.assignee)
                                    , meta =
                                        if row.links > 0 then
                                            String.fromInt row.links ++ " links"

                                        else
                                            ""
                                    , pick =
                                        if model.picked == Just row.id then
                                            Widget.Picked

                                        else
                                            Widget.Unpicked
                                    , run = Just (Tell (Pick row.id))
                                    }
                            )
                            found
                        )

                other ->
                    failed "The issues were not read" other

        detail =
            case ( model.picked, model.issue ) of
                ( Nothing, _ ) ->
                    Widget.muted "Pick an issue to read it and start it as a goal."

                ( Just _, Ready issue ) ->
                    Widget.column
                        ([ Widget.label issue.key
                         , Widget.heading issue.title
                         , Widget.markdown issue.body
                         ]
                            ++ (if List.isEmpty issue.linked then
                                    []

                                else
                                    [ Widget.label "Links"
                                    , Widget.column (List.map (\link -> Widget.text (link.relation ++ " " ++ link.key ++ Maybe.withDefault "" (Maybe.map (\title -> " " ++ title) link.title))) issue.linked)
                                    ]
                               )
                            ++ List.map (\comment -> Widget.callout Widget.Info comment.author [ Widget.markdown comment.text ]) issue.thread
                            ++ [ case model.handover of
                                    Handing key ->
                                        Widget.loading Widget.Active ("Starting " ++ key)

                                    Started key goal ->
                                        Widget.column [ Widget.status Bus.Running (key ++ " is goal " ++ goal), Widget.act (Show "agent") "Follow it in the agent pane" ]

                                    Declined key why ->
                                        Widget.notification Widget.Warning (key ++ " did not start") why

                                    Idle ->
                                        Widget.button ("Start " ++ issue.key) (Start issue)
                               ]
                        )

                ( Just _, other ) ->
                    failed "The issue was not read" other
    in
    Widget.column
        [ Widget.paneBar [ Widget.iconButton Widget.TableIcon "The team's board" (Open (Hosted "TeamBoard")) ]
        , Widget.label "Good first issues"
        , rows
        , detail
        ]
