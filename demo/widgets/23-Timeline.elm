module Timeline exposing (main)

import Feed exposing (Feed(..))
import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Widget


type alias Commit =
    { hash : String, author : String, date : String, subject : String }


{-| A commit's version of the file next to the version before it.
-}
type alias Versions =
    { before : String, after : String, language : String }


{-| The commit picked to show, and its versions once read.
-}
type Picked
    = Unpicked
    | Reading Commit
    | Read Commit Versions
    | Unread Commit String


type alias Model =
    { active : Maybe String, history : Feed (List Commit), picked : Picked }


type Msg
    = GotActive Decode.Value
    | GotHistory Decode.Value
    | Pick Commit
    | OpenCommit String Commit
    | Compared Commit (Result String Decode.Value)
    | Close
    | Open String
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { active = Nothing, history = Waiting, picked = Unpicked }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Teaide.activeFileFeed GotActive
                        :: Maybe.withDefault []
                            (Maybe.map (\path -> [ Git.gitFileHistoryFeed (Encode.object [ ( "path", Encode.string path ), ( "limit", Encode.int 30 ) ]) GotHistory ]) model.active)
                    )
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotActive value ->
            let
                active =
                    Result.withDefault Nothing (Decode.decodeValue (Decode.field "path" (Decode.nullable Decode.string)) value)
            in
            if active == model.active then
                ( model, Cmd.none )

            else
                ( { model | active = active, history = Waiting, picked = Unpicked }, Cmd.none )

        GotHistory value ->
            let
                commit =
                    Decode.map4 Commit
                        (Decode.field "hash" Decode.string)
                        (Decode.field "author" Decode.string)
                        (Decode.field "date" Decode.string)
                        (Decode.field "subject" Decode.string)

                matching =
                    Decode.field "path" Decode.string
                        |> Decode.andThen
                            (\path ->
                                if Just path == model.active then
                                    Decode.field "commits" (Decode.list commit)

                                else
                                    Decode.fail path
                            )
            in
            case Feed.decode matching value of
                Garbled _ ->
                    ( model, Cmd.none )

                feed ->
                    ( { model | history = feed }, Cmd.none )

        Pick commit ->
            ( { model | picked = Reading commit }
            , Maybe.withDefault Cmd.none
                (Maybe.map
                    (\path ->
                        Live.attempt (Compared commit)
                            (Git.gitCompare (Encode.object [ ( "from", Encode.string (commit.hash ++ "^") ), ( "to", Encode.string commit.hash ), ( "path", Encode.string path ) ]))
                    )
                    model.active
                )
            )

        Compared commit result ->
            let
                versions =
                    Decode.map3 Versions
                        (Decode.field "before" Decode.string)
                        (Decode.field "after" Decode.string)
                        (Decode.oneOf [ Decode.field "language" Decode.string, Decode.succeed "" ])
            in
            case ( model.picked, Result.andThen (\value -> Result.mapError Decode.errorToString (Decode.decodeValue versions value)) result ) of
                ( Reading asked, Ok read ) ->
                    if asked.hash == commit.hash then
                        ( { model | picked = Read commit read }, Cmd.none )

                    else
                        ( model, Cmd.none )

                ( Reading asked, Err why ) ->
                    if asked.hash == commit.hash then
                        ( { model | picked = Unread commit why }, Cmd.none )

                    else
                        ( model, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        Close ->
            ( { model | picked = Unpicked }, Cmd.none )

        Open path ->
            ( model, Live.attempt Opened (Teaide.openFile (Encode.object [ ( "path", Encode.string path ) ])) )

        OpenCommit path commit ->
            ( model, Live.attempt Opened (Teaide.openFile (Encode.object [ ( "path", Encode.string path ), ( "commit", Encode.string commit.hash ) ])) )

        Opened _ ->
            ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        rows path commits =
            List.map
                (\commit ->
                    [ Widget.link commit.subject (OpenCommit path commit)
                    , Widget.muted (commit.author ++ " · " ++ commit.date)
                    , Widget.code commit.hash
                    , Widget.button "Show here" (Pick commit)
                    ]
                )
                commits

        shown path =
            case model.picked of
                Unpicked ->
                    Widget.muted "Pick a commit to see what it changed in this file"

                Reading commit ->
                    Widget.loading Widget.Active ("Reading " ++ commit.hash)

                Read commit versions ->
                    Widget.column
                        [ Widget.line [ Widget.label (commit.hash ++ " " ++ commit.subject), Widget.tonedButton Widget.Muted "Close" Close ]
                        , Widget.codeDiff path versions.language versions.before versions.after
                        ]

                Unread commit why ->
                    Widget.notification Widget.Error ("Could not read " ++ commit.hash) why

        history path =
            case model.history of
                Waiting ->
                    Widget.skeleton 4

                Ready [] ->
                    Widget.emptyState Widget.NoData "No history yet" "No commit touched this file: commit it to start its timeline." []

                Ready commits ->
                    Widget.column [ Widget.structuredList [ "Commit", "Who and when", "Hash", "" ] (rows path commits), shown path ]

                Refused error ->
                    Widget.notification Widget.Warning "No history for this file" (Result.withDefault "The history could not be read" (Decode.decodeValue (Decode.field "code" Decode.string) error))

                Garbled report ->
                    Widget.notification Widget.Error "Could not read the history" report
    in
    Widget.panel "Timeline"
        (case model.active of
            Nothing ->
                [ Widget.emptyState Widget.NoData "No file open" "Open a file in Code to see the commits that changed it." [] ]

            Just path ->
                [ Widget.link path (Open path), history path ]
        )
