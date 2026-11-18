module SearchOwners exposing (main)

import Dict exposing (Dict)
import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Teaide
import Widget
import Workspace


{-| One match of the search, as grep gave it.
-}
type alias Hit =
    { path : String, line : Int, column : Int, before : String, text : String, after : String }


{-| Who last changed a line, as git\_blame gave it.
-}
type alias Owner =
    { author : String, date : String, hash : String }


{-| Where the query stands: nothing asked, waiting for grep, or its hits with the blame of each file read so far.
-}
type Results
    = Idle
    | Searching String
    | Found String (List Hit)
    | Failed String String


type alias Model =
    { asked : Int, results : Results, owners : Dict String (Dict Int Owner) }


type Msg
    = Typed String
    | Answered Int String (Result String Decode.Value)
    | Blamed Int String (Result String Decode.Value)
    | Open Hit
    | Opened (Result String Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { asked = 0, results = Idle, owners = Dict.empty }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Typed text ->
            let
                asked =
                    model.asked + 1
            in
            case String.trim text of
                "" ->
                    ( { model | asked = asked, results = Idle, owners = Dict.empty }, Cmd.none )

                pattern ->
                    ( { model | asked = asked, results = Searching pattern, owners = Dict.empty }
                    , Live.attempt (Answered asked pattern) (Workspace.grep (Encode.object [ ( "pattern", Encode.string pattern ), ( "limit", Encode.int 100 ) ]))
                    )

        Answered asked pattern result ->
            if asked /= model.asked then
                ( model, Cmd.none )

            else
                let
                    hit path =
                        Decode.map5 (\line column before text after -> Hit path line column before text after)
                            (Decode.field "line" Decode.int)
                            (Decode.field "column" Decode.int)
                            (Decode.field "before" Decode.string)
                            (Decode.field "text" Decode.string)
                            (Decode.field "after" Decode.string)

                    files =
                        Decode.field "files"
                            (Decode.list
                                (Decode.field "path" Decode.string
                                    |> Decode.andThen (\path -> Decode.field "matches" (Decode.list (hit path)))
                                )
                            )
                in
                case Result.andThen (\value -> Result.mapError Decode.errorToString (Decode.decodeValue files value)) result of
                    Ok found ->
                        let
                            hits =
                                List.concat found

                            paths =
                                List.take 10 (List.filterMap (\group -> Maybe.map .path (List.head group)) found)
                        in
                        ( { model | results = Found pattern hits }
                        , Cmd.batch (List.map (\path -> Live.attempt (Blamed asked path) (Git.gitBlame (Encode.object [ ( "path", Encode.string path ) ]))) paths)
                        )

                    Err why ->
                        ( { model | results = Failed pattern why }, Cmd.none )

        Blamed asked path result ->
            let
                line =
                    Decode.map2 Tuple.pair
                        (Decode.field "line" Decode.int)
                        (Decode.map3 Owner (Decode.field "author" Decode.string) (Decode.field "date" Decode.string) (Decode.field "hash" Decode.string))

                lines =
                    Decode.field "lines" (Decode.list line)
            in
            if asked /= model.asked then
                ( model, Cmd.none )

            else
                ( Result.withDefault model
                    (Result.map (\read -> { model | owners = Dict.insert path (Dict.fromList read) model.owners })
                        (Result.andThen (\value -> Result.mapError Decode.errorToString (Decode.decodeValue lines value)) result)
                    )
                , Cmd.none
                )

        Open hit ->
            ( model, Live.attempt Opened (Teaide.openFile (Encode.object [ ( "path", Encode.string hit.path ), ( "line", Encode.int hit.line ), ( "column", Encode.int hit.column ) ])) )

        Opened _ ->
            ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        owner hit =
            Maybe.andThen (Dict.get hit.line) (Dict.get hit.path model.owners)

        results =
            case model.results of
                Idle ->
                    Widget.muted "Find text and see who last changed each line that holds it"

                Searching pattern ->
                    Widget.loading Widget.Active ("Searching for " ++ pattern)

                Failed pattern why ->
                    Widget.notification Widget.Error ("Search for " ++ pattern ++ " failed") why

                Found _ [] ->
                    Widget.emptyState Widget.NotFound "No results" "Nothing in the project holds this text." []

                Found _ hits ->
                    let
                        authors =
                            List.foldl
                                (\hit counted ->
                                    Maybe.withDefault counted
                                        (Maybe.map (\found -> Dict.update found.author (\count -> Just (Maybe.withDefault 0 count + 1)) counted) (owner hit))
                                )
                                Dict.empty
                                hits
                    in
                    Widget.column
                        [ Widget.chart Widget.BarChart "Matches by last author" (List.map (\( author, count ) -> { group = "Matches", key = author, value = toFloat count }) (Dict.toList authors))
                        , Widget.table [ "Where", "Line", "Last changed by" ]
                            (List.map
                                (\hit ->
                                    [ Widget.link (hit.path ++ ":" ++ String.fromInt hit.line) (Open hit)
                                    , Widget.excerpt hit.before hit.text hit.after
                                    , Maybe.withDefault (Widget.muted "…") (Maybe.map (\found -> Widget.text (found.author ++ " · " ++ found.date ++ " · " ++ found.hash)) (owner hit))
                                    ]
                                )
                                hits
                            )
                        ]
    in
    Widget.panel "Search owners" [ Widget.search "Text in project files" Typed, results ]
