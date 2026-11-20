module Requests exposing (main)

import Dict exposing (Dict)
import Feed exposing (Feed(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Terminal
import Widget


{-| A long-running process of the project and whether it still runs.
-}
type alias Process =
    { name : String, state : String }


{-| What Dream.logger printed about one request: its line, then how it ended.
-}
type alias Logged =
    { id : String, time : String, request : String, outcome : Maybe String }


{-| Whose log the widget follows: the first running process, or the one the person picked.
-}
type Following
    = First
    | Picked String


type Model
    = Model { processes : Feed (List Process), following : Following, lines : Feed (List String) }


type Msg
    = GotProcesses Decode.Value
    | GotLines Decode.Value
    | Follow String


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { processes = Waiting, following = First, lines = Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Terminal.listProcessesFeed (Encode.object []) GotProcesses
                        :: List.map (\name -> Terminal.processLogsFeed (Encode.object [ ( "name", Encode.string name ), ( "tail", Encode.int 400 ) ]) GotLines) (Maybe.withDefault [] (Maybe.map List.singleton (followed model)))
                    )
        }


followed : Model -> Maybe String
followed (Model model) =
    case model.following of
        Picked name ->
            Just name

        First ->
            Feed.withDefault [] model.processes
                |> List.sortBy (\process -> if process.state == "running" then 0 else 1)
                |> List.head
                |> Maybe.map .name


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotProcesses value ->
            let
                process =
                    Decode.map2 Process (Decode.field "name" Decode.string) (Decode.field "state" Decode.string)
            in
            ( Model { model | processes = Feed.decode (Decode.field "processes" (Decode.list process)) value }, Cmd.none )

        GotLines value ->
            ( Model { model | lines = Feed.decode (Decode.field "lines" (Decode.list Decode.string)) value }, Cmd.none )

        Follow name ->
            ( Model { model | following = Picked name, lines = Waiting }, Cmd.none )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        logged lines =
            let
                read line found =
                    case String.indexes "REQ " line of
                        at :: _ ->
                            case String.words (String.dropLeft (at + 4) line) of
                                id :: first :: rest ->
                                    let
                                        time =
                                            List.head (String.words line)
                                                |> Maybe.map (\stamp -> String.left 8 (Maybe.withDefault stamp (List.head (List.drop 1 (String.split "T" stamp)))))
                                                |> Maybe.withDefault ""
                                    in
                                    case String.toInt first of
                                        Just _ ->
                                            Dict.update id (Maybe.map (\entry -> { entry | outcome = Just (String.join " " (first :: rest)) })) found

                                        Nothing ->
                                            Dict.insert id { id = id, time = time, request = String.join " " (first :: List.take 1 rest), outcome = Nothing } found

                                _ ->
                                    found

                        [] ->
                            found
            in
            List.foldl read Dict.empty lines
                |> Dict.values
                |> List.sortBy (\entry -> Maybe.withDefault 0 (String.toInt entry.id))

        body name lines =
            case logged lines of
                [] ->
                    Widget.column
                        [ Widget.emptyState Widget.NoData "No requests yet" ("Send a request to " ++ name ++ "; Dream.logger prints a line for each.") []
                        , case List.reverse (List.take 8 (List.reverse lines)) of
                            [] ->
                                Widget.none

                            last ->
                                Widget.details "Last output" (Widget.editor name "" (String.join "\n" last))
                        ]

                entries ->
                    Widget.table [ "#", "When", "Request", "Answer" ]
                        (List.map
                            (\entry ->
                                [ Widget.text entry.id
                                , Widget.muted entry.time
                                , Widget.code entry.request
                                , case entry.outcome of
                                    Just outcome ->
                                        Widget.tag
                                            (if String.startsWith "2" outcome then
                                                Widget.Green

                                             else if String.startsWith "5" outcome then
                                                Widget.Red

                                             else
                                                Widget.Magenta
                                            )
                                            outcome

                                    Nothing ->
                                        Widget.tag Widget.Blue "in flight"
                                ]
                            )
                            (List.reverse (List.take 50 (List.reverse entries)))
                        )
    in
    Widget.panel "Requests"
        [ case ( model.processes, followed (Model model) ) of
            ( Waiting, _ ) ->
                Widget.skeleton 4

            ( Ready [], _ ) ->
                Widget.emptyState Widget.NoData "No app is running" "Start an example app in the Playground; its requests appear here." []

            ( Ready processes, Just name ) ->
                Widget.column
                    [ Widget.dropdown "Process" (List.map .name processes) name Follow
                    , case model.lines of
                        Waiting ->
                            Widget.skeleton 4

                        Ready lines ->
                            body name lines

                        Refused error ->
                            Widget.notification Widget.Error "The log did not open" (Encode.encode 0 error)

                        Garbled report ->
                            Widget.notification Widget.Error "The log did not read" report
                    ]

            ( Ready _, Nothing ) ->
                Widget.emptyState Widget.NoData "No app is running" "Start an example app in the Playground; its requests appear here." []

            ( Refused error, _ ) ->
                Widget.notification Widget.Error "The processes were not listed" (Encode.encode 0 error)

            ( Garbled report, _ ) ->
                Widget.notification Widget.Error "The processes did not read" report
        ]
