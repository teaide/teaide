module WorldClock exposing (main)

{-| World clock: the time now in the zones kept, and a time of day carried from the first zone to the others, through the Time MCP server the app brings.
-}

import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Timezones
import Widget exposing (Widget)


{-| What a zone shows: nothing yet, its time, or why the server could not tell it.
-}
type Shown
    = Waiting
    | At String
    | Unknown String


type alias Zone =
    { name : String, now : Shown, carried : Shown }


type alias Model =
    { zones : List Zone, from : Maybe String }


type Msg
    = Add String
    | Drop String
    | Refresh
    | Convert String
    | Told String (Result String Decode.Value)
    | Carried String (Result String Decode.Value)


main : Live.Program Model Msg (Widget Msg)
main =
    let
        zones =
            [ "Europe/London", "America/New_York", "Asia/Tokyo" ]
    in
    Live.program
        { init = ( { zones = List.map (\name -> { name = name, now = Waiting, carried = Waiting }) zones, from = Nothing }, Cmd.batch (List.map told zones) )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


told : String -> Cmd Msg
told zone =
    Live.attempt (Told zone) (Timezones.getCurrentTime (Encode.object [ ( "timezone", Encode.string zone ) ]))


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        set name change =
            List.map
                (\zone ->
                    if zone.name == name then
                        change zone

                    else
                        zone
                )
                model.zones

        clock =
            Decode.map2 (\datetime day -> String.left 16 (String.replace "T" " " datetime) ++ ", " ++ day) (Decode.field "datetime" Decode.string) (Decode.field "day_of_week" Decode.string)

        shown result decoder =
            case result of
                Ok value ->
                    Result.withDefault (Unknown (Encode.encode 0 value)) (Result.map At (Decode.decodeValue decoder value))

                Err why ->
                    Unknown why
    in
    case msg of
        Add typed ->
            case String.trim typed of
                "" ->
                    ( model, Cmd.none )

                name ->
                    if List.any (\zone -> zone.name == name) model.zones then
                        ( model, Cmd.none )

                    else
                        ( { model | zones = model.zones ++ [ { name = name, now = Waiting, carried = Waiting } ] }, told name )

        Drop name ->
            ( { model | zones = List.filter (\zone -> zone.name /= name) model.zones }, Cmd.none )

        Refresh ->
            ( model, Cmd.batch (List.map (\zone -> told zone.name) model.zones) )

        Convert typed ->
            case ( String.trim typed, model.zones ) of
                ( "", _ ) ->
                    ( model, Cmd.none )

                ( _, [] ) ->
                    ( model, Cmd.none )

                ( time, first :: others ) ->
                    ( { model | from = Just (time ++ " in " ++ first.name) }
                    , Cmd.batch
                        (List.map
                            (\zone ->
                                Live.attempt (Carried zone.name)
                                    (Timezones.convertTime (Encode.object [ ( "source_timezone", Encode.string first.name ), ( "time", Encode.string time ), ( "target_timezone", Encode.string zone.name ) ]))
                            )
                            others
                        )
                    )

        Told name result ->
            ( { model | zones = set name (\zone -> { zone | now = shown result clock }) }, Cmd.none )

        Carried name result ->
            ( { model | zones = set name (\zone -> { zone | carried = shown result (Decode.field "target" clock) }) }, Cmd.none )


view : Model -> Widget Msg
view model =
    let
        said shown =
            case shown of
                Waiting ->
                    Widget.muted "…"

                At time ->
                    Widget.text time

                Unknown why ->
                    Widget.toned Widget.Danger why
    in
    Widget.panel "World clock"
        [ Widget.toolbar [ Widget.field "Add a zone, such as Europe/Berlin ↵" Add, Widget.button "Refresh" Refresh ]
        , Widget.table [ "Zone", "Now", Maybe.withDefault "Carried" (Maybe.map (\from -> "At " ++ from) model.from), "" ]
            (List.map (\zone -> [ Widget.label zone.name, said zone.now, said zone.carried, Widget.button "Drop" (Drop zone.name) ]) model.zones)
        , Widget.field "Carry a time from the first zone, such as 14:30 ↵" Convert
        ]
