module SlackPeople exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Slack
import Widget


{-| What a reading tool answered: Slack users, or the hosted server's markdown text.
-}
type Answer a
    = Structured a
    | Prose String


{-| A human member or an app.
-}
type Kind
    = Human
    | App


type alias Person =
    { id : String, handle : String, name : String, title : String, email : String, tz : String, status : String, kind : Kind }


{-| Whose profile is open: the person's own until they pick someone.
-}
type Whose
    = Mine
    | Theirs String


type alias Model =
    { query : String, people : Feed.Feed (Answer (List Person)), whose : Whose, profile : Feed.Feed (Answer Person) }


type Msg
    = Find String
    | GotPeople Json.Decode.Value
    | Pick String
    | GotProfile Json.Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { query = "", people = Feed.Waiting, whose = Mine, profile = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    [ Slack.slackSearchUsersFeed (Json.Encode.object [ ( "query", Json.Encode.string model.query ) ]) GotPeople
                    , Slack.slackReadUserProfileFeed
                        (Json.Encode.object
                            (case model.whose of
                                Mine ->
                                    []

                                Theirs id ->
                                    [ ( "user_id", Json.Encode.string id ) ]
                            )
                        )
                        GotProfile
                    ]
        }


answer : Json.Decode.Decoder a -> Json.Decode.Decoder (Answer a)
answer decoder =
    Json.Decode.oneOf [ Json.Decode.map Structured decoder, Json.Decode.map Prose Json.Decode.string ]


person : Json.Decode.Decoder Person
person =
    Json.Decode.map8 Person
        (Json.Decode.field "id" Json.Decode.string)
        (Json.Decode.field "name" Json.Decode.string)
        (Json.Decode.field "real_name" Json.Decode.string)
        (Json.Decode.at [ "profile", "title" ] Json.Decode.string)
        (Json.Decode.at [ "profile", "email" ] Json.Decode.string)
        (Json.Decode.field "tz" Json.Decode.string)
        (Json.Decode.at [ "profile", "status_text" ] Json.Decode.string)
        (Json.Decode.field "is_bot"
            (Json.Decode.map
                (\bot ->
                    if bot then
                        App

                    else
                        Human
                )
                Json.Decode.bool
            )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Find text ->
            ( { model | query = String.trim text, people = Feed.Waiting }, Cmd.none )

        GotPeople value ->
            ( { model | people = Feed.decode (answer (Json.Decode.field "users" (Json.Decode.list person))) value }, Cmd.none )

        Pick id ->
            ( { model | whose = Theirs id, profile = Feed.Waiting }, Cmd.none )

        GotProfile value ->
            ( { model | profile = Feed.decode (answer (Json.Decode.field "user" person)) value }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        shown draw feed =
            case feed of
                Feed.Waiting ->
                    Widget.skeleton 4

                Feed.Ready (Structured data) ->
                    draw data

                Feed.Ready (Prose text) ->
                    Widget.text text

                Feed.Refused error ->
                    Widget.notification Widget.Error "Slack refused" (Json.Encode.encode 0 error)

                Feed.Garbled report ->
                    Widget.notification Widget.Error "Could not read Slack's answer" report
    in
    Widget.panel "Slack people"
        [ Widget.masterDetail
            (Widget.column
                [ Widget.search "Name, title or email" Find
                , shown
                    (\people ->
                        case people of
                            [] ->
                                Widget.emptyState Widget.NotFound "Nobody matches" "Try a first name or a title" []

                            _ ->
                                Widget.structuredList []
                                    (List.map
                                        (\one ->
                                            [ Widget.avatar one.name
                                            , Widget.column [ Widget.link one.name (Pick one.id), Widget.muted one.title ]
                                            , case one.kind of
                                                App ->
                                                    Widget.tag Widget.CoolGray "app"

                                                Human ->
                                                    Widget.none
                                            ]
                                        )
                                        people
                                    )
                    )
                    model.people
                ]
            )
            (shown
                (\one ->
                    Widget.column
                        [ Widget.line
                            [ Widget.avatar one.name
                            , Widget.column
                                [ Widget.heading one.name
                                , Widget.muted
                                    (case model.whose of
                                        Mine ->
                                            one.title ++ " · you"

                                        Theirs _ ->
                                            one.title
                                    )
                                ]
                            ]
                        , Widget.keyValue
                            ([ ( "Handle", "@" ++ one.handle ), ( "Time zone", one.tz ) ]
                                ++ (if one.email == "" then
                                        []

                                    else
                                        [ ( "Email", one.email ) ]
                                   )
                                ++ (if one.status == "" then
                                        []

                                    else
                                        [ ( "Status", one.status ) ]
                                   )
                            )
                        ]
                )
                model.profile
            )
        ]
