module MiroBoard exposing (main)

import Json.Decode
import Json.Encode
import Live
import Miro
import Widget


type Feed a
    = Waiting
    | Ready a
    | Broken String


type Paper
    = Yellow
    | Green
    | Red
    | Blue


type Outbox
    = Quiet
    | Adding String
    | Rejected String


type alias Board =
    { id : String, name : String }


type alias Place =
    { id : String, x : Int, y : Int, width : Int, height : Int }


type Item
    = Frame Place String
    | Note Place Paper String
    | Caption Place String


type alias Model =
    { boards : Feed (List Board)
    , chosen : Maybe String
    , items : Feed (List Item)
    , paper : Paper
    , outbox : Outbox
    }


type Msg
    = GotBoards Json.Decode.Value
    | GotItems Json.Decode.Value
    | Picked String
    | Painted String
    | Add String
    | Added (Result String Json.Decode.Value)
    | Reread (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { boards = Waiting, chosen = Nothing, items = Waiting, paper = Yellow, outbox = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions =
            \model ->
                Sub.batch
                    (Miro.boardListFeed (Json.Encode.object []) GotBoards
                        :: List.map (\id -> Miro.boardListItemsFeed (board id) GotItems) (List.filterMap identity [ shown model ])
                    )
        }


shown : Model -> Maybe String
shown model =
    case ( model.chosen, model.boards ) of
        ( Just id, _ ) ->
            Just id

        ( Nothing, Ready boards ) ->
            Maybe.map .id (List.head boards)

        _ ->
            Nothing


board : String -> Json.Encode.Value
board id =
    Json.Encode.object [ ( "board_id", Json.Encode.string id ) ]


papers : List Paper
papers =
    [ Yellow, Green, Red, Blue ]


paperCode : Paper -> String
paperCode paper =
    case paper of
        Yellow ->
            "yellow"

        Green ->
            "green"

        Red ->
            "red"

        Blue ->
            "blue"


paperLabel : Paper -> String
paperLabel paper =
    case paper of
        Yellow ->
            "Yellow"

        Green ->
            "Green"

        Red ->
            "Red"

        Blue ->
            "Blue"


items : Json.Decode.Value -> Feed (List Item)
items value =
    let
        place =
            Json.Decode.map5 Place
                (Json.Decode.field "id" Json.Decode.string)
                (Json.Decode.field "x" Json.Decode.int)
                (Json.Decode.field "y" Json.Decode.int)
                (Json.Decode.field "width" Json.Decode.int)
                (Json.Decode.field "height" Json.Decode.int)

        text =
            Json.Decode.field "text" Json.Decode.string

        paper =
            Json.Decode.map
                (\color ->
                    Maybe.withDefault Yellow (List.head (List.filter (\one -> paperCode one == color) papers))
                )
                (Json.Decode.field "color" Json.Decode.string)

        item =
            Json.Decode.andThen
                (\kind ->
                    case kind of
                        "frame" ->
                            Json.Decode.map2 Frame place text

                        "sticky" ->
                            Json.Decode.map3 Note place paper text

                        _ ->
                            Json.Decode.map2 Caption place text
                )
                (Json.Decode.field "type" Json.Decode.string)
    in
    case Json.Decode.decodeValue (Json.Decode.field "items" (Json.Decode.list item)) value of
        Ok list ->
            Ready list

        Err error ->
            Broken (Json.Decode.errorToString error)


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotBoards value ->
            ( { model
                | boards =
                    case
                        Json.Decode.decodeValue
                            (Json.Decode.field "boards"
                                (Json.Decode.list
                                    (Json.Decode.map2 Board
                                        (Json.Decode.field "id" Json.Decode.string)
                                        (Json.Decode.field "name" Json.Decode.string)
                                    )
                                )
                            )
                            value
                    of
                        Ok boards ->
                            Ready boards

                        Err error ->
                            Broken (Json.Decode.errorToString error)
              }
            , Cmd.none
            )

        GotItems value ->
            ( { model | items = items value }, Cmd.none )

        Picked name ->
            case model.boards of
                Ready boards ->
                    Maybe.withDefault ( model, Cmd.none )
                        (Maybe.map (\found -> ( { model | chosen = Just found.id, items = Waiting }, Cmd.none ))
                            (List.head (List.filter (\one -> one.name == name) boards))
                        )

                _ ->
                    ( model, Cmd.none )

        Painted name ->
            ( { model
                | paper =
                    Maybe.withDefault model.paper (List.head (List.filter (\one -> paperLabel one == name) papers))
              }
            , Cmd.none
            )

        Add text ->
            case ( String.trim text, shown model ) of
                ( "", _ ) ->
                    ( model, Cmd.none )

                ( _, Nothing ) ->
                    ( model, Cmd.none )

                ( _, Just id ) ->
                    ( { model | outbox = Adding text }
                    , Live.attempt Added
                        (Miro.boardCreateSticky
                            (Json.Encode.object
                                [ ( "board_id", Json.Encode.string id )
                                , ( "text", Json.Encode.string text )
                                , ( "color"
                                  , Json.Encode.string (paperCode model.paper)
                                  )
                                ]
                            )
                        )
                    )

        Added (Ok _) ->
            ( { model | outbox = Quiet }
            , Maybe.withDefault Cmd.none (Maybe.map (\id -> Live.attempt Reread (Miro.boardListItems (board id))) (shown model))
            )

        Added (Err error) ->
            ( { model | outbox = Rejected error }, Cmd.none )

        Reread (Ok value) ->
            ( { model | items = items value }, Cmd.none )

        Reread (Err _) ->
            ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    case model.boards of
        Waiting ->
            Widget.panel "Miro" [ Widget.skeleton 5 ]

        Broken error ->
            Widget.panel "Miro" [ Widget.notification Widget.Error "Could not read boards" error ]

        Ready boards ->
            let
                current =
                    Maybe.withDefault ""
                        (Maybe.map .name (List.head (List.filter (\one -> Just one.id == shown model) boards)))

                support paper =
                    case paper of
                        Yellow ->
                            Widget.Warning

                        Green ->
                            Widget.Success

                        Red ->
                            Widget.Error

                        Blue ->
                            Widget.Info

                node at body =
                    { id = at.id, x = at.x, y = at.y, width = at.width, height = at.height, body = body }

                drawn item =
                    case item of
                        Frame at title ->
                            node at (Widget.tile [ Widget.label title ])

                        Note at paper text ->
                            node at (Widget.sticky (support paper) text)

                        Caption at text ->
                            node at (Widget.text text)

                rank item =
                    case item of
                        Frame _ _ ->
                            0

                        Caption _ _ ->
                            1

                        Note _ _ _ ->
                            2

                surface =
                    case model.items of
                        Waiting ->
                            Widget.skeleton 8

                        Broken error ->
                            Widget.notification Widget.Error "Could not read the board" error

                        Ready [] ->
                            Widget.muted "The board is empty"

                        Ready list ->
                            Widget.canvas (List.map drawn (List.sortBy rank list)) []

                outbox =
                    case model.outbox of
                        Quiet ->
                            []

                        Adding text ->
                            [ Widget.loading Widget.Active ("Adding sticky: " ++ text) ]

                        Rejected error ->
                            [ Widget.notification Widget.Warning "Sticky not added" error ]
            in
            Widget.panel "Miro"
                ([ Widget.line
                    [ Widget.dropdown "Board" (List.map .name boards) current Picked
                    , Widget.dropdown "Color" (List.map paperLabel papers) (paperLabel model.paper) Painted
                    ]
                 , surface
                 ]
                    ++ outbox
                    ++ [ Widget.field ("New sticky on \"" ++ current ++ "\"") Add ]
                )
