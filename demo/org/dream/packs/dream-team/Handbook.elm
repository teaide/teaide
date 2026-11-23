module Handbook exposing (main)

{-| The organization's docs as one screen: the list of docs (written here or imported from Notion, ids and links kept) and the one picked, drawn as Markdown whose `widget` fences show those widgets in place, live.
-}

import Action exposing (Action(..))
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget
import Work


type alias Doc =
    { path : String, title : String, origin : Maybe String }


type alias Page =
    { path : String, title : String, origin : Maybe String, markdown : String }


type Model
    = Model { docs : Feed (List Doc), picked : Maybe String, page : Feed Page }


type Msg
    = GotDocs Decode.Value
    | Pick String
    | GotPage (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { docs = Waiting, picked = Nothing, page = Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Work.docsFeed (Encode.object []) GotDocs
        }


origin : Decode.Decoder (Maybe String)
origin =
    Decode.field "origin" (Decode.nullable (Decode.map2 (\source key -> source ++ " " ++ key) (Decode.field "source" Decode.string) (Decode.field "key" Decode.string)))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotDocs value ->
            let
                docs =
                    Feed.decode (Decode.field "docs" (Decode.list (Decode.map3 Doc (Decode.field "path" Decode.string) (Decode.field "title" Decode.string) origin))) value

                first =
                    case ( model.picked, docs ) of
                        ( Nothing, Ready (doc :: _) ) ->
                            Just doc.path

                        _ ->
                            Nothing
            in
            case first of
                Just path ->
                    ( Model { model | docs = docs, picked = Just path }, Live.attempt GotPage (Work.doc (Encode.object [ ( "path", Encode.string path ) ])) )

                Nothing ->
                    ( Model { model | docs = docs }, Cmd.none )

        Pick path ->
            ( Model { model | picked = Just path, page = Waiting }, Live.attempt GotPage (Work.doc (Encode.object [ ( "path", Encode.string path ) ])) )

        GotPage (Ok value) ->
            ( Model { model | page = Feed.decode (Decode.map4 Page (Decode.field "path" Decode.string) (Decode.field "title" Decode.string) origin (Decode.field "markdown" Decode.string)) value }, Cmd.none )

        GotPage (Err why) ->
            ( Model { model | page = Refused (Encode.string why) }, Cmd.none )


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
                    Widget.skeleton 4

                Ready _ ->
                    Widget.none

        list =
            case model.docs of
                Ready docs ->
                    Widget.column
                        (List.map
                            (\doc ->
                                Widget.row
                                    { icon = Just Widget.DocumentIcon
                                    , title = doc.title
                                    , detail = doc.path
                                    , meta = Maybe.withDefault "" (Maybe.map (\from -> Maybe.withDefault from (List.head (String.words from))) doc.origin)
                                    , pick =
                                        if model.picked == Just doc.path then
                                            Widget.Picked

                                        else
                                            Widget.Unpicked
                                    , run = Just (Tell (Pick doc.path))
                                    }
                            )
                            docs
                        )

                other ->
                    failed "The docs were not listed" other

        page =
            case model.page of
                Ready found ->
                    Widget.column
                        [ Widget.muted (found.path ++ Maybe.withDefault "" (Maybe.map (\from -> " · imported from " ++ from) found.origin))
                        , Widget.markdown found.markdown
                        ]

                other ->
                    failed "The doc was not read" other
    in
    Widget.screen "Handbook"
        (Widget.page
            { title = "Handbook"
            , subtitle = "The team's docs, in the organization's workspace: Markdown in git, with live widgets in place."
            , actions = []
            , body = Widget.grid [ ( 4, list ), ( 12, page ) ]
            }
        )
