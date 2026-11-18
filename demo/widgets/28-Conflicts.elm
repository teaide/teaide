module Conflicts exposing (main)

import Feed exposing (Feed(..))
import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Widget
import Workspace


{-| The operation that stopped on conflicts.
-}
type Operation
    = Merging
    | Rebasing
    | Idle


{-| A conflicted file and how many conflict regions it still holds.
-}
type Conflict
    = Conflict { path : String, regions : Int }


{-| What git_conflicts last sent.
-}
type Conflicts
    = Conflicts { operation : Operation, files : List Conflict }


{-| A conflicted file's current text, markers and all.
-}
type Source
    = Source { path : String, language : String, text : String }


{-| How the person settles a file.
-}
type Choice
    = Ours
    | Theirs
    | Both
    | Resolved


{-| A change the person asked for.
-}
type Action
    = Resolve String Choice
    | Continue
    | Abort


{-| A typed refusal: the tool's code and its short text.
-}
type Problem
    = Problem { code : String, text : String }


{-| The last action and how it ended.
-}
type Outcome
    = Quiet
    | Asking Action
    | Declined Action Problem


type Model
    = Model { conflicts : Feed Conflicts, picked : Maybe String, source : Feed Source, outcome : Outcome, opening : Maybe String }


type Msg
    = GotConflicts Decode.Value
    | GotSource Decode.Value
    | Pick String
    | Run Action
    | Ran Action (Result String Decode.Value)
    | Open String
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { conflicts = Waiting, picked = Nothing, source = Waiting, outcome = Quiet, opening = Nothing }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \(Model model) ->
                Sub.batch
                    (Git.gitConflictsFeed (Encode.object []) GotConflicts
                        :: Maybe.withDefault []
                            (Maybe.map (\path -> [ Workspace.readFileFeed (Encode.object [ ( "path", Encode.string path ) ]) GotSource ]) model.picked)
                    )
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    let
        atMarker (Source s) =
            Live.attempt Opened
                (Teaide.openFile
                    (Encode.object
                        (( "path", Encode.string s.path )
                            :: (String.lines s.text
                                    |> List.indexedMap Tuple.pair
                                    |> List.filter (\( _, text ) -> String.startsWith "<<<<<<<" text)
                                    |> List.head
                                    |> Maybe.map (\( index, _ ) -> [ ( "line", Encode.int (index + 1) ) ])
                                    |> Maybe.withDefault []
                               )
                        )
                    )
                )
    in
    case msg of
        GotConflicts value ->
            let
                operation =
                    Decode.string
                        |> Decode.map
                            (\name ->
                                case name of
                                    "merge" ->
                                        Merging

                                    "rebase" ->
                                        Rebasing

                                    _ ->
                                        Idle
                            )

                conflict =
                    Decode.map2 (\path regions -> Conflict { path = path, regions = regions }) (Decode.field "path" Decode.string) (Decode.field "regions" Decode.int)
            in
            ( Model
                { model
                    | conflicts =
                        Feed.decode
                            (Decode.map2 (\now files -> Conflicts { operation = now, files = files })
                                (Decode.field "operation" operation)
                                (Decode.field "files" (Decode.list conflict))
                            )
                            value
                }
            , Cmd.none
            )

        GotSource value ->
            let
                source =
                    Feed.decode
                        (Decode.map3 (\path language text -> Source { path = path, language = language, text = text })
                            (Decode.field "path" Decode.string)
                            (Decode.field "language" Decode.string)
                            (Decode.field "text" Decode.string)
                        )
                        value
            in
            case ( source, model.opening ) of
                ( Ready (Source s), Just path ) ->
                    if s.path == path then
                        ( Model { model | source = source, opening = Nothing }, atMarker (Source s) )

                    else
                        ( Model { model | source = source }, Cmd.none )

                _ ->
                    ( Model { model | source = source }, Cmd.none )

        Open path ->
            case ( model.source, model.picked == Just path ) of
                ( Ready (Source s), _ ) ->
                    if s.path == path then
                        ( Model model, atMarker (Source s) )

                    else
                        ( Model { model | picked = Just path, source = Waiting, opening = Just path }, Cmd.none )

                ( _, True ) ->
                    ( Model { model | opening = Just path }, Cmd.none )

                ( _, False ) ->
                    ( Model { model | picked = Just path, source = Waiting, opening = Just path }, Cmd.none )

        Opened _ ->
            ( Model model, Cmd.none )

        Pick path ->
            ( Model { model | picked = Just path, source = Waiting }, Cmd.none )

        Run action ->
            ( Model { model | outcome = Asking action }
            , Live.attempt (Ran action)
                (case action of
                    Resolve path choice ->
                        Git.gitResolve
                            (Encode.object
                                [ ( "path", Encode.string path )
                                , ( "choice"
                                  , Encode.string
                                        (case choice of
                                            Ours ->
                                                "ours"

                                            Theirs ->
                                                "theirs"

                                            Both ->
                                                "both"

                                            Resolved ->
                                                "resolved"
                                        )
                                  )
                                ]
                            )

                    Continue ->
                        Git.gitContinue (Encode.object [])

                    Abort ->
                        Git.gitAbort (Encode.object [])
                )
            )

        Ran _ (Ok _) ->
            ( Model { model | outcome = Quiet }, Cmd.none )

        Ran action (Err why) ->
            ( Model
                { model
                    | outcome =
                        Declined action
                            (case
                                Decode.decodeString
                                    (Decode.map2 (\code text -> Problem { code = code, text = text })
                                        (Decode.at [ "detail", "code" ] Decode.string)
                                        (Decode.oneOf [ Decode.field "text" Decode.string, Decode.succeed "" ])
                                    )
                                    why
                             of
                                Ok found ->
                                    found

                                Err _ ->
                                    Problem { code = "refused", text = why }
                            )
                }
            , Cmd.none
            )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        described action =
            case action of
                Resolve path Ours ->
                    "Take ours in " ++ path

                Resolve path Theirs ->
                    "Take theirs in " ++ path

                Resolve path Both ->
                    "Take both in " ++ path

                Resolve path Resolved ->
                    "Mark " ++ path ++ " resolved"

                Continue ->
                    "Continue"

                Abort ->
                    "Abort"

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Asking action ->
                    [ Widget.loading Widget.Active (described action) ]

                Declined action (Problem p) ->
                    [ Widget.notification Widget.Error (described action) (p.text ++ " (" ++ p.code ++ ")") ]

        broken title feed =
            case feed of
                Refused error ->
                    Widget.notification Widget.Error title (Encode.encode 0 error)

                Garbled report ->
                    Widget.notification Widget.Error title report

                _ ->
                    Widget.skeleton 3

        source =
            case ( model.picked, model.source ) of
                ( Nothing, _ ) ->
                    Widget.muted "Pick a file to see its conflict markers"

                ( Just _, Ready (Source s) ) ->
                    Widget.editor s.path s.language s.text

                ( Just path, other ) ->
                    broken ("Could not read " ++ path) other

        operationName operation =
            case operation of
                Merging ->
                    "merge"

                Rebasing ->
                    "rebase"

                Idle ->
                    ""

        body =
            case model.conflicts of
                Ready (Conflicts c) ->
                    case ( c.operation, c.files ) of
                        ( Idle, [] ) ->
                            Widget.emptyState Widget.NoData "No conflicts" "Nothing is being merged or rebased." []

                        ( operation, files ) ->
                            Widget.column
                                [ Widget.line
                                    [ Widget.tag Widget.Magenta ("A " ++ operationName operation ++ " is in progress")
                                    , Widget.muted (String.fromInt (List.length files) ++ " conflicted files")
                                    ]
                                , Widget.toolbar
                                    [ Widget.tonedButton Widget.Accent ("Continue " ++ operationName operation) (Run Continue)
                                    , Widget.tonedButton Widget.Danger ("Abort " ++ operationName operation) (Run Abort)
                                    ]
                                , case files of
                                    [] ->
                                        Widget.notification Widget.Success "Every conflict is resolved" ("Continue the " ++ operationName operation ++ " to finish it.")

                                    _ ->
                                        Widget.table [ "File", "Regions", "" ]
                                            (List.map
                                                (\(Conflict f) ->
                                                    [ Widget.link f.path (Pick f.path)
                                                    , Widget.tag Widget.Magenta (String.fromInt f.regions)
                                                    , Widget.line
                                                        [ Widget.button "Open" (Open f.path)
                                                        , Widget.button "Ours" (Run (Resolve f.path Ours))
                                                        , Widget.button "Theirs" (Run (Resolve f.path Theirs))
                                                        , Widget.button "Both" (Run (Resolve f.path Both))
                                                        , Widget.button "Mark resolved" (Run (Resolve f.path Resolved))
                                                        ]
                                                    ]
                                                )
                                                files
                                            )
                                , source
                                ]

                other ->
                    broken "Could not read the conflicts" other
    in
    Widget.panel "Conflicts" (outcome ++ [ body ])
