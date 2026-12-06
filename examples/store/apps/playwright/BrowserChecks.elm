module BrowserChecks exposing (main)

{-| Playwright: opens a page in a headless browser through the Playwright MCP server the app brings, shows its screenshot and accessibility snapshot, and runs a short scripted check (open, click, fill, see) with the step that failed. Its home widget is the last check, passed or failed, with a thumbnail.
-}

import Agent
import Canvas
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Playwright
import Widget exposing (Widget)


{-| One step of a check, as a line of its script says it.
-}
type Step
    = Open String
    | Click String
    | Fill String String
    | See String


{-| What the browser showed last: the page's address and title, its screenshot, and its accessibility snapshot.
-}
type alias Look =
    { url : String, title : String, picture : Maybe String, snapshot : String }


{-| Where the check stands.
-}
type Check
    = Unwritten
    | Unreadable Int String
    | Running (List Step)
    | Passed (List Step)
    | Failed (List Step) Int String


{-| Where the browser stands.
-}
type Browser
    = Idle
    | Opening String
    | Looking
    | Shown Look
    | Broken String


type alias Model =
    { check : Check, browser : Browser }


type Msg
    = Go String
    | Run String
    | Again
    | Went (Result String Decode.Value)
    | Checked (Result ( Int, String ) Decode.Value)
    | Looked (Result String Look)


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { check = Unwritten, browser = Idle }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


performed : Step -> Agent.Task String Decode.Value
performed step =
    let
        located target =
            if (String.startsWith "e" target && String.length target > 1 && String.all Char.isDigit (String.dropLeft 1 target)) || List.any (\mark -> String.startsWith mark target) [ "#", ".", "[", "/" ] || String.contains "=" target || String.contains "(" target then
                target

            else
                "text=\"" ++ target ++ "\""

        aimed target =
            [ ( "element", Encode.string target ), ( "target", Encode.string (located target) ) ]

        plain why =
            let
                told =
                    Result.withDefault why (Decode.decodeString (Decode.field "text" Decode.string) why)

                cut =
                    Maybe.withDefault told (List.head (String.split "Call log:" told))
            in
            String.trim (String.replace "### Error" "" (Maybe.withDefault cut (List.head (List.reverse (String.split "Error: " cut)))))
    in
    Agent.mapErr plain
        (case step of
            Open url ->
                Playwright.browserNavigate (Encode.object [ ( "url", Encode.string url ) ])

            Click target ->
                Playwright.browserClick (Encode.object (aimed target))

            Fill target typed ->
                Playwright.browserType (Encode.object (( "text", Encode.string typed ) :: aimed target))

            See words ->
                Playwright.browserWaitFor (Encode.object [ ( "text", Encode.string words ), ( "time", Encode.int 5 ) ])
        )


look : Agent.Task String Look
look =
    let
        text =
            Decode.oneOf [ Decode.string, Decode.field "text" Decode.string ]

        picture =
            Decode.oneOf
                [ Decode.field "images" (Decode.index 0 (Decode.map2 (\kind data -> Just ("data:" ++ kind ++ ";base64," ++ data)) (Decode.field "mimeType" Decode.string) (Decode.field "data" Decode.string)))
                , Decode.succeed Nothing
                ]

        after prefix said_ =
            Maybe.withDefault "" (List.head (List.filterMap (\line -> if String.startsWith prefix (String.trim line) then Just (String.trim (String.dropLeft (String.length prefix) (String.trim line))) else Nothing) (String.lines said_)))

        snapshotOf said_ =
            case String.split "```yaml" said_ of
                _ :: inside :: _ ->
                    String.trim (Maybe.withDefault inside (List.head (String.split "```" inside)))

                _ ->
                    String.trim said_

        decoded decoder value =
            Result.mapError Decode.errorToString (Decode.decodeValue decoder value)
    in
    Playwright.browserTakeScreenshot (Encode.object [ ( "type", Encode.string "jpeg" ), ( "scale", Encode.string "css" ) ])
        |> Agent.andThen
            (\shot ->
                Playwright.browserSnapshot (Encode.object [])
                    |> Agent.andThen
                        (\snapshot ->
                            Agent.fromResult
                                (Result.map2
                                    (\shown said_ -> { url = after "- Page URL:" said_, title = after "- Page Title:" said_, picture = shown, snapshot = snapshotOf said_ })
                                    (decoded picture shot)
                                    (decoded text snapshot)
                                )
                        )
            )


