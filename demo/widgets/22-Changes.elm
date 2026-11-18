module Changes exposing (main)

import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Widget


type Change
    = Modified
    | Added
    | Deleted
    | Renamed
    | Untracked
    | Conflicted


type alias Changed =
    { path : String, change : Change }


{-| The working copy as the status feed last sent it.
-}
type Status
    = Waiting
    | Listed String (List Changed)
    | Unlisted String


type alias Versions =
    { path : String, before : String, after : String }


{-| The file picked in the list, from the click to its two versions.
-}
type Compared
    = Unpicked
    | Comparing String
    | Showing Versions
    | Uncompared String String


type alias Model =
    { status : Status, compared : Compared }


type Msg
    = GotStatus Decode.Value
    | GotDiff Decode.Value
    | Picked String
    | Open String
    | OpenChanges String
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { status = Waiting, compared = Unpicked }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


comparedPath : Compared -> Maybe String
comparedPath compared =
    case compared of
        Unpicked ->
            Nothing

        Comparing path ->
            Just path

        Showing versions ->
            Just versions.path

        Uncompared path _ ->
            Just path


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        [ Git.gitStatusFeed (Encode.object []) GotStatus
        , Maybe.withDefault Sub.none
            (Maybe.map
                (\path -> Git.gitDiffFeed (Encode.object [ ( "path", Encode.string path ) ]) GotDiff)
                (comparedPath model.compared)
            )
        ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotStatus value ->
            let
                change =
                    Decode.string
                        |> Decode.andThen
                            (\tag ->
                                case tag of
                                    "modified" ->
                                        Decode.succeed Modified

                                    "added" ->
                                        Decode.succeed Added

                                    "deleted" ->
                                        Decode.succeed Deleted

                                    "renamed" ->
                                        Decode.succeed Renamed

                                    "untracked" ->
                                        Decode.succeed Untracked

                                    "conflicted" ->
                                        Decode.succeed Conflicted

                                    _ ->
                                        Decode.fail tag
                            )

                status =
                    Decode.map2 Listed
                        (Decode.field "branch" Decode.string)
                        (Decode.field "files"
                            (Decode.list
                                (Decode.map2 Changed
                                    (Decode.field "path" Decode.string)
                                    (Decode.field "status" change)
                                )
                            )
                        )
            in
            case Decode.decodeValue (Decode.oneOf [ Decode.null Waiting, status ]) value of
                Ok listed ->
                    ( { model | status = listed }, Cmd.none )

                Err error ->
                    ( { model | status = Unlisted (Decode.errorToString error) }, Cmd.none )

        GotDiff value ->
            let
                versions =
                    Decode.map3 Versions
                        (Decode.field "path" Decode.string)
                        (Decode.field "before" Decode.string)
                        (Decode.field "after" Decode.string)

                wanted =
                    Maybe.withDefault "" (comparedPath model.compared)

                compared =
                    Decode.oneOf
                        [ Decode.null model.compared
                        , Decode.map
                            (\both ->
                                if both.path == wanted then
                                    Showing both

                                else
                                    model.compared
                            )
                            versions
                        ]
            in
            case Decode.decodeValue compared value of
                Ok next ->
                    ( { model | compared = next }, Cmd.none )

                Err error ->
                    ( { model | compared = Uncompared wanted (Decode.errorToString error) }, Cmd.none )

        Picked path ->
            ( { model | compared = Comparing path }, Cmd.none )

        Open path ->
            ( model, Live.attempt Opened (Teaide.openFile (Encode.object [ ( "path", Encode.string path ) ])) )

        OpenChanges path ->
            ( model, Live.attempt Opened (Teaide.openFile (Encode.object [ ( "path", Encode.string path ), ( "changes", Encode.string "head" ) ])) )

        Opened _ ->
            ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        badge change =
            case change of
                Modified ->
                    Widget.tag Widget.Blue "modified"

                Added ->
                    Widget.tag Widget.Green "added"

                Deleted ->
                    Widget.tag Widget.Red "deleted"

                Renamed ->
                    Widget.tag Widget.Purple "renamed"

                Untracked ->
                    Widget.tag Widget.Gray "new"

                Conflicted ->
                    Widget.tag Widget.Magenta "conflicted"

        files =
            case model.status of
                Waiting ->
                    Widget.skeleton 4

                Listed branch [] ->
                    Widget.column
                        [ Widget.line [ Widget.muted "Branch", Widget.tag Widget.Teal branch ]
                        , Widget.notification Widget.Success "Working tree clean" "No changes"
                        ]

                Listed branch changed ->
                    Widget.column
                        [ Widget.line [ Widget.muted "Branch", Widget.tag Widget.Teal branch ]
                        , Widget.table [ "File", "Change", "" ]
                            (List.map
                                (\file ->
                                    [ Widget.link file.path (Picked file.path)
                                    , badge file.change
                                    , case file.change of
                                        Deleted ->
                                            Widget.none

                                        Untracked ->
                                            Widget.button "Open" (Open file.path)

                                        _ ->
                                            Widget.line [ Widget.button "Open" (Open file.path), Widget.button "Open changes" (OpenChanges file.path) ]
                                    ]
                                )
                                changed
                            )
                        ]

                Unlisted reason ->
                    Widget.notification Widget.Error "Could not read git status" reason

        compared =
            case model.compared of
                Unpicked ->
                    Widget.muted "Pick a file to see its diff"

                Comparing path ->
                    Widget.loading Widget.Active ("Comparing " ++ path)

                Showing versions ->
                    Widget.diff versions.path versions.before versions.after

                Uncompared path reason ->
                    Widget.notification Widget.Error ("No diff for " ++ path) reason
    in
    Widget.panel "Changes" [ files, compared ]
