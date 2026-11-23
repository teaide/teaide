module TeamBoard exposing (main)

{-| The team's board, native: its columns and cards are events in the organization's workspace (imported from Jira with every key kept), so a card moved here moves for everyone who pulls it.
-}

import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget
import Work


type alias Card =
    { key : String, title : String, column : String, assignee : Maybe String }


type alias Board =
    { title : String, columns : List String, cards : List Card, origin : Maybe String }


type Model
    = Model (Feed (List Board))


main : Live.Program Model Decode.Value (Widget.Widget Decode.Value)
main =
    Live.program
        { init = ( Model Waiting, Cmd.none )
        , update =
            \value _ ->
                let
                    card =
                        Decode.map4 Card (Decode.field "key" Decode.string) (Decode.field "title" Decode.string) (Decode.field "column" Decode.string) (Decode.field "assignee" (Decode.nullable Decode.string))

                    board =
                        Decode.map4 Board
                            (Decode.field "title" Decode.string)
                            (Decode.field "columns" (Decode.list Decode.string))
                            (Decode.field "cards" (Decode.list card))
                            (Decode.field "origin" (Decode.nullable (Decode.field "url" Decode.string)))
                in
                ( Model (Feed.decode (Decode.field "boards" (Decode.list board)) value), Cmd.none )
        , view = view
        , subscriptions = \_ -> Work.boardsFeed (Encode.object []) identity
        }


view : Model -> Widget.Widget msg
view (Model feed) =
    Widget.screen "Team board"
        (case feed of
            Ready (board :: _) ->
                Widget.page
                    { title = board.title
                    , subtitle = Maybe.withDefault "A native board of the organization's workspace." (Maybe.map (\url -> "Imported from Jira (" ++ url ++ "); every card keeps its key.") board.origin)
                    , actions = []
                    , body =
                        Widget.kanban
                            (List.map
                                (\column ->
                                    { title = column
                                    , cards =
                                        List.map
                                            (\card -> Widget.tile [ Widget.label card.key, Widget.text card.title, Widget.muted (Maybe.withDefault "unassigned" card.assignee) ])
                                            (List.filter (\card -> card.column == column) board.cards)
                                    }
                                )
                                board.columns
                            )
                    }

            Ready [] ->
                Widget.page { title = "Team board", subtitle = "", actions = [], body = Widget.muted "The organization has no board yet: drop a Jira export into its imports/jira/ folder." }

            Refused error ->
                Widget.notification Widget.Error "The boards were not read" (Encode.encode 0 error)

            Garbled report ->
                Widget.notification Widget.Error "The boards were not read" report

            Waiting ->
                Widget.skeleton 4
        )
