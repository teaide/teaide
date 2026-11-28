module ChangeImpact exposing (main)

import Action exposing (Action(..), Ref(..))
import Feed exposing (Feed)
import Git
import Json.Encode as Encode
import Live
import Terminal
import Widget exposing (Widget)


type alias Model =
    { changes : Feed Git.GitChanges, run : Run, picked : String }


type Run
    = NotRun
    | Running
    | Ran (Feed Terminal.RunCommand)


type Msg
    = Changed (Feed Git.GitChanges)
    | Pressed (List String)
    | Answered (Feed Terminal.RunCommand)
    | Picked String


type alias Impact =
    { file : String, query : String, change : String, before : String, after : String }


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { changes = Feed.Waiting, run = NotRun, picked = "" }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Git.gitChangesLive (Encode.object []) Changed
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Changed feed ->
            ( { model | changes = feed }, Cmd.none )

        Pressed files ->
            ( { model | run = Running }
            , Terminal.runCommandOnce
                (Encode.object
                    [ ( "command"
                      , Encode.string
                            (String.join "; "
                                (List.map
                                    (\file ->
                                        "echo '@@file "
                                            ++ file
                                            ++ "'; echo @@before; git show 'HEAD:"
                                            ++ file
                                            ++ "' 2>/dev/null | _build/default/src/cli.exe -gen caml - 2>&1; echo @@after; _build/default/src/cli.exe -gen caml '"
                                            ++ file
                                            ++ "' 2>&1"
                                    )
                                    files
                                )
                            )
                      )
                    ]
                )
                Answered
            )

        Answered feed ->
            ( { model | run = Ran feed }, Cmd.none )

        Picked key ->
            ( { model | picked = key }, Cmd.none )


blocks : String -> List ( String, String )
blocks generated =
    List.filterMap
        (\chunk ->
            case String.split " :" chunk of
                name :: _ ->
                    Just ( String.trim name, "(* " ++ String.trim (String.replace "\nend" "" chunk) )

                [] ->
                    Nothing
        )
        (List.drop 1 (String.split "(* " generated))


impacts : String -> List Impact
impacts output =
    List.concatMap
        (\chunk ->
            case String.lines chunk of
                file :: _ ->
                    let
                        ( before, after ) =
                            case String.split "@@after\n" (String.join "\n" (List.drop 2 (String.lines chunk))) of
                                old :: new :: _ ->
                                    ( blocks old, blocks new )

                                _ ->
                                    ( [], [] )

                        named name pairs =
                            Maybe.withDefault "" (Maybe.map Tuple.second (List.head (List.filter (\( known, _ ) -> known == name) pairs)))

                        names =
                            List.map Tuple.first before ++ List.filter (\name -> not (List.member name (List.map Tuple.first before))) (List.map Tuple.first after)
                    in
                    List.map
                        (\name ->
                            let
                                old =
                                    named name before

                                new =
                                    named name after
                            in
                            { file = String.trim file
                            , query = name
                            , change =
                                if old == "" then
                                    "added"

                                else if new == "" then
                                    "removed"

                                else if old == new then
                                    "same"

                                else
                                    "changed"
                            , before = old
                            , after = new
                            }
                        )
                        names

                [] ->
                    []
        )
        (List.drop 1 (String.split "@@file " output))


view : Model -> Widget Msg
view model =
    case model.changes of
        Feed.Waiting ->
            Widget.skeleton 4

        Feed.Refused error ->
            Widget.notification Widget.Error "Git refused" (Feed.reason error)

        Feed.Garbled report ->
            Widget.notification Widget.Error "The answer did not fit" report

        Feed.Ready changes ->
            case List.filter (\file -> String.endsWith ".sql" file.path) changes.files of
                [] ->
                    Widget.emptyState Widget.NoData "No SQL edits" ("Nothing under " ++ changes.branch ++ " changes a .sql file, so no generated code changes.") []

                files ->
                    impact model (List.map .path files)


impact : Model -> List String -> Widget Msg
impact model files =
    let
        found =
            case model.run of
                Ran (Feed.Ready answer) ->
                    List.filter (\one -> one.change /= "same") (impacts answer.output)

                _ ->
                    []

        tone change =
            case change of
                "changed" ->
                    Widget.tag Widget.Blue "changed"

                "added" ->
                    Widget.tag Widget.Green "added"

                _ ->
                    Widget.tag Widget.Red "removed"

        picked =
            List.head (List.filter (\one -> one.file ++ "#" ++ one.query == model.picked) found)
    in
    Widget.column
        ([ Widget.line [ Widget.button "Compute impact" (Pressed files), Widget.muted (String.fromInt (List.length files) ++ " edited .sql files") ]
         , Widget.keyedTable [ "File", "State" ] (List.map (\file -> ( file, [ Widget.act (Open (File file)) file, Widget.tag Widget.Gray "edited" ] )) files)
         ]
            ++ (case model.run of
                    NotRun ->
                        []

                    Running ->
                        [ Widget.loading Widget.Active "Generating before and after…" ]

                    Ran (Feed.Ready _) ->
                        case found of
                            [] ->
                                [ Widget.emptyState Widget.NoData "No generated code changes" "The edits keep every query's generated code as it was." [] ]

                            _ ->
                                [ Widget.panel (String.fromInt (List.length found) ++ " queries change")
                                    [ Widget.keyedTable [ "Query", "Change", "File" ]
                                        (List.map (\one -> ( one.file ++ "#" ++ one.query, [ Widget.link one.query (Picked (one.file ++ "#" ++ one.query)), tone one.change, Widget.muted one.file ] )) found)
                                    ]
                                ]

                    Ran (Feed.Refused error) ->
                        [ Widget.notification Widget.Error "The terminal did not run it" (Feed.reason error) ]

                    Ran (Feed.Garbled report) ->
                        [ Widget.notification Widget.Error "The answer did not fit" report ]

                    Ran Feed.Waiting ->
                        [ Widget.loading Widget.Active "Generating before and after…" ]
               )
            ++ Maybe.withDefault [] (Maybe.map (\one -> [ Widget.panel ("Generated " ++ one.query) [ Widget.codeDiff (one.file ++ ".ml") "ocaml" one.before one.after ] ]) picked)
        )