checked : List Step -> Agent.Task ( Int, String ) Decode.Value
checked steps =
    List.foldl
        (\( at, step ) before -> before |> Agent.andThen (\_ -> Agent.mapErr (\why -> ( at, why )) (performed step)))
        (Agent.succeed Encode.null)
        (List.indexedMap Tuple.pair steps)


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        parsed : String -> Result ( Int, String ) (List Step)
        parsed script =
            let
                line ( number, text ) =
                    case String.words text of
                        [] ->
                            Ok Nothing

                        verb :: _ ->
                            let
                                rest =
                                    String.trim (String.dropLeft (String.length verb) (String.trim text))
                            in
                            case ( String.toLower verb, rest ) of
                                ( _, "" ) ->
                                    Err ( number, "“" ++ verb ++ "” needs what it acts on" )

                                ( "open", url ) ->
                                    Ok (Just (Open url))

                                ( "click", target ) ->
                                    Ok (Just (Click target))

                                ( "see", words ) ->
                                    Ok (Just (See words))

                                ( "fill", target ) ->
                                    case String.split " with " target of
                                        [ into, typed ] ->
                                            Ok (Just (Fill (String.trim into) typed))

                                        _ ->
                                            Err ( number, "fill needs “fill <where> with <text>”" )

                                _ ->
                                    Err ( number, "“" ++ verb ++ "” is not a step: use open, click, fill or see" )
            in
            List.foldr
                (\numbered kept ->
                    Result.andThen (\steps -> Result.map (\found -> Maybe.withDefault steps (Maybe.map (\step -> step :: steps) found)) (line numbered)) kept
                )
                (Ok [])
                (List.indexedMap (\at text -> ( at + 1, text )) (String.lines script))
                |> Result.andThen
                    (\steps ->
                        case steps of
                            [] ->
                                Err ( 1, "write at least one step" )

                            _ ->
                                Ok steps
                    )
    in
    case msg of
        Go typed ->
            case String.trim typed of
                "" ->
                    ( model, Cmd.none )

                url ->
                    ( { model | browser = Opening url }, Live.attempt Went (performed (Open url)) )

        Run script ->
            case parsed script of
                Err ( number, why ) ->
                    ( { model | check = Unreadable number why }, Cmd.none )

                Ok steps ->
                    ( { model | check = Running steps, browser = Looking }, Live.attempt Checked (checked steps) )

        Again ->
            case model.check of
                Passed steps ->
                    ( { model | check = Running steps, browser = Looking }, Live.attempt Checked (checked steps) )

                Failed steps _ _ ->
                    ( { model | check = Running steps, browser = Looking }, Live.attempt Checked (checked steps) )

                Unwritten ->
                    ( model, Cmd.none )

                Unreadable _ _ ->
                    ( model, Cmd.none )

                Running _ ->
                    ( model, Cmd.none )

        Went (Ok _) ->
            ( { model | browser = Looking }, Live.attempt Looked look )

        Went (Err why) ->
            ( { model | browser = Broken why }, Cmd.none )

        Checked result ->
            case model.check of
                Running steps ->
                    ( { model
                        | check =
                            case result of
                                Ok _ ->
                                    Passed steps

                                Err ( at, why ) ->
                                    Failed steps at why
                      }
                    , Live.attempt Looked look
                    )

                _ ->
                    ( model, Cmd.none )

        Looked (Ok seen) ->
            ( { model | browser = Shown seen }, Cmd.none )

        Looked (Err why) ->
            ( { model | browser = Broken why }, Cmd.none )


