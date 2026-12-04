module IdeSearch exposing (main)

import Action
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Widget
import Workspace


{-| One match as grep or find\_replace gave it; the replacement is empty while only finding.
-}
type alias Match =
    { index : Int, line : Int, column : Int, before : String, text : String, after : String, replacement : String }


{-| A file with matches: how many in all, the version a replacement must find, and the matches listed.
-}
type alias Hits =
    { path : String, count : Int, version : String, matches : List Match }


{-| Whether the replace field was used: only finding, or previewing a replacement with its text.
-}
type Mode
    = Finding
    | Replacing String


{-| What the person asked: the text, the mode, the three switches and the globs.
-}
type alias Query =
    { pattern : String, mode : Mode, matchCase : Widget.Switch, wholeWord : Widget.Switch, regex : Widget.Switch, include : String, exclude : String }


{-| Whether pages of the answer remain: the cursor of the next one, or none.
-}
type More
    = Remaining Int
    | Exhausted


{-| A refusal of the workspace: its code and text.
-}
type alias Problem =
    { code : String, text : String }


{-| The results of the last answered query.
-}
type Results
    = Idle
    | Found { files : List Hits, more : More }
    | Failed Problem


{-| Whether an asked query still waits for its first page.
-}
type Asking
    = Settled
    | Pending


{-| A switch of the query.
-}
type Option
    = MatchCase
    | WholeWord
    | Regex


{-| A glob field.
-}
type Scope
    = Include
    | Exclude


{-| What a dismissal or a replacement covers.
-}
type Target
    = OneMatch String Int
    | OneFile String
    | Everything


{-| Where the last replacement stands.
-}
type Applying
    = Quiet
    | Confirming
    | Writing
    | Wrote Int
    | Refused Problem


type alias Model =
    { query : Query
    , asked : Int
    , asking : Asking
    , results : Results
    , dismissed : List ( String, Int )
    , hidden : List String
    , shown : Int
    , applying : Applying
    }


