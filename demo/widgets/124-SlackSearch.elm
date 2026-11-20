module SlackSearch exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Slack
import Widget


{-| What the search answered: matching messages, or the hosted server's markdown text.
-}
type Answer
    = Structured (List Hit)
    | Prose String


type alias Hit =
    { channel : String, ts : String, thread : Maybe String, author : String, text : String, link : String }


{-| Which search tool a query goes to.
-}
type Scope
    = Everywhere
    | PublicOnly


{-| Nothing asked yet, or a query and its results.
-}
type Search
    = Idle
    | Asked String (Feed.Feed Answer)


type alias Model =
    { scope : Scope, search : Search }


type Msg
    = Ask String
    | Scoped String
    | Got Json.Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { scope = Everywhere, search = Idle }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                case ( model.search, model.scope ) of
                    ( Idle, _ ) ->
                        Sub.none

                    ( Asked query _, Everywhere ) ->
                        Slack.slackSearchPublicAndPrivateFeed (Json.Encode.object [ ( "query", Json.Encode.string query ), ( "sort", Json.Encode.string "timestamp" ) ]) Got

                    ( Asked query _, PublicOnly ) ->
                        Slack.slackSearchPublicFeed (Json.Encode.object [ ( "query", Json.Encode.string query ), ( "sort", Json.Encode.string "timestamp" ) ]) Got
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Ask text ->
            case String.trim text of
                "" ->
                    ( { model | search = Idle }, Cmd.none )

                query ->
                    ( { model | search = Asked query Feed.Waiting }, Cmd.none )

        Scoped label ->
            ( { model
                | scope =
                    if label == "Public channels" then
                        PublicOnly

                    else
                        Everywhere
                , search =
                    case model.search of
                        Asked query _ ->
                            Asked query Feed.Waiting

                        Idle ->
                            Idle
              }
            , Cmd.none
            )

        Got value ->
            case model.search of
                Asked query _ ->
                    ( { model
                        | search =
                            Asked query
                                (Feed.decode
                                    (Json.Decode.oneOf
                                        [ Json.Decode.map Structured
                                            (Json.Decode.field "messages"
                                                (Json.Decode.list
                                                    (Json.Decode.map6 Hit
                                                        (Json.Decode.at [ "channel", "name" ] Json.Decode.string)
                                                        (Json.Decode.field "ts" Json.Decode.string)
                                                        (Json.Decode.maybe (Json.Decode.field "thread_ts" Json.Decode.string))
                                                        (Json.Decode.oneOf [ Json.Decode.field "user_name" Json.Decode.string, Json.Decode.field "user" Json.Decode.string ])
                                                        (Json.Decode.field "text" Json.Decode.string)
                                                        (Json.Decode.oneOf [ Json.Decode.field "permalink" Json.Decode.string, Json.Decode.succeed "" ])
                                                    )
                                                )
                                            )
                                        , Json.Decode.map Prose Json.Decode.string
                                        , Json.Decode.map Prose (Json.Decode.field "results" Json.Decode.string)
                                        ]
                                    )
                                    value
                                )
                      }
                    , Cmd.none
                    )

                Idle ->
                    ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        clock ts =
            let
                seconds =
                    Maybe.withDefault 0 (String.toInt (Maybe.withDefault "" (List.head (String.split "." ts))))
            in
            String.padLeft 2 '0' (String.fromInt (modBy 24 (seconds // 3600))) ++ ":" ++ String.padLeft 2 '0' (String.fromInt (modBy 60 (seconds // 60)))
    in
    Widget.panel "Slack search"
        [ Widget.toolbar
            [ Widget.search "Words, in:#channel, from:@person" Ask
            , Widget.radio "Search in"
                [ "All conversations", "Public channels" ]
                (case model.scope of
                    Everywhere ->
                        "All conversations"

                    PublicOnly ->
                        "Public channels"
                )
                Scoped
            ]
        , case model.search of
            Idle ->
                Widget.emptyState Widget.NoData "Search Slack" "Find messages and thread replies across your channels" []

            Asked _ Feed.Waiting ->
                Widget.skeleton 4

            Asked _ (Feed.Ready (Structured [])) ->
                Widget.emptyState Widget.NotFound "No messages match" "Try other words, in:#channel or from:@person" []

            Asked query (Feed.Ready (Structured hits)) ->
                Widget.column
                    [ Widget.muted (String.fromInt (List.length hits) ++ " results for “" ++ query ++ "”")
                    , Widget.structuredList [ "Channel", "From", "Message", "" ]
                        (List.map
                            (\hit ->
                                [ Widget.tag Widget.Blue ("#" ++ hit.channel)
                                , Widget.column [ Widget.text hit.author, Widget.muted (clock hit.ts) ]
                                , Widget.column
                                    (Widget.text hit.text
                                        :: (case hit.thread of
                                                Just _ ->
                                                    [ Widget.muted "in a thread" ]

                                                Nothing ->
                                                    []
                                           )
                                    )
                                , if hit.link == "" then
                                    Widget.none

                                  else
                                    Widget.externalLink "Open in Slack" hit.link
                                ]
                            )
                            hits
                        )
                    ]

            Asked _ (Feed.Ready (Prose text)) ->
                Widget.text text

            Asked _ (Feed.Refused error) ->
                Widget.notification Widget.Error "Slack refused" (Json.Encode.encode 0 error)

            Asked _ (Feed.Garbled report) ->
                Widget.notification Widget.Error "Could not read the results" report
        ]
