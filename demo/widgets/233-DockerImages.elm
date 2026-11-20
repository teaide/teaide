module DockerImages exposing (main)

import Docker
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Image =
    { id : String, tags : List String, created : String, size : Int }


main : Live.Program (Feed.Feed (List Image)) Json.Decode.Value (Widget.Widget Json.Decode.Value)
main =
    Live.program
        { init = ( Feed.Waiting, Cmd.none )
        , update = \value _ -> ( received value, Cmd.none )
        , view = view
        , subscriptions = \_ -> Docker.listImagesFeed (Json.Encode.object []) identity
        }


received : Json.Decode.Value -> Feed.Feed (List Image)
received value =
    let
        image =
            Json.Decode.map4 Image
                (Json.Decode.oneOf [ Json.Decode.field "short_id" Json.Decode.string, Json.Decode.field "id" Json.Decode.string ])
                (Json.Decode.oneOf [ Json.Decode.field "tags" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                (Json.Decode.oneOf [ Json.Decode.field "created" Json.Decode.string, Json.Decode.succeed "" ])
                (Json.Decode.oneOf [ Json.Decode.field "size" Json.Decode.int, Json.Decode.succeed 0 ])
    in
    Feed.decode (Json.Decode.oneOf [ Json.Decode.field "result" (Json.Decode.list image), Json.Decode.list image ]) value


view : Feed.Feed (List Image) -> Widget.Widget Json.Decode.Value
view images =
    Widget.panel "Docker images"
        [ case images of
            Feed.Waiting ->
                Widget.skeleton 5

            Feed.Ready found ->
                Widget.column
                    [ Widget.muted (String.fromInt (List.length found) ++ " images · " ++ String.fromInt (List.sum (List.map .size found) // 1000000) ++ " MB")
                    , Widget.table [ "Repository", "Id", "Created", "Size" ]
                        (List.map
                            (\image ->
                                [ Widget.column (List.map Widget.code image.tags)
                                , Widget.muted image.id
                                , Widget.muted (String.left 10 image.created)
                                , Widget.text (String.fromInt (image.size // 1000000) ++ " MB")
                                ]
                            )
                            (List.sortBy (\image -> negate image.size) found)
                        )
                    ]

            Feed.Refused error ->
                Widget.notification Widget.Error "Docker did not list images" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Docker's images did not fit" report
        ]