type Msg
    = Typed String
    | Replaced String
    | Switched Option Widget.Switch
    | Scoped Scope String
    | Answered Int (Result String Decode.Value)
    | Open String Int Int
    | Opened (Result String Decode.Value)
    | Dismiss Target
    | Replace Target
    | Confirm
    | Cancel
    | Applied (Result String Decode.Value)
    | More


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { query = { pattern = "", mode = Finding, matchCase = Widget.Off, wholeWord = Widget.Off, regex = Widget.Off, include = "", exclude = "" }
              , asked = 0
              , asking = Settled
              , results = Idle
              , dismissed = []
              , hidden = []
              , shown = 200
              , applying = Quiet
              }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        switch on =
            Encode.bool (on == Widget.On)

        common query =
            [ ( "pattern", Encode.string query.pattern )
            , ( "regex", switch query.regex )
            , ( "ignoreCase", Encode.bool (query.matchCase == Widget.Off) )
            , ( "wholeWord", switch query.wholeWord )
            , ( "include", Encode.string query.include )
            , ( "exclude", Encode.string query.exclude )
            ]

        page asked query cursor =
            let
                paged =
                    common query
                        ++ [ ( "cursor", Encode.int cursor )
                           , ( "limit"
                             , Encode.int
                                (if cursor == 0 then
                                    100

                                 else
                                    500
                                )
                             )
                           ]
            in
            Live.attempt (Answered asked)
                (case query.mode of
                    Finding ->
                        Workspace.grep (Encode.object paged)

                    Replacing replacement ->
                        Workspace.findReplace (Encode.object (( "replacement", Encode.string replacement ) :: paged))
                )

        search query =
            let
                asked =
                    model.asked + 1

                fresh =
                    { model | query = query, asked = asked, dismissed = [], hidden = [], shown = 200 }
            in
            if String.isEmpty (String.trim query.pattern) then
                ( { fresh | results = Idle, asking = Settled }, Cmd.none )

            else
                ( { fresh | asking = Pending }, page asked query 0 )

        problem why =
            Result.withDefault { code = "refused", text = why }
                (Decode.decodeString
                    (Decode.map2 Problem
                        (Decode.at [ "detail", "code" ] Decode.string)
                        (Decode.oneOf [ Decode.field "text" Decode.string, Decode.succeed "" ])
                    )
                    why
                )

        visible =
            case model.results of
                Found found ->
                    List.filter (\hits -> not (List.member hits.path model.hidden)) found.files

                _ ->
                    []

        skipped path =
            List.filterMap
                (\( file, index ) ->
                    if file == path then
                        Just index

                    else
                        Nothing
                )
                model.dismissed

        apply target =
            case model.query.mode of
                Finding ->
                    ( model, Cmd.none )

                Replacing replacement ->
                    let
                        entry hits chosen =
                            Encode.object [ ( "path", Encode.string hits.path ), ( "version", Encode.string hits.version ), chosen ]

                        only =
                            case target of
                                OneMatch path index ->
                                    List.map (\hits -> entry hits ( "keep", Encode.list Encode.int [ index ] )) (List.filter (\hits -> hits.path == path) visible)

                                OneFile path ->
                                    List.map (\hits -> entry hits ( "skip", Encode.list Encode.int (skipped hits.path) )) (List.filter (\hits -> hits.path == path) visible)

                                Everything ->
                                    List.map (\hits -> entry hits ( "skip", Encode.list Encode.int (skipped hits.path) )) visible
                    in
                    ( { model | applying = Writing }
                    , Live.attempt Applied
                        (Workspace.applyReplace
                            (Encode.object (( "replacement", Encode.string replacement ) :: ( "only", Encode.list identity only ) :: common model.query))
                        )
                    )
    in
    case msg of
        Typed text ->
            let
                query =
                    model.query
            in
            search { query | pattern = text }

        Replaced text ->
            let
                query =
                    model.query
            in
            search { query | mode = Replacing text }

        Switched option state ->
            let
                query =
                    model.query
            in
            search
                (case option of
                    MatchCase ->
                        { query | matchCase = state }

                    WholeWord ->
                        { query | wholeWord = state }

                    Regex ->
                        { query | regex = state }
                )

        Scoped scope text ->
            let
                query =
                    model.query
            in
            search
                (case scope of
                    Include ->
                        { query | include = text }

                    Exclude ->
                        { query | exclude = text }
                )

        Answered asked result ->
            if asked /= model.asked then
                ( model, Cmd.none )

            else
                let
                    match =
                        Decode.map7 Match
                            (Decode.field "index" Decode.int)
                            (Decode.field "line" Decode.int)
                            (Decode.field "column" Decode.int)
                            (Decode.field "before" Decode.string)
                            (Decode.field "text" Decode.string)
                            (Decode.field "after" Decode.string)
                            (Decode.oneOf [ Decode.field "replacement" Decode.string, Decode.succeed "" ])

                    hits =
                        Decode.map4 Hits
                            (Decode.field "path" Decode.string)
                            (Decode.field "count" Decode.int)
                            (Decode.oneOf [ Decode.field "version" Decode.string, Decode.succeed "" ])
                            (Decode.field "matches" (Decode.list match))

                    answer =
                        Decode.map2 (\files next -> { files = files, more = Maybe.withDefault Exhausted (Maybe.map Remaining next) })
                            (Decode.field "files" (Decode.list hits))
                            (Decode.field "next" (Decode.nullable Decode.int))

                    earlier =
                        case ( model.asking, model.results ) of
                            ( Settled, Found found ) ->
                                found.files

                            _ ->
                                []
                in
                case Result.andThen (\value -> Result.mapError Decode.errorToString (Decode.decodeValue answer value)) result of
                    Ok got ->
                        let
                            files =
                                earlier ++ got.files

                            total =
                                List.sum (List.map .count files)
                        in
                        ( { model | asking = Settled, results = Found { files = files, more = got.more } }
                        , case got.more of
                            Remaining cursor ->
                                if total < 2000 then
                                    page asked model.query cursor

                                else
                                    Cmd.none

                            Exhausted ->
                                Cmd.none
                        )

                    Err why ->
                        ( { model | asking = Settled, results = Failed (problem why) }, Cmd.none )

        Open path line column ->
            ( model, Live.attempt Opened (Teaide.openFile (Encode.object [ ( "path", Encode.string path ), ( "line", Encode.int line ), ( "column", Encode.int column ) ])) )

        Opened _ ->
            ( model, Cmd.none )

        Dismiss (OneMatch path index) ->
            ( { model | dismissed = ( path, index ) :: model.dismissed }, Cmd.none )

        Dismiss (OneFile path) ->
            ( { model | hidden = path :: model.hidden }, Cmd.none )

        Dismiss Everything ->
            ( { model | results = Idle, asked = model.asked + 1, asking = Settled }, Cmd.none )

        Replace Everything ->
            ( { model | applying = Confirming }, Cmd.none )

        Replace target ->
            apply target

        Confirm ->
            apply Everything

        Cancel ->
            ( { model | applying = Quiet }, Cmd.none )

        Applied (Ok value) ->
            let
                ( searched, command ) =
                    search model.query
            in
            ( { searched | applying = Wrote (Result.withDefault 0 (Decode.decodeValue (Decode.field "count" Decode.int) value)) }, command )

        Applied (Err why) ->
            ( { model | applying = Refused (problem why) }, Cmd.none )

        More ->
            ( { model | shown = model.shown + 200 }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        replacing =
            case model.query.mode of
                Finding ->
                    Nothing

                Replacing replacement ->
                    Just replacement

        files =
            case model.results of
                Found found ->
                    List.filterMap
                        (\hits ->
                            let
                                kept =
                                    List.filter (\match -> not (List.member ( hits.path, match.index ) model.dismissed)) hits.matches
                            in
                            if List.member hits.path model.hidden || List.isEmpty kept then
                                Nothing

                            else
                                Just { hits | matches = kept, count = hits.count - (List.length hits.matches - List.length kept) }
                        )
                        found.files

                _ ->
                    []

        total =
            List.sum (List.map .count files)

        plural count one many =
            String.fromInt count
                ++ " "
                ++ (if count == 1 then
                        one

                    else
                        many
                   )

        summary =
            case ( model.results, files ) of
                ( Found found, _ :: _ ) ->
                    (case found.more of
                        Remaining _ ->
                            String.fromInt total ++ "+ results"

                        Exhausted ->
                            plural total "result" "results"
                    )
                        ++ " in "
                        ++ plural (List.length files) "file" "files"

                _ ->
                    "Find text or a regular expression in the project's files; files git ignores are left out"

        row hits match =
            [ Widget.link (String.fromInt match.line) (Open hits.path match.line match.column)
            , Maybe.withDefault (Widget.excerpt match.before match.text match.after) (Maybe.map (\_ -> Widget.replacedExcerpt match.before match.text match.replacement match.after) replacing)
            , Widget.line
                (Maybe.withDefault [] (Maybe.map (\_ -> [ Widget.iconButton Widget.EditIcon "Replace" (Action.Tell (Replace (OneMatch hits.path match.index))) ]) replacing)
                    ++ [ Widget.iconButton Widget.CloseIcon "Dismiss" (Action.Tell (Dismiss (OneMatch hits.path match.index))) ]
                )
            ]

        group hits matches =
            Widget.column
                [ Widget.line
                    [ Widget.link hits.path (Maybe.withDefault (Open hits.path 1 1) (Maybe.map (\first -> Open hits.path first.line first.column) (List.head hits.matches)))
                    , Widget.tag Widget.Gray (String.fromInt hits.count)
                    , Widget.menu
                        (Maybe.withDefault [] (Maybe.map (\_ -> [ ( "Replace in file", Replace (OneFile hits.path) ) ]) replacing)
                            ++ [ ( "Dismiss file", Dismiss (OneFile hits.path) ) ]
                        )
                    ]
                , Widget.structuredList [] (List.map (row hits) matches)
                ]

        ( groups, left ) =
            List.foldl
                (\hits ( built, budget ) ->
                    if budget <= 0 then
                        ( built, budget )

                    else
                        ( built ++ [ group hits (List.take budget hits.matches) ], budget - List.length hits.matches )
                )
                ( [], model.shown )
                files

        results =
            case model.results of
                Idle ->
                    Widget.none

                Failed problem ->
                    Widget.notification Widget.Error
                        (if problem.code == "bad_regex" then
                            "Not a regular expression"

                         else if problem.code == "bad_glob" then
                            "Not a glob"

                         else
                            "The search failed"
                        )
                        problem.text

                Found _ ->
                    if List.isEmpty files then
                        Widget.emptyState Widget.NotFound "No results" "Nothing matches in the files searched. Try other words, switches or globs." []

                    else
                        Widget.column
                            (groups
                                ++ (if left < 0 then
                                        [ Widget.tonedButton Widget.Muted "Show more results" More ]

                                    else
                                        []
                                   )
                            )

        status =
            case ( model.asking, model.applying ) of
                ( Pending, _ ) ->
                    Widget.loading Widget.Active "Searching"

                ( _, Writing ) ->
                    Widget.loading Widget.Active "Replacing"

                ( _, Wrote count ) ->
                    Widget.notification Widget.Success "Replaced" (plural count "occurrence" "occurrences")

                ( _, Refused problem ) ->
                    Widget.notification Widget.Error
                        (if problem.code == "version_conflict" then
                            "A file changed since the preview"

                         else
                            "The replacement failed"
                        )
                        problem.text

                _ ->
                    Widget.none

        switch name option state =
            Widget.checkbox name state (Switched option)

        searched =
            Widget.column
                (if String.isEmpty model.query.pattern then
                    [ Widget.label "Search code", Widget.muted "Text or regex" ]

                 else
                    [ Widget.label model.query.pattern
                    , Widget.muted
                        (case ( model.results, files ) of
                            ( Found _, _ :: _ ) ->
                                summary

                            ( Failed _, _ ) ->
                                "The search failed"

                            _ ->
                                "No results"
                        )
                    ]
                )
    in
    Widget.liveTile { badge = Nothing, faces = [ ( Widget.Medium, [ searched ] ), ( Widget.Wide, [ searched ] ), ( Widget.Large, [ searched ] ) ] } <|
    Widget.screen "Search"
        (Widget.page
            { title = "Search"
            , subtitle = summary
            , actions =
                (case ( replacing, files ) of
                    ( Just _, _ :: _ ) ->
                        [ Widget.button "Replace all" (Replace Everything) ]

                    _ ->
                        []
                )
                    ++ (case model.results of
                            Idle ->
                                []

                            _ ->
                                [ Widget.tonedButton Widget.Muted "Clear results" (Dismiss Everything) ]
                       )
            , body =
                Widget.column
                    [ Widget.findInFiles "Search" Typed
                    , Widget.line
                        [ switch "Match case" MatchCase model.query.matchCase
                        , switch "Whole word" WholeWord model.query.wholeWord
                        , switch "Regular expression" Regex model.query.regex
                        ]
                    , Widget.replaceInFiles "Replace" Replaced
                    , Widget.line
                        [ Widget.textInput "Files to include" "src/**, *.ts" (Scoped Include)
                        , Widget.textInput "Files to exclude" "**/*.test.ts" (Scoped Exclude)
                        ]
                    , status
                    , results
                    , Widget.dialog
                        { title = "Replace all"
                        , open =
                            if model.applying == Confirming then
                                Widget.On

                            else
                                Widget.Off
                        , body = Widget.text ("Replace " ++ plural total "occurrence" "occurrences" ++ " in " ++ plural (List.length files) "file" "files" ++ "?")
                        , confirm = "Replace"
                        , onConfirm = Confirm
                        , onClose = Cancel
                        }
                    ]
            }
        )
