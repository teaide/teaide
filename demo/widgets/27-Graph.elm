module Graph exposing (main)

import Feed exposing (Feed(..))
import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget


{-| One commit of the graph and the lane git_graph placed it in.
-}
type Commit
    = Commit { hash : String, parents : List String, refs : List String, author : String, date : String, subject : String, lane : Int }


{-| A file a commit changed, and how.
-}
type Changed
    = Changed { path : String, status : String }


{-| A commit as git_show describes it.
-}
type Shown
    = Shown { hash : String, author : String, date : String, subject : String, body : String, parents : List String, files : List Changed }


{-| A file's text before and after a commit.
-}
type Versions
    = Versions { path : String, before : String, after : String }


{-| What the person picked: nothing, a commit, or one of its files.
-}
type Pick
    = Unpicked
    | PickedCommit String
    | PickedFile String String


type Model
    = Model { commits : Feed (List Commit), pick : Pick, shown : Feed Shown, versions : Feed Versions }


type Msg
    = GotGraph Decode.Value
    | GotShown Decode.Value
    | GotVersions Decode.Value
    | PickCommit String
    | PickFile String String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { commits = Waiting, pick = Unpicked, shown = Waiting, versions = Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


subscriptions : Model -> Sub Msg
subscriptions (Model model) =
    let
        shown hash =
            Git.gitShowFeed (Encode.object [ ( "hash", Encode.string hash ) ]) GotShown

        emptyTree =
            "4b825dc642cb6eb9a060e54bf8d69288fbee4904"

        parent =
            case model.shown of
                Ready (Shown s) ->
                    Maybe.withDefault emptyTree (List.head s.parents)

                _ ->
                    emptyTree
    in
    Sub.batch
        (Git.gitGraphFeed (Encode.object [ ( "limit", Encode.int 60 ) ]) GotGraph
            :: (case model.pick of
                    Unpicked ->
                        []

                    PickedCommit hash ->
                        [ shown hash ]

                    PickedFile hash path ->
                        [ shown hash
                        , Git.gitCompareFeed (Encode.object [ ( "from", Encode.string parent ), ( "to", Encode.string hash ), ( "path", Encode.string path ) ]) GotVersions
                        ]
               )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotGraph value ->
            let
                commit =
                    Decode.map7
                        (\hash parents refs author date subject lane ->
                            Commit { hash = hash, parents = parents, refs = refs, author = author, date = date, subject = subject, lane = lane }
                        )
                        (Decode.field "hash" Decode.string)
                        (Decode.field "parents" (Decode.list Decode.string))
                        (Decode.field "refs" (Decode.list Decode.string))
                        (Decode.field "author" Decode.string)
                        (Decode.field "date" Decode.string)
                        (Decode.field "subject" Decode.string)
                        (Decode.field "lane" Decode.int)
            in
            ( Model { model | commits = Feed.decode (Decode.field "commits" (Decode.list commit)) value }, Cmd.none )

        GotShown value ->
            let
                changed =
                    Decode.map2 (\path status -> Changed { path = path, status = status }) (Decode.field "path" Decode.string) (Decode.field "status" Decode.string)

                shown =
                    Decode.map7
                        (\hash author date subject body parents files ->
                            Shown { hash = hash, author = author, date = date, subject = subject, body = body, parents = parents, files = files }
                        )
                        (Decode.field "hash" Decode.string)
                        (Decode.field "author" Decode.string)
                        (Decode.field "date" Decode.string)
                        (Decode.field "subject" Decode.string)
                        (Decode.oneOf [ Decode.field "body" Decode.string, Decode.succeed "" ])
                        (Decode.oneOf [ Decode.field "parents" (Decode.list Decode.string), Decode.succeed [] ])
                        (Decode.field "files" (Decode.list changed))
            in
            ( Model { model | shown = Feed.decode shown value }, Cmd.none )

        GotVersions value ->
            ( Model
                { model
                    | versions =
                        Feed.decode
                            (Decode.map3 (\path before after -> Versions { path = path, before = before, after = after })
                                (Decode.field "path" Decode.string)
                                (Decode.field "before" Decode.string)
                                (Decode.field "after" Decode.string)
                            )
                            value
                }
            , Cmd.none
            )

        PickCommit hash ->
            ( Model { model | pick = PickedCommit hash, shown = Waiting, versions = Waiting }, Cmd.none )

        PickFile hash path ->
            ( Model { model | pick = PickedFile hash path, versions = Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        broken title feed =
            case feed of
                Refused error ->
                    Widget.notification Widget.Error title (Encode.encode 0 error)

                Garbled report ->
                    Widget.notification Widget.Error title report

                _ ->
                    Widget.skeleton 4

        clipped limit text =
            if String.length text > limit then
                String.left (limit - 1) text ++ "…"

            else
                text

        refTag name =
            if name == "HEAD" then
                Widget.tag Widget.Teal "HEAD"

            else if String.startsWith "tag: " name then
                Widget.tag Widget.Purple (String.dropLeft 5 name)

            else if String.contains "/" name then
                Widget.tag Widget.Gray name

            else
                Widget.tag Widget.Blue name

        picked =
            case model.pick of
                Unpicked ->
                    ""

                PickedCommit hash ->
                    hash

                PickedFile hash _ ->
                    hash

        node row (Commit c) =
            { id = c.hash
            , x = 32 + c.lane * 248
            , y = 32 + row * 96
            , width = 224
            , height = 80
            , body =
                Widget.clickableTile (PickCommit c.hash)
                    [ Widget.line
                        ((if c.hash == picked then
                            Widget.tag Widget.Magenta c.hash

                          else
                            Widget.code c.hash
                         )
                            :: List.map refTag c.refs
                        )
                    , Widget.text (clipped 26 c.subject)
                    ]
            }

        graph =
            case model.commits of
                Ready [] ->
                    Widget.emptyState Widget.NoData "No commits yet" "Make the first commit to see the graph." []

                Ready commits ->
                    let
                        known =
                            List.map (\(Commit c) -> c.hash) commits
                    in
                    Widget.canvas (List.indexedMap node commits)
                        (List.concatMap
                            (\(Commit c) ->
                                List.filterMap
                                    (\parent ->
                                        if List.member parent known then
                                            Just { from = c.hash, to = parent, label = "" }

                                        else
                                            Nothing
                                    )
                                    c.parents
                            )
                            commits
                        )

                other ->
                    broken "Could not read the graph" other

        badge status =
            case status of
                "added" ->
                    Widget.tag Widget.Green status

                "deleted" ->
                    Widget.tag Widget.Red status

                "renamed" ->
                    Widget.tag Widget.Purple status

                _ ->
                    Widget.tag Widget.Blue status

        compared =
            case ( model.pick, model.versions ) of
                ( PickedFile _ _, Ready (Versions v) ) ->
                    [ Widget.diff v.path v.before v.after ]

                ( PickedFile _ path, other ) ->
                    [ broken ("Could not compare " ++ path) other ]

                _ ->
                    []

        details =
            case ( model.pick, model.shown ) of
                ( Unpicked, _ ) ->
                    Widget.muted "Click a commit to see its details"

                ( _, Ready (Shown s) ) ->
                    Widget.card s.subject
                        (Widget.column
                            ([ Widget.keyValue
                                [ ( "Commit", s.hash )
                                , ( "Author", s.author )
                                , ( "When", s.date )
                                , ( "Parents"
                                  , if List.isEmpty s.parents then
                                        "none (root)"

                                    else
                                        String.join ", " s.parents
                                  )
                                ]
                             ]
                                ++ (if s.body == "" then
                                        []

                                    else
                                        [ Widget.text s.body ]
                                   )
                                ++ [ case s.files of
                                        [] ->
                                            Widget.muted "No file changes against the first parent"

                                        files ->
                                            Widget.table [ "File", "Change" ]
                                                (List.map (\(Changed f) -> [ Widget.link f.path (PickFile s.hash f.path), badge f.status ]) files)
                                   ]
                                ++ compared
                            )
                        )
                        []

                ( _, other ) ->
                    broken "Could not read the commit" other
    in
    Widget.panel "Graph" [ graph, details ]
