module PostgresQuery exposing (main)

import Auto
import Feed
import Json.Decode
import Json.Encode
import Live
import Postgres
import Widget


{-| What the last statement has given so far.
-}
type Answer
    = NotRun
    | Asking String
    | Answered String Json.Decode.Value
    | Refused String String


type alias Model =
    { answer : Answer, explained : Maybe String, plan : Feed.Feed Json.Decode.Value, history : List String }


type Msg
    = Run String
    | Ran String (Result String Json.Decode.Value)
    | Explain String
    | GotPlan Json.Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { answer = NotRun, explained = Nothing, plan = Feed.Waiting, history = [] }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                model.explained
                    |> Maybe.map (\sql -> Postgres.getQueryPlanFeed (Json.Encode.object [ ( "query", Json.Encode.string sql ) ]) GotPlan)
                    |> Maybe.withDefault Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Run sql ->
            if String.isEmpty (String.trim sql) then
                ( model, Cmd.none )

            else
                ( { model | answer = Asking sql, explained = Nothing }, Live.attempt (Ran sql) (Postgres.executeSql (Json.Encode.object [ ( "sql", Json.Encode.string sql ) ])) )

        Ran sql (Ok value) ->
            ( { model | answer = Answered sql value, history = sql :: List.filter (\earlier -> earlier /= sql) model.history |> List.take 6 }, Cmd.none )

        Ran sql (Err why) ->
            ( { model | answer = Refused sql why }, Cmd.none )

        Explain sql ->
            ( { model | explained = Just sql, plan = Feed.Waiting }, Cmd.none )

        GotPlan value ->
            ( { model | plan = Feed.decode (Json.Decode.oneOf [ Json.Decode.index 0 (Json.Decode.at [ "QUERY PLAN" ] (Json.Decode.index 0 (Json.Decode.field "Plan" Json.Decode.value))), Json.Decode.at [ "QUERY PLAN" ] (Json.Decode.index 0 (Json.Decode.field "Plan" Json.Decode.value)) ]) value }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        ran sql =
            Widget.toolbar [ Widget.code sql, Widget.button "Run again" (Run sql), Widget.button "Explain" (Explain sql) ]

        answer =
            case model.answer of
                NotRun ->
                    [ Widget.muted "⌘↵ runs the statement. On a live database every statement asks for your consent." ]

                Asking sql ->
                    [ Widget.code sql, Widget.loading Widget.Active "Running: waiting for the database (or your confirmation)" ]

                Refused sql why ->
                    [ ran sql, Widget.notification Widget.Error "The statement failed" why ]

                Answered sql value ->
                    [ ran sql
                    , case Json.Decode.decodeValue (Json.Decode.oneOf [ Json.Decode.null 0, Json.Decode.list (Json.Decode.succeed ()) |> Json.Decode.map List.length, Json.Decode.succeed 1 ]) value of
                        Ok 0 ->
                            Widget.notification Widget.Success "Done" "The statement returned no rows"

                        _ ->
                            Auto.view value
                    ]

        plan =
            case ( model.explained, model.plan ) of
                ( Just _, Feed.Ready value ) ->
                    [ Widget.card "Query plan" (Auto.view value) [] ]

                ( Just _, Feed.Waiting ) ->
                    [ Widget.skeleton 3 ]

                ( Just _, Feed.Refused error ) ->
                    [ Widget.notification Widget.Error "No plan" (Json.Encode.encode 0 error) ]

                ( Just _, Feed.Garbled report ) ->
                    [ Widget.notification Widget.Error "The plan did not fit" report ]

                ( Nothing, _ ) ->
                    []
    in
    Widget.panel "SQL editor"
        ([ Widget.textArea "SELECT * FROM posts WHERE author_id = '…'" Run ]
            ++ answer
            ++ plan
            ++ (if List.isEmpty model.history then
                    []

                else
                    [ Widget.list "Recent statements" (List.map (\sql -> Widget.link sql (Run sql)) model.history) ]
               )
        )
