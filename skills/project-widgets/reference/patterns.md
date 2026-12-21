# Patterns for data widgets

Annotated recipes the widget maker follows for a widget over the project's data. Each is a whole Carbon pattern:
copy the shape, fill in the real data, keep the comments' rules. Imports they use:
`import Action exposing (Action(..), Ref(..))`, `import Feed exposing (Feed)`, `import Json.Encode as Encode`.

## A table with a toolbar

The toolbar sits right above the rows it scopes: the filter the person types, one choice, and the count of what is
shown. The table names the thing in its first column; the rest are short facts.

```elm
catalog : Model -> List Query -> Widget Msg
catalog model queries =
    let
        shown =
            List.filter (\query -> String.contains (String.toLower model.filter) (String.toLower query.name)) queries
    in
    Widget.column
        [ Widget.toolbar
            [ Widget.search "Filter by name" Filtered -- narrows as the person types, no button
            , Widget.select "Kind" [ "All", "Select", "Insert", "Update", "Delete" ] model.kind PickedKind
            , Widget.muted (String.fromInt (List.length shown) ++ " of " ++ String.fromInt (List.length queries) ++ " queries")
            ]
        , case shown of
            [] ->
                -- a filter that finds nothing says so and offers the way back
                Widget.emptyState Widget.NotFound "No query matches" ("Nothing is named like \"" ++ model.filter ++ "\".") [ Widget.act (Tell Cleared) "Clear the filter" ]

            _ ->
                Widget.keyedTable [ "Query", "Parameters", "Where" ] -- 3 columns, the identifier first
                    (List.map
                        (\query ->
                            ( query.file ++ ":" ++ String.fromInt query.line -- a key that stays when rows move
                            , [ Widget.text query.name
                              , Widget.muted (String.join ", " query.params)
                              , Widget.act (Open (Line query.file query.line)) (query.file ++ ":" ++ String.fromInt query.line)
                              ]
                            )
                        )
                        (List.take 50 shown)
                    )
        ]
```

More than 50 rows: `Widget.pagination { page = model.page, size = 50, total = List.length shown } Paged` under the
table. Never more than four columns: the fifth fact goes to the detail of the picked row (`Widget.masterDetail`).

## Every state of a source

One function draws a Feed's four states, so no state is forgotten. The loading skeleton has as many lines as the
content will, so nothing jumps when the data lands. An error says what happened in its title and what to do in its
text, and folds the raw detail away, however long it is.

```elm
fed : String -> Feed a -> (a -> Widget Msg) -> Widget Msg
fed what feed ready =
    case feed of
        Feed.Waiting ->
            Widget.skeleton 6

        Feed.Refused error ->
            Widget.callout Widget.Error
                ("Could not read " ++ what)
                [ Widget.text "Check that the integration is on, then refresh."
                , Widget.details "Details" (Widget.code (Feed.reason error))
                ]

        Feed.Garbled report ->
            Widget.callout Widget.Error ("The answer for " ++ what ++ " did not fit") [ Widget.details "Details" (Widget.code report) ]

        Feed.Ready answer ->
            ready answer
```

- **Empty** is not an error: `Widget.emptyState Widget.NoData "No tests yet" "Add a file under test/ to see it here." [ action ]`,
  one line of text, at most one action, no illustration in a pane.
