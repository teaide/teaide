module VercelDomains exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Vercel
import Widget


{-| What a domain serves.
-}
type Serves
    = ProductionDomain
    | Branch String
    | Redirect String


type alias Domain =
    { name : String, serves : Serves }


type alias Model =
    { team : Maybe String, projects : Feed.Feed (List String), domains : List ( String, Feed.Feed (List Domain) ) }


type Msg
    = GotTeam Json.Decode.Value
    | GotProjects Json.Decode.Value
    | GotDomains String Json.Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { team = Nothing, projects = Feed.Waiting, domains = [] }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        reading team =
            let
                teamed pairs =
                    Json.Encode.object (( "teamId", Json.Encode.string team ) :: pairs)
            in
            Vercel.listProjectsFeed (teamed []) GotProjects
                :: List.map (\name -> Vercel.listProjectDomainsFeed (teamed [ ( "idOrName", Json.Encode.string name ) ]) (GotDomains name)) (Feed.withDefault [] model.projects)
    in
    Sub.batch (Vercel.listTeamsFeed (Json.Encode.object []) GotTeam :: (model.team |> Maybe.map reading |> Maybe.withDefault []))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotTeam value ->
            ( { model | team = Json.Decode.decodeValue (Json.Decode.field "teams" (Json.Decode.index 0 (Json.Decode.field "id" Json.Decode.string))) value |> Result.toMaybe }, Cmd.none )

        GotProjects value ->
            ( { model | projects = Feed.decode (Json.Decode.field "projects" (Json.Decode.list (Json.Decode.field "name" Json.Decode.string))) value }, Cmd.none )

        GotDomains name value ->
            let
                nullable key =
                    Json.Decode.oneOf [ Json.Decode.field key (Json.Decode.nullable Json.Decode.string), Json.Decode.succeed Nothing ]

                read =
                    Feed.decode
                        (Json.Decode.field "domains"
                            (Json.Decode.list
                                (Json.Decode.map3
                                    (\domain redirect branch ->
                                        { name = domain
                                        , serves = redirect |> Maybe.map Redirect |> Maybe.withDefault (branch |> Maybe.map Branch |> Maybe.withDefault ProductionDomain)
                                        }
                                    )
                                    (Json.Decode.field "name" Json.Decode.string)
                                    (nullable "redirect")
                                    (nullable "gitBranch")
                                )
                            )
                        )
                        value
            in
            ( { model | domains = ( name, read ) :: List.filter (\( other, _ ) -> other /= name) model.domains }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        rows =
            Feed.withDefault [] model.projects
                |> List.concatMap
                    (\project ->
                        model.domains
                            |> List.filter (\( name, _ ) -> name == project)
                            |> List.concatMap (\( _, found ) -> Feed.withDefault [] found)
                            |> List.map
                                (\domain ->
                                    [ Widget.code domain.name
                                    , Widget.text project
                                    , case domain.serves of
                                        ProductionDomain ->
                                            Widget.tag Widget.Blue "Production"

                                        Branch branch ->
                                            Widget.line [ Widget.tag Widget.Teal "Preview", Widget.muted ("branch " ++ branch) ]

                                        Redirect to ->
                                            Widget.line [ Widget.tag Widget.Gray "308", Widget.muted ("redirects to " ++ to) ]
                                    ]
                                )
                    )
    in
    Widget.panel "Vercel domains"
        [ case model.projects of
            Feed.Ready _ ->
                if List.isEmpty rows then
                    Widget.skeleton 4

                else
                    Widget.table [ "Domain", "Project", "Serves" ] rows

            Feed.Waiting ->
                Widget.skeleton 4

            Feed.Refused error ->
                Widget.notification Widget.Error "Vercel did not list projects" (Json.Encode.encode 0 error)

            Feed.Garbled report ->
                Widget.notification Widget.Error "Vercel's projects did not fit" report
        ]
