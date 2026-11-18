module History exposing (main)

import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget


type alias Commit =
    { hash : String, author : String, date : String, subject : String }


type alias Branches =
    { current : String, all : List String }


{-| What a feed last sent, parsed.
-}
type Feed a
    = Waiting
    | Loaded a
    | Broken String


type alias Model =
    { commits : Feed (List Commit), branches : Feed Branches }


type Msg
    = GotLog Decode.Value
    | GotBranches Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { commits = Waiting, branches = Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \_ ->
                Sub.batch
                    [ Git.gitLogFeed (Encode.object [ ( "limit", Encode.int 30 ) ]) GotLog
                    , Git.gitBranchesFeed (Encode.object []) GotBranches
                    ]
        }


parsed : Decode.Decoder a -> Decode.Value -> Feed a
parsed decoder value =
    case Decode.decodeValue (Decode.oneOf [ Decode.null Waiting, Decode.map Loaded decoder ]) value of
        Ok feed ->
            feed

        Err error ->
            Broken (Decode.errorToString error)


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotLog value ->
            ( { model
                | commits =
                    parsed
                        (Decode.field "commits"
                            (Decode.list
                                (Decode.map4 Commit
                                    (Decode.field "hash" Decode.string)
                                    (Decode.field "author" Decode.string)
                                    (Decode.field "date" Decode.string)
                                    (Decode.field "subject" Decode.string)
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        GotBranches value ->
            ( { model
                | branches =
                    parsed
                        (Decode.map2 Branches
                            (Decode.field "current" Decode.string)
                            (Decode.field "branches" (Decode.list Decode.string))
                        )
                        value
              }
            , Cmd.none
            )


view : Model -> Widget.Widget Msg
view model =
    let
        current =
            case model.branches of
                Loaded branches ->
                    branches.current

                _ ->
                    ""

        branchTags =
            case model.branches of
                Waiting ->
                    Widget.skeleton 1

                Loaded branches ->
                    Widget.line
                        (Widget.muted "Branches"
                            :: List.map
                                (\name ->
                                    if name == branches.current then
                                        Widget.tag Widget.Blue name

                                    else
                                        Widget.tag Widget.Gray name
                                )
                                branches.all
                        )

                Broken reason ->
                    Widget.notification Widget.Warning "Could not read branches" reason

        tips index =
            if index == 0 && current /= "" then
                Widget.line [ Widget.tag Widget.Blue current, Widget.tag Widget.Teal "HEAD" ]

            else
                Widget.muted ""

        log =
            case model.commits of
                Waiting ->
                    Widget.skeleton 8

                Loaded [] ->
                    Widget.muted "No commits yet"

                Loaded commits ->
                    Widget.table [ "Commit", "Branch", "Message", "Author", "When" ]
                        (List.indexedMap
                            (\index commit ->
                                [ Widget.code commit.hash
                                , tips index
                                , Widget.text commit.subject
                                , Widget.muted commit.author
                                , Widget.muted commit.date
                                ]
                            )
                            commits
                        )

                Broken reason ->
                    Widget.notification Widget.Error "Could not read history" reason
    in
    Widget.panel "History" [ branchTags, log ]
