module Widget exposing (..)


type Direction
    = Row
    | Column


type Tone
    = Normal
    | Muted
    | Accent
    | Ok
    | Attention


type State
    = Running
    | Queued
    | Done
    | NeedsYou
    | Failed


type Widget msg
    = Stack Direction (List (Widget msg))
    | Text Tone String
    | Label String
    | Stat { label : String, value : String, tone : Tone }
    | Gauge { value : Float, max : Float, warnAbove : Maybe Float }
    | Sparkline (List Float)
    | Status State String
    | ListOf (List (Widget msg))
    | Table { columns : List String, rows : List (List (Widget msg)) }
    | Button { label : String, tone : Tone, onPress : msg }


panel : String -> List (Widget msg) -> Widget msg
panel title children =
    Stack Column [ Label title, ListOf children ]


line : List (Widget msg) -> Widget msg
line children =
    Stack Row children


text : String -> Widget msg
text content =
    Text Normal content


muted : String -> Widget msg
muted content =
    Text Muted content


stat : String -> String -> Tone -> Widget msg
stat label value tone =
    Stat { label = label, value = value, tone = tone }


gauge : Int -> Int -> Widget msg
gauge value max =
    Gauge { value = toFloat value, max = toFloat max, warnAbove = Just (toFloat max * 0.9) }


status : State -> Widget msg
status state =
    case state of
        Running ->
            Status Running "работает"

        Queued ->
            Status Queued "в очереди"

        Done ->
            Status Done "готово"

        NeedsYou ->
            Status NeedsYou "ждёт тебя"

        Failed ->
            Status Failed "упал"
