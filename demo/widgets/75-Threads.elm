module Threads exposing (main)

import Agents
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget


{-| Whether a thread is published to .teaide/threads/ for git.
-}
type Visibility
    = Private
    | Shared


type Pin
    = Pinned
    | Unpinned


type alias Row =
    { id : String, title : String, updated : String, origin : String, authors : List String, turns : Int, visibility : Visibility, pin : Pin }


{-| What one turn of the opened thread says.
-}
type Said
    = Asked String
    | Answer String
    | NotAnswered


type alias Turn =
    { author : String, time : String, said : Said }


{-| What the overflow menu of a thread does.
-}
type Action
    = Pinning
    | Unpinning
    | Archiving
    | Sharing
    | Unsharing
    | Deleting


type alias Model =
    { query : String, rows : Feed (List Row), opened : Maybe String, turns : Feed (List Turn), told : String }


type Msg
    = Typed String
    | GotRows Decode.Value
    | Open String
    | GotThread Decode.Value
    | Act Action String
    | FollowUp String String
    | Acted (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { query = "", rows = Feed.Waiting, opened = Nothing, turns = Feed.Waiting, told = "" }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Agents.threadsFeed (Encode.object [ ( "query", Encode.string model.query ), ( "limit", Encode.int 20 ) ]) GotRows
                        :: List.map (\id -> Agents.threadFeed (Encode.object [ ( "thread", Encode.string id ) ]) GotThread) (Maybe.withDefault [] (Maybe.map List.singleton model.opened))
                    )
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        thread id =
            Encode.object [ ( "thread", Encode.string id ) ]
    in
    case msg of
        Typed query ->
            ( { model | query = query }, Cmd.none )

        GotRows value ->
            ( { model | rows = Feed.decode (Decode.field "threads" (Decode.list row)) value }, Cmd.none )

        Open id ->
            ( { model | opened = Just id, turns = Feed.Waiting }, Cmd.none )

        GotThread value ->
            ( { model | turns = Feed.decode (Decode.field "turns" (Decode.list turn)) value }, Cmd.none )

        Act action id ->
            ( model
            , Live.attempt Acted
                ((case action of
                    Pinning ->
                        Agents.pin

                    Unpinning ->
                        Agents.unpin

                    Archiving ->
                        Agents.archive

                    Sharing ->
                        Agents.share

                    Unsharing ->
                        Agents.unshare

                    Deleting ->
                        Agents.delete
                 )
                    (thread id)
                )
            )

        FollowUp id text ->
            ( { model | told = "" }, Live.attempt Acted (Agents.reply (Encode.object [ ( "thread", Encode.string id ), ( "text", Encode.string text ) ])) )

        Acted (Ok _) ->
            ( { model | told = "" }, Cmd.none )

        Acted (Err reason) ->
            ( { model | told = reason }, Cmd.none )


author : Decode.Decoder String
author =
    Decode.oneOf [ Decode.field "name" Decode.string, Decode.map (\model -> "Answer · " ++ model) (Decode.field "model" Decode.string) ]


row : Decode.Decoder Row
row =
    Decode.map8 Row
        (Decode.field "id" Decode.string)
        (Decode.field "title" Decode.string)
        (Decode.field "updated" Decode.string)
        (Decode.field "origin" author)
        (Decode.field "authors" (Decode.map (List.filterMap identity) (Decode.list (Decode.maybe (Decode.field "name" Decode.string)))))
        (Decode.field "turns" Decode.int)
        (Decode.field "visibility" (Decode.map (\word -> if word == "shared" then Shared else Private) Decode.string))
        (Decode.field "pin" (Decode.map (\word -> if word == "pinned" then Pinned else Unpinned) Decode.string))


turn : Decode.Decoder Turn
turn =
    Decode.map3 Turn
        (Decode.field "author" author)
        (Decode.field "time" Decode.string)
        (Decode.field "kind" Decode.string
            |> Decode.andThen
                (\kind ->
                    case kind of
                        "said" ->
                            Decode.map Asked (Decode.field "text" Decode.string)

                        "answered" ->
                            Decode.map Answer (Decode.field "text" Decode.string)

                        _ ->
                            Decode.succeed NotAnswered
                )
        )


view : Model -> Widget.Widget Msg
view model =
    let
        when time =
            String.replace "T" " " (String.left 16 time)

        listed rows =
            if List.isEmpty rows then
                Widget.emptyState Widget.NoData "No threads here yet" "Ask about the project in the command line's Ask mode; every question starts a thread." []

            else
                Widget.list ""
                    (List.map
                        (\thread ->
                            Widget.line
                                ([ Widget.link thread.title (Open thread.id)
                                 , Widget.muted (when thread.updated ++ " · " ++ thread.origin ++ " · " ++ String.fromInt thread.turns ++ " turns")
                                 ]
                                    ++ List.map Widget.avatar thread.authors
                                    ++ (case thread.visibility of
                                            Shared ->
                                                [ Widget.tag Widget.Teal "Shared" ]

                                            Private ->
                                                []
                                       )
                                    ++ [ Widget.menu
                                            [ case thread.pin of
                                                Pinned ->
                                                    ( "Unpin", Act Unpinning thread.id )

                                                Unpinned ->
                                                    ( "Pin", Act Pinning thread.id )
                                            , ( "Archive", Act Archiving thread.id )
                                            , case thread.visibility of
                                                Shared ->
                                                    ( "Make private", Act Unsharing thread.id )

                                                Private ->
                                                    ( "Share through git", Act Sharing thread.id )
                                            , ( "Delete", Act Deleting thread.id )
                                            ]
                                       ]
                                )
                        )
                        rows
                    )

        conversation id turns =
            Widget.column
                [ Widget.conversation
                    (List.map
                        (\one ->
                            Widget.Said
                                { author = one.author
                                , at = when one.time
                                , body =
                                    case one.said of
                                        Asked text ->
                                            Widget.text text

                                        Answer text ->
                                            Widget.markdown text

                                        NotAnswered ->
                                            Widget.muted "Not answered."
                                , aside = []
                                }
                        )
                        turns
                    )
                , Widget.field "Follow up and press Enter" (FollowUp id)
                ]
    in
    Widget.panel "Threads"
        ([ Widget.search "Search threads" Typed
         , case model.rows of
            Feed.Waiting ->
                Widget.skeleton 4

            Feed.Ready rows ->
                listed rows

            Feed.Refused error ->
                Widget.notification Widget.Error "The threads could not be read" (Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "The threads could not be read" report
         ]
            ++ (case ( model.opened, model.turns ) of
                    ( Just id, Feed.Ready turns ) ->
                        [ conversation id turns ]

                    ( Just _, Feed.Waiting ) ->
                        [ Widget.skeleton 3 ]

                    ( Just _, Feed.Refused error ) ->
                        [ Widget.notification Widget.Error "The thread could not be read" (Encode.encode 0 error) ]

                    ( Just _, Feed.Garbled report ) ->
                        [ Widget.notification Widget.Error "The thread could not be read" report ]

                    ( Nothing, _ ) ->
                        []
               )
            ++ (if model.told == "" then
                    []

                else
                    [ Widget.notification Widget.Error "The thread was not changed" model.told ]
               )
        )
