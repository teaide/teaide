module Microphone exposing (Asked, Microphone, Msg, asked, barred, empty, stopping, update, view)

{-| The device layer's microphone for widgets (board ConsentSheet, microphone): the system sheet that names the widget
and the inputs the OS shows, starting with System default; Allow once records one clip from the input picked on this
device, and Recording with the input and Stop recording stays in the system bar at every width until capture ends:
a banner on the desktop, the island on a phone. The sound goes to the core
in chunks, which keeps it in the widget's own folder.
-}

import Board exposing (Board)
import Dict
import Html exposing (Html)
import Html.Attributes exposing (attribute)
import Html.Events
import Json.Decode as Decode
import Protocol exposing (Asker(..), ClipId, Command(..), ConsentCall(..), ConsentId, DictationStep(..), clipIdToString, widgetIdToString)
import Ui.Os


{-| An audio input as the OS lets the browser name it.
-}
type alias Input =
    { id : String, name : String }


{-| A clip this device records: which, and from which input by name.
-}
type alias Taking =
    { clip : ClipId, input : String }


{-| This device's capture: none, the microphone opening, recording, or stopping until the last chunk is sent.
-}
type Capture
    = Free
    | Opening Taking
    | Recording Taking
    | Stopping Taking


{-| The inputs last listed, the one picked (none for System default), and the capture.
-}
type alias Microphone =
    { inputs : List Input, picked : Maybe Input, capture : Capture }


{-| A widget's open ask for the microphone: the consent, its clip and the widget's title.
-}
type alias Asked =
    { consent : ConsentId, clip : ClipId, title : String }


type Msg
    = Listed (List Input)
    | Picked (Maybe Input)
    | Allowed Asked
    | Denied ConsentId
    | Opened
    | Chunk { number : Int, pcm : String }
    | Finished Int
    | Faulted
    | Stopped


empty : Microphone
empty =
    { inputs = [], picked = Nothing, capture = Free }


asked : Board -> List Asked
asked board =
    List.filterMap
        (\consent ->
            case ( consent.call, consent.asker, consent.resolution ) of
                ( MicrophoneCall call, ForWidget widget, Board.Open ) ->
                    Just
                        { consent = consent.id
                        , clip = call.clip
                        , title =
                            Maybe.withDefault (widgetIdToString widget)
                                (Maybe.map
                                    (\hosted ->
                                        case hosted.shape of
                                            Protocol.ScreenShape screen ->
                                                screen.title

                                            _ ->
                                                hosted.title
                                    )
                                    (Dict.get (widgetIdToString widget) board.hosted)
                                )
                        }

                _ ->
                    Nothing
        )
        (List.sortBy .since (Dict.values board.consents))


stopping : ClipId -> Microphone -> Microphone
stopping clip microphone =
    case microphone.capture of
        Recording taking ->
            if taking.clip == clip then
                { microphone | capture = Stopping taking }

            else
                microphone

        Opening taking ->
            if taking.clip == clip then
                { microphone | capture = Stopping taking }

            else
                microphone

        _ ->
            microphone


update : Msg -> Microphone -> ( Microphone, List Command )
update msg microphone =
    let
        captured step taking =
            DictationAudio { take = clipIdToString taking.clip, step = step }

        taken =
            case microphone.capture of
                Free ->
                    Nothing

                Opening taking ->
                    Just taking

                Recording taking ->
                    Just taking

                Stopping taking ->
                    Just taking

        ended step =
            ( { microphone | capture = Free }, Maybe.withDefault [] (Maybe.map (\taking -> [ captured step taking ]) taken) )
    in
    case msg of
        Listed inputs ->
            ( { microphone | inputs = inputs, picked = Maybe.andThen (\picked -> List.head (List.filter (\input -> input.id == picked.id) inputs)) microphone.picked }, [] )

        Picked input ->
            ( { microphone | picked = input }, [] )

        Allowed ask ->
            ( { microphone | capture = Opening { clip = ask.clip, input = Maybe.withDefault "System default" (Maybe.map .name microphone.picked) } }
            , [ ConsentAnswer { consent = ask.consent, grant = "once" } ]
            )

        Denied consent ->
            ( microphone, [ ConsentAnswer { consent = consent, grant = "deny" } ] )

        Opened ->
            case microphone.capture of
                Opening taking ->
                    ( { microphone | capture = Recording taking }, [ captured TakeStart taking ] )

                Stopping taking ->
                    ( microphone, [ captured TakeStart taking ] )

                _ ->
                    ( microphone, [] )

        Chunk chunk ->
            ( microphone, Maybe.withDefault [] (Maybe.map (\taking -> [ captured (TakeChunk chunk) taking ]) taken) )

        Finished chunks ->
            ended (TakeFinish { chunks = chunks })

        Faulted ->
            ended TakeCancel

        Stopped ->
            ( Maybe.withDefault microphone (Maybe.map (\taking -> stopping taking.clip microphone) taken), [] )


