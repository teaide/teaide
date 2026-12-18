module Typing exposing (Sent, Typing, cleared, empty, key, pressed, texts, ticked, ticking, typed)

{-| What the person types into the widgets' text fields, kept in the shell so a field never waits on the core: each field's newest text, drawn back into the field whatever the core echoes, and whether the core has it yet. A field's first change goes out at once; while the person keeps typing, at most one goes out per tick, always the newest text, so fast typing neither floods the core nor loses a keystroke; a press in the widget sends what its fields still owe first, so the core never acts on an older text.
-}

import Dict exposing (Dict)
import Json.Encode as Encode
import Time


{-| Where a field stands with the core: it has the newest text and the tick after its last send passed, it was just sent the newest text, or the newest text is owed to it on the next tick.
-}
type Standing
    = Told
    | Holding
    | Owed


{-| One field: the widget and the path of its event, and where it stands.
-}
type alias Field =
    { widget : String, path : List Encode.Value, standing : Standing }


{-| The fields by key, and their newest texts by the same key; the texts change only when the person types, so the views that draw them stay lazy between keystrokes.
-}
type Typing
    = Typing { fields : Dict String Field, texts : Dict String String }


{-| A text that goes to the core now: the widget, the path of its event and the text.
-}
type alias Sent =
    { widget : String, path : List Encode.Value, text : String }


empty : Typing
empty =
    Typing { fields = Dict.empty, texts = Dict.empty }


key : String -> List Encode.Value -> String
key widget path =
    widget ++ " " ++ Encode.encode 0 (Encode.list identity path)


typed : String -> List Encode.Value -> String -> Typing -> ( Typing, List Sent )
typed widget path text (Typing typing) =
    let
        named =
            key widget path

        standing =
            case Maybe.map .standing (Dict.get named typing.fields) of
                Just Told ->
                    Holding

                Nothing ->
                    Holding

                Just Holding ->
                    Owed

                Just Owed ->
                    Owed
    in
    ( Typing { fields = Dict.insert named { widget = widget, path = path, standing = standing } typing.fields, texts = Dict.insert named text typing.texts }
    , case standing of
        Holding ->
            [ { widget = widget, path = path, text = text } ]

        Owed ->
            []

        Told ->
            []
    )


ticked : Typing -> ( Typing, List Sent )
ticked (Typing typing) =
    ( Typing
        { typing
            | fields =
                Dict.map
                    (\_ field ->
                        case field.standing of
                            Owed ->
                                { field | standing = Holding }

                            Holding ->
                                { field | standing = Told }

                            Told ->
                                field
                    )
                    typing.fields
        }
    , List.filterMap
        (\( named, field ) ->
            case field.standing of
                Owed ->
                    Just { widget = field.widget, path = field.path, text = Maybe.withDefault "" (Dict.get named typing.texts) }

                Holding ->
                    Nothing

                Told ->
                    Nothing
        )
        (Dict.toList typing.fields)
    )


cleared : List String -> Typing -> ( Typing, List Sent )
cleared keys (Typing typing) =
    ( Typing
        { fields =
            Dict.map
                (\named field ->
                    if List.member named keys then
                        { field | standing = Told }

                    else
                        field
                )
                typing.fields
        , texts = List.foldl (\named kept -> Dict.insert named "" kept) typing.texts keys
        }
    , List.filterMap
        (\named ->
            Maybe.andThen
                (\field ->
                    case field.standing of
                        Owed ->
                            Just { widget = field.widget, path = field.path, text = Maybe.withDefault "" (Dict.get named typing.texts) }

                        Holding ->
                            Nothing

                        Told ->
                            Nothing
                )
                (Dict.get named typing.fields)
        )
        keys
    )


pressed : String -> Typing -> ( Typing, List Sent )
pressed widget (Typing typing) =
    let
        owing =
            Dict.filter (\_ field -> field.widget == widget && field.standing == Owed) typing.fields
    in
    ( Typing { typing | fields = Dict.union (Dict.map (\_ field -> { field | standing = Holding }) owing) typing.fields }
    , List.map (\( named, field ) -> { widget = field.widget, path = field.path, text = Maybe.withDefault "" (Dict.get named typing.texts) }) (Dict.toList owing)
    )


texts : Typing -> Dict String String
texts (Typing typing) =
    typing.texts


ticking : (Time.Posix -> msg) -> Typing -> Sub msg
ticking toMsg (Typing typing) =
    if List.any (\field -> field.standing /= Told) (Dict.values typing.fields) then
        Time.every 60 toMsg

    else
        Sub.none
