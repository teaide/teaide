module TinyEditor exposing (main)

{-| Tiny Editor: opens a file a chat changed, from Open with ▾ on the chat's Edited line, and shows its change its own
way: the file numbered with the chat's new lines marked +, then the lines it removed.
-}

import Chat
import Live
import Widget exposing (Widget)


type alias Model =
    { opened : Maybe Chat.Subject }


type Msg
    = Opened (Maybe Chat.Subject)


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { opened = Nothing }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Chat.opened Opened
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update (Opened subject) model =
    ( { model | opened = Maybe.withDefault model.opened (Maybe.map Just subject) }, Cmd.none )


view : Model -> Widget Msg
view model =
    case model.opened of
        Just (Chat.FileChanged file) ->
            let
                before =
                    String.lines file.before

                after =
                    String.lines file.after

                added =
                    List.filter (\line -> not (List.member line before)) after

                removed =
                    List.filter (\line -> not (List.member line after)) before

                numbered index line =
                    String.padLeft 3 ' ' (String.fromInt (index + 1))
                        ++ (if List.member line added then
                                " + "

                            else
                                "   "
                           )
                        ++ line
            in
            Widget.column
                ([ Widget.heading file.path
                 , Widget.muted ("Got file.changed from a chat · " ++ file.standing ++ " · +" ++ String.fromInt (List.length added) ++ " −" ++ String.fromInt (List.length removed))
                 , Widget.code (String.join "\n" (List.indexedMap numbered after))
                 ]
                    ++ (case removed of
                            [] ->
                                []

                            _ ->
                                [ Widget.code (String.join "\n" (List.map (\line -> "  − " ++ line) removed)) ]
                       )
                )

        _ ->
            Widget.panel "Tiny Editor"
                [ Widget.text "Opens the files your chats change."
                , Widget.muted "In a chat, press ▾ on an Edited line and pick Tiny Editor."
                ]