- **Partial**: draw what came and say what did not, in one muted line above it ("Git did not answer; showing the
  files only.").
- **A command's run**: before the first run, a muted line saying what pressing Run will do; while it runs,
  `Widget.loading Widget.Active "Running cli.exe…"` in place of the result, the old result kept below it; after, the
  exit code as a tag and the output.
- **A failed command** shows its exit code and the first error line in the callout's title, the whole output under
  `Widget.details "Output"`, never hundreds of lines in the open.

## A figure from an untyped answer

Most vendors' MCP servers declare no answer type, so their calls hand `update` a `Decode.Value`. Decode only the
fields you draw, with `Feed.decode`, by the shape the tool's doc shows as its example answer, or by the shapes below;
never a field neither shows. Ask the person's own names (datasources, metrics, labels) of the server first, and put
each query in a muted line under its figure. Grafana's server (mcp-grafana) answers:

- `listDatasources`: `{ "datasources": [ { "uid": "P1809F7CD0C75ACF3", "name": "Prometheus", "type": "prometheus", … } ], "total": 1, "hasMore": false }`;
- `queryPrometheus` with `"queryType": "instant"`: `{ "data": [ { "metric": { "job": "api" }, "value": [ 1766217600, "0.012" ] } ], "exploreUrl": "…" }`,
  and with `"range"`: `"values": [ [ 1766217600, "0.012" ], … ]` in place of `"value"`;
- `listPrometheusMetricNames`: the names as a list of strings.

```elm
type alias Model =
    { sources : Feed (List String), errors : Feed (List Float) }


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Grafana.listDatasourcesFeed (Encode.object [ ( "type", Encode.string "prometheus" ) ]) GotSources
            :: (case model.sources of
                    Feed.Ready (uid :: _) ->
                        [ Grafana.queryPrometheusFeed
                            (Encode.object
                                [ ( "datasourceUid", Encode.string uid ) -- every query names its datasource
                                , ( "expr", Encode.string errorRate ) -- metric names from listPrometheusMetricNames, never guessed
                                , ( "queryType", Encode.string "instant" )
                                , ( "endTime", Encode.string "now" )
                                ]
                            )
                            GotErrors
                        ]

                    _ ->
                        []
               )
        )


latest : Decode.Decoder (List Float)
latest =
    Decode.field "data"
        (Decode.list
            (Decode.field "value" (Decode.index 1 Decode.string)
                |> Decode.andThen (\text -> String.toFloat text |> Maybe.map Decode.succeed |> Maybe.withDefault (Decode.fail ("not a number: " ++ text)))
            )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotSources value ->
            ( { model | sources = Feed.decode (Decode.field "datasources" (Decode.list (Decode.field "uid" Decode.string))) value }, Cmd.none )

        GotErrors value ->
            ( { model | errors = Feed.decode latest value }, Cmd.none )


errors : List Float -> Widget Msg
errors series =
    case series of
        [] ->
            -- no series matched: say so, it is not an error
            Widget.emptyState Widget.NoData "No 5xx series" "The query matched no series in this datasource." []

        rate :: _ ->
            Widget.column
                [ Widget.tonedStat (if rate > 1 then Widget.Danger else Widget.Good) "5xx per second" (String.fromFloat rate)
                , Widget.muted errorRate
                ]
```

Draw `model.errors` with `fed` from "Every state of a source", and `Feed.Ready []` of the sources as an empty state
("No Prometheus datasource in this Grafana").

## A code pane

Generated code, output and signatures read in the editor's own type, with the language and the facts of the run in
one line above it, and a copy action. The pane scrolls itself; never cut code to fit.

```elm
generated : String -> Terminal.RunCommand -> Widget Msg
generated language answer =
    Widget.column
        [ Widget.line
            [ Widget.tag Widget.Gray language
            , if answer.exitCode == 0 then Widget.tag Widget.Green "exit 0" else Widget.tag Widget.Red ("exit " ++ String.fromInt answer.exitCode)
            , Widget.muted (String.fromInt answer.durationMs ++ " ms")
            , Widget.copy "Copy" answer.output
            ]
        , Widget.editor ("generated." ++ language) language answer.output -- read-only, highlighted, line numbers
        ]
```

`Widget.code text` for a short output or a signature; `Widget.codeDiff path "xml" expected actual` for expected
against actual, never two code panes the person must compare by eye.

## A split view

Input on the left, its result on the right, in panes the person resizes; in a dock the shell stacks them. Each pane
has a key, so the person's sizes are kept.

```elm
lab : Model -> Widget Msg
lab model =
    Widget.split "lab"
        Widget.Across
        [ { key = "input", extent = Widget.Share 1, least = 240, most = Nothing, body = Widget.editableEditor model.path model.language model.input Edited Saved }
        , { key = "result", extent = Widget.Share 1, least = 280, most = Nothing, body = result model }
        ]
```

The run is the pane's own action: `Widget.paneBar [ Widget.iconButton Widget.PlayIcon "Run" (Tell Run) ]`, or the one
primary `Widget.button "Run" Run` at the top of the result; ⌘S in the editor can run it too (`Saved`).

## Dense rows

For things with a state (tests, files, agents), the IDE row beats a table: icon, title, a second line, a fact at the
right.

```elm
Widget.row
    { icon = Just (if test.passed then Widget.SuccessIcon else Widget.FailureIcon)
    , title = test.name
    , detail = test.file
    , meta = String.fromInt test.ms ++ " ms"
    , pick = if model.picked == test.name then Widget.Picked else Widget.Unpicked
    , run = Just (Tell (Picked test.name))
    }
```

A row that is a participant (an agent, a person) leads with its face instead: Carbon's avatar in the participant's
colour, its state a badge on it. Give each participant of one list its own colour (cyan, teal, magenta, purple; never
red, yellow or green, which mean a status).

```elm
Widget.participant
    { name = agent.title
    , color = Widget.Teal
    , state = Widget.RunningIcon
    , detail = "Running · Reading lib/db.ts"
    , meta = "12.4k"
    , pick = Widget.Unpicked
    , run = Just (Tell (Picked agent.id))
    }
```

## A live tile face

Every widget wraps its body in a live tile, so the Live tiles start screen shows its first fact. Small is one figure
with its word; Medium adds the one line that explains it; the badge counts only what waits for the person.

```elm
view : Model -> Widget Msg
view model =
    Widget.liveTile
        { badge = if failed model > 0 then Just (failed model) else Nothing
        , faces =
            [ ( Widget.Small, [ Widget.tonedStat (if failed model > 0 then Widget.Danger else Widget.Good) "failing" (String.fromInt (failed model)) ] )
            , ( Widget.Medium
              , [ Widget.tonedStat (if failed model > 0 then Widget.Danger else Widget.Good) "failing" (String.fromInt (failed model))
                , Widget.muted (String.fromInt (passed model) ++ " pass · last run " ++ model.ranAgo)
                ]
              )
            ]
        }
        (body model)
```

Before any data, the face says what it is and what opens it ("Regression board", "Open to run"), never zeros that
read as a result.
