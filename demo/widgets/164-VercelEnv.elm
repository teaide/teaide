module VercelEnv exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Vercel
import Widget


type Target
    = Production
    | Preview


{-| How Vercel keeps a value: never shown, encrypted, plain or set by Vercel.
-}
type Secrecy
    = Sensitive
    | Encrypted
    | Plain
    | System


type alias Env =
    { key : String, secrecy : Secrecy, targets : List Target, value : Maybe String }


type alias Draft =
    { key : String, value : String, production : Widget.Switch, preview : Widget.Switch }


{-| The variable the person saved and how it ended.
-}
type Step
    = Idle
    | Saving String
    | Saved String
    | Denied String String


type alias Model =
    { team : Maybe String, projects : Feed.Feed (List String), picked : Maybe String, envs : Feed.Feed (List Env), draft : Draft, step : Step }


type Msg
    = GotTeam Json.Decode.Value
    | GotProjects Json.Decode.Value
    | GotEnvs Json.Decode.Value
    | Pick String
    | TypeKey String
    | TypeValue String
    | Toggle Target Widget.Switch
    | Save
    | Stored String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init =
            ( { team = Nothing, projects = Feed.Waiting, picked = Nothing, envs = Feed.Waiting, draft = { key = "", value = "", production = Widget.On, preview = Widget.On }, step = Idle }
            , Cmd.none
            )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


