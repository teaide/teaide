module ConfluenceSpaces exposing (main)

import Confluence
import Feed
import Json.Decode
import Json.Encode
import Live
import Widget


type alias Space =
    { key : String, name : String, kind : String, about : String }


type alias Model =
    { sites : List String, spaces : Feed.Feed (List Space) }


type Msg
    = GotSites Json.Decode.Value
    | GotSpaces Json.Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { sites = [], spaces = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Confluence.getAccessibleAtlassianResourcesFeed (Json.Encode.object []) GotSites
                        :: List.map (\cloud -> Confluence.listConfluenceSpacesFeed (Json.Encode.object [ ( "cloudId", Json.Encode.string cloud ) ]) GotSpaces) model.sites
                    )
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        text name =
            Json.Decode.field name Json.Decode.string
    in
    case msg of
        GotSites value ->
            ( { model | sites = List.take 1 (Result.withDefault [] (Json.Decode.decodeValue (Json.Decode.list (text "id")) value)) }, Cmd.none )

        GotSpaces value ->
            ( { model
                | spaces =
                    Feed.decode
                        (Json.Decode.field "results"
                            (Json.Decode.list
                                (Json.Decode.map4 Space
                                    (text "key")
                                    (text "name")
                                    (Json.Decode.oneOf [ text "type", Json.Decode.succeed "" ])
                                    (Json.Decode.oneOf [ text "description", Json.Decode.succeed "" ])
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )


view : Model -> Widget.Widget Msg
view model =
    Widget.panel "Confluence spaces"
        [ case model.spaces of
            Feed.Waiting ->
                Widget.skeleton 3

            Feed.Ready spaces ->
                Widget.table [ "Key", "Space", "Type", "About" ]
                    (List.map (\space -> [ Widget.tag Widget.Blue space.key, Widget.text space.name, Widget.muted space.kind, Widget.text space.about ]) spaces)

            Feed.Refused error ->
                Widget.notification Widget.Error "Confluence refused" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Confluence answered something unexpected" report
        ]