view : Model -> Widget Msg
view model =
    let
        said : Step -> String
        said step =
            case step of
                Open url ->
                    "open " ++ url

                Click target ->
                    "click " ++ target

                Fill target typed ->
                    "fill " ++ target ++ " with " ++ typed

                See words ->
                    "see " ++ words

        thumbnail : Look -> List (Widget Msg)
        thumbnail seen =
            case seen.picture of
                Just source ->
                    [ Widget.drawing (Canvas.draw { width = 1280, height = 800 } [ Canvas.Image { x = 0, y = 0, width = 1280, height = 800, source = source } ]) ]

                Nothing ->
                    []

        verdict : Check -> List (Widget Msg)
        verdict check =
            case check of
                Unwritten ->
                    [ Widget.muted "No check yet: write its steps below and press ⌘↵." ]

                Unreadable number why ->
                    [ Widget.notification Widget.Error ("Line " ++ String.fromInt number ++ " is not a step") why ]

                Running steps ->
                    [ Widget.loading Widget.Active ("Running " ++ String.fromInt (List.length steps) ++ " steps…")
                    , Widget.steps (List.map (\step -> ( said step, Widget.Incomplete )) steps)
                    ]

                Passed steps ->
                    [ Widget.notification Widget.Success "Check passed" (String.fromInt (List.length steps) ++ " steps, every one as written")
                    , Widget.steps (List.map (\step -> ( said step, Widget.Complete )) steps)
                    ]

                Failed steps at why ->
                    [ Widget.notification Widget.Error ("Check failed at step " ++ String.fromInt (at + 1)) why
                    , Widget.steps
                        (List.indexedMap
                            (\index step ->
                                ( said step
                                , if index < at then
                                    Widget.Complete

                                  else if index == at then
                                    Widget.Invalid

                                  else
                                    Widget.Incomplete
                                )
                            )
                            steps
                        )
                    ]

        face : Model -> List (Widget Msg)
        face model =
            let
                shown =
                    case model.browser of
                        Shown seen ->
                            thumbnail seen

                        _ ->
                            []
            in
            case model.check of
                Passed steps ->
                    Widget.toned Widget.Good "Last check passed" :: Widget.muted (String.fromInt (List.length steps) ++ " steps") :: shown

                Failed steps at _ ->
                    Widget.toned Widget.Danger "Last check failed" :: Widget.muted ("at step " ++ String.fromInt (at + 1) ++ " of " ++ String.fromInt (List.length steps)) :: shown

                Running _ ->
                    [ Widget.loading Widget.Active "Checking…" ]

                Unwritten ->
                    [ Widget.label "Playwright", Widget.muted "No check yet" ]

                Unreadable _ _ ->
                    [ Widget.label "Playwright", Widget.muted "The check does not read" ]

        browser =
            case model.browser of
                Idle ->
                    [ Widget.emptyState Widget.NoData "No page open" "Type an address above, or run a check, to see the page here." [] ]

                Opening url ->
                    [ Widget.loading Widget.Active ("Opening " ++ url ++ "…") ]

                Looking ->
                    [ Widget.loading Widget.Active "Looking at the page…" ]

                Broken why ->
                    [ Widget.notification Widget.Error "The browser could not do it" why ]

                Shown seen ->
                    [ Widget.keyValue [ ( "Page", seen.title ), ( "Address", seen.url ) ]
                    , Widget.tabs
                        [ ( "Screenshot", Widget.column (thumbnail seen) )
                        , ( "Accessibility snapshot", Widget.code seen.snapshot )
                        ]
                    ]
    in
    Widget.liveTile
        { badge = Nothing
        , faces =
            [ ( Widget.Small, List.take 1 (face model) )
            , ( Widget.Medium, List.take 2 (face model) )
            , ( Widget.Wide, face model )
            , ( Widget.Large, face model )
            ]
        }
        (Widget.panel "Playwright"
            [ Widget.field "Open an address, such as http://localhost:3000 ↵" Go
            , Widget.heading "Check"
            , Widget.textArea "Steps, one a line: open <address>, click <element>, fill <element> with <text>, see <text>. ⌘↵ runs it." Run
            , Widget.toolbar
                (case model.check of
                    Passed _ ->
                        [ Widget.button "Run again" Again ]

                    Failed _ _ _ ->
                        [ Widget.button "Run again" Again ]

                    _ ->
                        []
                )
            , Widget.column (verdict model.check)
            , Widget.heading "Page"
            , Widget.column browser
            ]
        )