project : Model -> Maybe String
project model =
    case model.picked of
        Just name ->
            Just name

        Nothing ->
            List.head (Feed.withDefault [] model.projects)


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        reading team =
            let
                teamed pairs =
                    Json.Encode.object (( "teamId", Json.Encode.string team ) :: pairs)
            in
            Vercel.listProjectsFeed (teamed []) GotProjects
                :: (project model |> Maybe.map (\name -> [ Vercel.filterProjectEnvsFeed (teamed [ ( "idOrName", Json.Encode.string name ) ]) GotEnvs ]) |> Maybe.withDefault [])
    in
    Sub.batch (Vercel.listTeamsFeed (Json.Encode.object []) GotTeam :: (model.team |> Maybe.map reading |> Maybe.withDefault []))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        draft =
            model.draft
    in
    case msg of
        GotTeam value ->
            ( { model | team = Json.Decode.decodeValue (Json.Decode.field "teams" (Json.Decode.index 0 (Json.Decode.field "id" Json.Decode.string))) value |> Result.toMaybe }, Cmd.none )

        GotProjects value ->
            ( { model | projects = Feed.decode (Json.Decode.field "projects" (Json.Decode.list (Json.Decode.field "name" Json.Decode.string))) value }, Cmd.none )

        GotEnvs value ->
            ( { model
                | envs =
                    Feed.decode
                        (Json.Decode.field "envs"
                            (Json.Decode.list
                                (Json.Decode.map4 Env
                                    (Json.Decode.field "key" Json.Decode.string)
                                    (Json.Decode.oneOf [ Json.Decode.field "type" Json.Decode.string, Json.Decode.succeed "encrypted" ]
                                        |> Json.Decode.map
                                            (\kind ->
                                                case kind of
                                                    "sensitive" ->
                                                        Sensitive

                                                    "plain" ->
                                                        Plain

                                                    "system" ->
                                                        System

                                                    _ ->
                                                        Encrypted
                                            )
                                    )
                                    (Json.Decode.oneOf [ Json.Decode.field "target" (Json.Decode.list Json.Decode.string), Json.Decode.succeed [] ]
                                        |> Json.Decode.map
                                            (List.filterMap
                                                (\target ->
                                                    case target of
                                                        "production" ->
                                                            Just Production

                                                        "preview" ->
                                                            Just Preview

                                                        _ ->
                                                            Nothing
                                                )
                                            )
                                    )
                                    (Json.Decode.maybe (Json.Decode.field "value" Json.Decode.string))
                                )
                            )
                        )
                        value
              }
            , Cmd.none
            )

        Pick name ->
            ( { model | picked = Just name, envs = Feed.Waiting, step = Idle }, Cmd.none )

        TypeKey key ->
            ( { model | draft = { draft | key = key } }, Cmd.none )

        TypeValue value ->
            ( { model | draft = { draft | value = value } }, Cmd.none )

        Toggle Production state ->
            ( { model | draft = { draft | production = state } }, Cmd.none )

        Toggle Preview state ->
            ( { model | draft = { draft | preview = state } }, Cmd.none )

        Save ->
            case project model of
                Just name ->
                    let
                        key =
                            String.trim draft.key
                    in
                    ( { model | step = Saving key }
                    , Live.attempt (Stored key)
                        (Vercel.createProjectEnv
                            (Json.Encode.object
                                [ ( "teamId", Json.Encode.string (Maybe.withDefault "" model.team) )
                                , ( "idOrName", Json.Encode.string name ), ( "upsert", Json.Encode.string "true" )
                                , ( "requestBody"
                                  , Json.Encode.object
                                        [ ( "key", Json.Encode.string key )
                                        , ( "value", Json.Encode.string draft.value )
                                        , ( "type", Json.Encode.string "encrypted" )
                                        , ( "target"
                                          , Json.Encode.list Json.Encode.string
                                                (List.filterMap identity
                                                    [ if draft.production == Widget.On then
                                                        Just "production"

                                                      else
                                                        Nothing
                                                    , if draft.preview == Widget.On then
                                                        Just "preview"

                                                      else
                                                        Nothing
                                                    ]
                                                )
                                          )
                                        ]
                                  )
                                ]
                            )
                        )
                    )

                Nothing ->
                    ( model, Cmd.none )

        Stored key (Ok _) ->
            ( { model | step = Saved key }, Cmd.none )

        Stored key (Err why) ->
            ( { model | step = Denied key why }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        targetName target =
            case target of
                Production ->
                    "Production"

                Preview ->
                    "Preview"

        outcome =
            case model.step of
                Idle ->
                    []

                Saving key ->
                    [ Widget.loading Widget.Active ("Saving " ++ key ++ ": waiting for confirmation") ]

                Saved key ->
                    [ Widget.notification Widget.Success ("Saved " ++ key) "Redeploy for the change to take effect" ]

                Denied key why ->
                    [ Widget.notification Widget.Error ("Not saved: " ++ key) why ]

        names =
            Feed.withDefault [] model.projects

        table envs =
            Widget.table [ "Key", "Environments", "Value" ]
                (List.map
                    (\env ->
                        [ Widget.code env.key
                        , Widget.line
                            (List.map
                                (\target ->
                                    if List.member target env.targets then
                                        Widget.tag Widget.Blue (targetName target)

                                    else
                                        Widget.tag Widget.WarmGray ("No " ++ targetName target)
                                )
                                [ Production, Preview ]
                            )
                        , Widget.muted
                            (case env.secrecy of
                                Sensitive ->
                                    "Sensitive"

                                Encrypted ->
                                    "Encrypted"

                                Plain ->
                                    Maybe.withDefault "" env.value

                                System ->
                                    "System"
                            )
                        ]
                    )
                    envs
                )
    in
    Widget.panel "Vercel environment variables"
        (outcome
            ++ [ if List.length names > 1 then
                    Widget.dropdown "Project" names (project model |> Maybe.withDefault "") Pick

                 else
                    Widget.none
               , case model.envs of
                    Feed.Waiting ->
                        Widget.skeleton 5

                    Feed.Ready envs ->
                        table envs

                    Feed.Refused error ->
                        Widget.notification Widget.Error "Vercel did not list the variables" (Json.Encode.encode 0 error)

                    Feed.Garbled report ->
                        Widget.notification Widget.Error "Vercel's variables did not fit" report
               , Widget.form
                    [ Widget.textInput "Key" "STRIPE_PRO_PRICE_ID" TypeKey
                    , Widget.textInput "Value" "price_…" TypeValue
                    , Widget.checkbox "Production" model.draft.production (Toggle Production)
                    , Widget.checkbox "Preview" model.draft.preview (Toggle Preview)
                    ]
                    "Add variable"
                    Save
               ]
        )
