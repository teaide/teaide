module DiscordMembers exposing (main)

import Discord
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Server =
    { id : String, name : String }


type alias Member =
    { name : String, roles : List String }


type alias Model =
    { servers : Feed.Feed (List Server), members : Feed.Feed (List Member) }


type Msg
    = GotServers Json.Decode.Value
    | GotMembers Json.Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { servers = Feed.Waiting, members = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Discord.discordListServersFeed (Json.Encode.object []) GotServers
                        :: (case model.servers of
                                Feed.Ready (server :: _) ->
                                    [ Discord.discordListMembersFeed (Json.Encode.object [ ( "guildId", Json.Encode.string server.id ) ]) GotMembers ]

                                _ ->
                                    []
                           )
                    )
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotServers value ->
            ( { model
                | servers =
                    Feed.decode
                        (Json.Decode.field "servers"
                            (Json.Decode.list (Json.Decode.map2 Server (Json.Decode.field "id" Json.Decode.string) (Json.Decode.field "name" Json.Decode.string)))
                        )
                        value
              }
            , Cmd.none
            )

        GotMembers value ->
            ( { model
                | members =
                    Feed.decode
                        (Json.Decode.field "members"
                            (Json.Decode.list
                                (Json.Decode.map2 Member
                                    (Json.Decode.field "username" Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "roles" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )


view : Model -> Widget.Widget Msg
view model =
    Widget.panel
        (case model.servers of
            Feed.Ready (server :: _) ->
                "Discord members · " ++ server.name

            _ ->
                "Discord members"
        )
        [ case model.members of
            Feed.Waiting ->
                Widget.skeleton 4

            Feed.Ready members ->
                Widget.structuredList [ "", "Member", "Roles" ]
                    (List.map (\member -> [ Widget.avatar member.name, Widget.text member.name, Widget.line (List.map (Widget.tag Widget.Teal) member.roles) ]) members)

            Feed.Refused error ->
                Widget.notification Widget.Error "Discord refused" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Could not read Discord's answer" report
        ]
