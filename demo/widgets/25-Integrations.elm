module Integrations exposing (main)

import Json.Decode as Decode
import Live
import Widget


{-| Where an integration's connection stands.
-}
type Link
    = Starting
    | Ready
    | Broken
    | Disabled


{-| Which server an integration runs: the demo double, the real one, or none.
-}
type Mode
    = Demo
    | Real
    | Unused


type Access
    = Reads
    | Changes


type alias Tool =
    { name : String, about : String, access : Access }


type alias Integration =
    { name : String
    , title : String
    , category : String
    , mode : Mode
    , link : Link
    , note : String
    , module_ : String
    , needs : List String
    , reach : String
    , docs : String
    , tools : List Tool
    }


{-| The catalog as the source last sent it.
-}
type Model
    = Waiting
    | Listed (List Integration)
    | Unlisted String


type Msg
    = Got Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Waiting, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Live.listen "integrations" Got
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update (Got value) _ =
    let
        tagged names =
            Decode.string
                |> Decode.andThen
                    (\tag ->
                        List.filter (\( name, _ ) -> name == tag) names
                            |> List.head
                            |> Maybe.map (\( _, meant ) -> Decode.succeed meant)
                            |> Maybe.withDefault (Decode.fail tag)
                    )

        tool =
            Decode.map3 Tool
                (Decode.field "name" Decode.string)
                (Decode.field "about" Decode.string)
                (Decode.field "access" (tagged [ ( "reads", Reads ), ( "changes", Changes ) ]))

        with name decoder =
            Decode.map2 (|>) (Decode.field name decoder)

        integration =
            Decode.succeed Integration
                |> with "name" Decode.string
                |> with "title" Decode.string
                |> with "category" Decode.string
                |> with "mode" (tagged [ ( "demo", Demo ), ( "live", Real ), ( "off", Unused ) ])
                |> with "state" (tagged [ ( "starting", Starting ), ( "ready", Ready ), ( "failed", Broken ), ( "off", Disabled ) ])
                |> with "note" Decode.string
                |> with "module" Decode.string
                |> with "needs" (Decode.list Decode.string)
                |> with "reach" Decode.string
                |> with "docs" Decode.string
                |> with "tools" (Decode.list tool)
    in
    case Decode.decodeValue (Decode.list integration) value of
        Ok listed ->
            ( Listed listed, Cmd.none )

        Err error ->
            ( Unlisted (Decode.errorToString error), Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        categories integrations =
            List.foldl
                (\integration seen ->
                    if List.member integration.category seen then
                        seen

                    else
                        seen ++ [ integration.category ]
                )
                []
                integrations

        linkTag link =
            case link of
                Starting ->
                    Widget.tag Widget.Blue "подключается"

                Ready ->
                    Widget.tag Widget.Green "работает"

                Broken ->
                    Widget.tag Widget.Red "сбой"

                Disabled ->
                    Widget.tag Widget.Gray "выключена"

        modeTag mode =
            case mode of
                Demo ->
                    Widget.tag Widget.Purple "демо"

                Real ->
                    Widget.tag Widget.Teal "живая"

                Unused ->
                    Widget.tag Widget.CoolGray "не используется"

        accessTag access =
            case access of
                Reads ->
                    Widget.tag Widget.Cyan "читает"

                Changes ->
                    Widget.tag Widget.Magenta "меняет"

        tools integration =
            case integration.tools of
                [] ->
                    Widget.muted "Инструменты появятся после подключения"

                listed ->
                    Widget.structuredList [ "Инструмент", "Что делает", "Доступ" ]
                        (List.map (\one -> [ Widget.code one.name, Widget.text one.about, accessTag one.access ]) listed)

        card integration =
            Widget.tile
                (List.concat
                    [ [ Widget.line [ Widget.heading integration.title, linkTag integration.link, modeTag integration.mode ]
                      , Widget.line [ Widget.muted "Модуль", Widget.code integration.module_ ]
                      ]
                    , if integration.note == "" then
                        []

                      else
                        [ Widget.muted integration.note ]
                    , if List.isEmpty integration.needs then
                        []

                      else
                        [ Widget.line (Widget.muted "Нужно" :: List.map (Widget.tag Widget.WarmGray) integration.needs) ]
                    , if integration.reach == "" then
                        []

                      else
                        [ Widget.tooltip "Как подключается" integration.reach ]
                    , if integration.docs == "" then
                        []

                      else
                        [ Widget.muted integration.docs ]
                    , [ tools integration ]
                    ]
                )
    in
    case model of
        Waiting ->
            Widget.panel "Интеграции" [ Widget.skeleton 6 ]

        Listed [] ->
            Widget.panel "Интеграции" [ Widget.muted "Интеграций нет" ]

        Listed integrations ->
            Widget.panel "Интеграции"
                [ Widget.line
                    [ Widget.stat "Всего" (String.fromInt (List.length integrations))
                    , Widget.stat "Работают" (String.fromInt (List.length (List.filter (\one -> one.link == Ready) integrations)))
                    ]
                , Widget.tabs
                    (List.map
                        (\category ->
                            ( category
                            , Widget.column (List.map card (List.filter (\one -> one.category == category) integrations))
                            )
                        )
                        (categories integrations)
                    )
                ]

        Unlisted reason ->
            Widget.panel "Интеграции" [ Widget.notification Widget.Error "Каталог не прочитан" reason ]
