module QueryLab exposing (main)

import Action exposing (Action(..))
import Feed exposing (Feed)
import Json.Encode as Encode
import Live
import Terminal
import Widget


type alias Model =
    { generator : String, dialect : String, sql : String, status : Preview, reads : Int }


type Preview
    = Ready
    | Generating
    | GeneratorUnavailable


type Msg
    = Generated String
    | Dialected String
    | Written String
    | Saved String
    | Sampled
    | RunNow
    | Ran (Feed Terminal.RunCommand)
    | ReadFile String
    | Read (Feed Terminal.RunCommand)
    | RemoveOutput


main =
    Live.program
        { init = ( { generator = "caml", dialect = "mysql", sql = "", status = Ready, reads = 0 }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update msg model =
    case msg of
        Generated generator ->
            ( { model | generator = generator }, Cmd.none )

        Dialected dialect ->
            ( { model | dialect = dialect }, Cmd.none )

        Written sql ->
            ( { model | sql = sql }, Cmd.none )

        Saved sql ->
            ( { model | sql = sql }, Cmd.none )

        Sampled ->
            ( { model | sql = "SELECT id, title FROM posts WHERE author_id = @author" }, Cmd.none )

        RunNow ->
            ( { model | status = Generating }
            , Terminal.runCommandOnce (Encode.object [ ( "command", Encode.string ("sqlgg -gen " ++ model.generator ++ " -dialect " ++ model.dialect ++ " - \\\n  < query.sql") ) ]) Ran
            )

        Ran Feed.Waiting ->
            ( model, Cmd.none )

        Ran _ ->
            ( { model | status = GeneratorUnavailable }, Cmd.none )

        ReadFile path ->
            ( model, Terminal.runCommandOnce (Encode.object [ ( "command", Encode.string ("cat " ++ path) ) ]) Read )

        Read (Feed.Ready _) ->
            ( { model | reads = model.reads + 1 }, Cmd.none )

        Read _ ->
            ( model, Cmd.none )

        RemoveOutput ->
            ( model, Terminal.runCommandOnce (Encode.object [ ( "command", Encode.string "rm -f query.out" ) ]) Read )


view model =
    Widget.column
        [ Widget.paneBar
            [ Widget.iconButton Widget.PlayIcon "Run generator" (Tell RunNow)
            , Widget.iconButton Widget.ViewIcon "Read the readme" (Tell (ReadFile "README.md"))
            , Widget.iconButton Widget.DataIcon "Read the package" (Tell (ReadFile "package.json"))
            , Widget.iconButton Widget.RemoveIcon "Remove the output" (Tell RemoveOutput)
            ]
        , Widget.toolbar
            [ Widget.select "Generator" [ "caml", "cxx", "java", "xml" ] model.generator Generated
            , Widget.select "Dialect" [ "mysql", "postgresql", "sqlite", "tidb" ] model.dialect Dialected
            ]
        , Widget.columns
            [ Widget.column
                [ if String.trim model.sql == "" then
                    Widget.emptyState Widget.NoData "No SQL yet" "Write a query below, or start from a sample." [ Widget.button "Use sample query" Sampled ]

                  else
                    Widget.none
                , Widget.editableEditor "query.sql" "sql" model.sql Written Saved
                , if model.reads > 0 then
                    Widget.muted ("Read " ++ String.fromInt model.reads ++ " files")

                  else
                    Widget.none
                ]
            , case model.status of
                Ready ->
                    Widget.muted "This preview shows the QueryLab layout."

                Generating ->
                    Widget.muted "Running the generator"

                GeneratorUnavailable ->
                    Widget.notification Widget.Warning "Generator unavailable" "The preview does not include the sqlgg executable."
            ]
        ]