barred : (Msg -> msg) -> Microphone -> List (Ui.Os.Barred msg)
barred sent microphone =
    let
        item heading taking =
            [ { key = "microphone"
              , title = "Microphone"
              , glyph = "●"
              , reading = Ui.Os.Says heading
              , turn = Ui.Os.Asks { heading = heading, text = taking.input, go = { label = "Stop recording", onPress = sent Stopped }, others = [] }
              }
            ]
    in
    case microphone.capture of
        Free ->
            []

        Opening taking ->
            item "Waiting for microphone access" taking

        Recording taking ->
            item "Recording" taking

        Stopping taking ->
            item "Saving the recording" taking


view : (Msg -> msg) -> List Asked -> Microphone -> List (Html msg)
view sent waiting microphone =
    let
        detail decoder =
            Decode.map sent (Decode.field "detail" decoder)

        capture listen taking =
            [ Html.node "x-chat-dictation"
                ([ attribute "data-take" (clipIdToString taking.clip)
                 , attribute "data-input" (Maybe.withDefault "" (Maybe.map .id microphone.picked))
                 , Html.Events.on "dictation-started" (Decode.succeed (sent Opened))
                 , Html.Events.on "dictation-chunk" (detail (Decode.map2 (\number pcm -> Chunk { number = number, pcm = pcm }) (Decode.field "number" Decode.int) (Decode.field "pcm" Decode.string)))
                 , Html.Events.on "dictation-finished" (detail (Decode.map Finished (Decode.field "chunks" Decode.int)))
                 , Html.Events.on "dictation-failed" (Decode.succeed (sent Faulted))
                 , Html.Events.on "dictation-ended" (Decode.succeed (sent Faulted))
                 ]
                    ++ listen
                )
                []
            ]

        inputs =
            { id = "", name = "System default" } :: microphone.inputs

        picked =
            Maybe.withDefault "" (Maybe.map .id microphone.picked)

        option input =
            { label = input.name
            , onPick =
                sent
                    (Picked
                        (if input.id == "" then
                            Nothing

                         else
                            Just input
                        )
                    )
            }

        sheet ask =
            [ Html.node "x-chat-dictation"
                [ attribute "data-inputs" ""
                , Html.Events.on "dictation-inputs" (detail (Decode.map Listed (Decode.field "inputs" (Decode.list (Decode.map2 Input (Decode.field "id" Decode.string) (Decode.field "name" Decode.string))))))
                ]
                [ Ui.Os.sheet
                    { label = "▲ Needs you · 1 of " ++ String.fromInt (List.length waiting)
                    , heading = "Allow " ++ ask.title ++ " to use your microphone?"
                    , close = sent (Denied ask.consent)
                    , body =
                        [ Ui.Os.lede "Start one recording on this device. Stop recording to save it locally."
                        , Ui.Os.choice
                            { chooser = Ui.Os.Dropdown
                            , label = "Microphone"
                            , before = List.map (Ui.Os.Choosable << option) (before inputs)
                            , picked = option (Maybe.withDefault { id = "", name = "System default" } (List.head (List.filter (\input -> input.id == picked) inputs)))
                            , after = List.map (Ui.Os.Choosable << option) (List.drop (List.length (before inputs) + 1) inputs)
                            , helper = ""
                            }
                        ]
                    , presses =
                        [ { weight = Ui.Os.Plain, label = "Deny", onPress = sent (Denied ask.consent) }
                        , { weight = Ui.Os.Lead, label = "Allow once", onPress = sent (Allowed ask) }
                        ]
                    }
                ]
            ]

        before all =
            case all of
                first :: rest ->
                    if first.id == picked then
                        []

                    else
                        first :: before rest

                [] ->
                    []
    in
    case ( microphone.capture, waiting ) of
        ( Free, ask :: _ ) ->
            sheet ask

        ( Free, [] ) ->
            []

        ( Opening taking, _ ) ->
            capture [ attribute "data-listen" "record" ] taking

        ( Recording taking, _ ) ->
            capture [ attribute "data-listen" "record" ] taking

        ( Stopping taking, _ ) ->
            capture [] taking
