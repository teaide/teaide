module Arrange exposing (Arrangement, Change(..), Documents, Mark(..), Visibility(..), apply, commit, decoder, empty, kept, marked, picked, source, visibility)

{-| The person's arrangement of a workspace pack: what the shell keeps over the program's defaults, per named layout (each split's pane sizes, which docks and panes show, which item each stack or rail shows, the files marked as viewed in each review) and across layouts (the open documents). The core keeps it as a fold of `layout.committed` (`core/layout/arrangement.ml`); the shell applies a change at once and commits it once per gesture.
-}

import Dict exposing (Dict)
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol exposing (Command(..))


{-| Whether a dock or a pane shows.
-}
type Visibility
    = Shown
    | Hidden


{-| Whether a file of a review is marked as viewed.
-}
type Mark
    = Viewed
    | Unviewed


type alias Sheet =
    { sizes : Dict String (Dict String Int)
    , shown : Dict String Visibility
    , picks : Dict String String
    , marks : Dict String (List String)
    }


{-| The documents open in the centre: each group's tab keys and the shown one, and the focused group.
-}
type alias Documents =
    { groups : List { tabs : List String, active : String }, focused : Int }


type alias Arrangement =
    { sheets : Dict String Sheet, documents : Maybe Documents }


{-| One finished gesture.
-}
type Change
    = Resized String (List ( String, Int ))
    | Toggled String Visibility
    | Picked String String
    | Arranged Documents
    | Marked String String Mark


empty : Arrangement
empty =
    { sheets = Dict.empty, documents = Nothing }


apply : String -> Change -> Arrangement -> Arrangement
apply layout change arrangement =
    let
        sheet edit =
            { arrangement
                | sheets =
                    Dict.insert layout
                        (edit (Maybe.withDefault { sizes = Dict.empty, shown = Dict.empty, picks = Dict.empty, marks = Dict.empty } (Dict.get layout arrangement.sheets)))
                        arrangement.sheets
            }
    in
    case change of
        Resized split sizes ->
            sheet (\found -> { found | sizes = Dict.insert split (Dict.fromList sizes) found.sizes })

        Toggled pane shown ->
            sheet (\found -> { found | shown = Dict.insert pane shown found.shown })

        Picked host item ->
            sheet (\found -> { found | picks = Dict.insert host item found.picks })

        Marked review file mark ->
            sheet
                (\found ->
                    { found
                        | marks =
                            Dict.insert review
                                (case mark of
                                    Viewed ->
                                        file :: List.filter (\other -> other /= file) (Maybe.withDefault [] (Dict.get review found.marks))

                                    Unviewed ->
                                        List.filter (\other -> other /= file) (Maybe.withDefault [] (Dict.get review found.marks))
                                )
                                found.marks
                    }
                )

        Arranged arranged ->
            { arrangement | documents = Just arranged }


kept : String -> String -> Arrangement -> Encode.Value
kept layout split arrangement =
    Maybe.withDefault Encode.null
        (Maybe.map (\sizes -> Encode.object (List.map (\( pane, size ) -> ( pane, Encode.int size )) (Dict.toList sizes)))
            (Maybe.andThen (\found -> Dict.get split found.sizes) (Dict.get layout arrangement.sheets))
        )


visibility : String -> String -> Arrangement -> Maybe Visibility
visibility layout pane arrangement =
    Maybe.andThen (\found -> Dict.get pane found.shown) (Dict.get layout arrangement.sheets)


picked : String -> String -> Arrangement -> Maybe String
picked layout host arrangement =
    Maybe.andThen (\found -> Dict.get host found.picks) (Dict.get layout arrangement.sheets)


marked : String -> String -> Arrangement -> List String
marked layout review arrangement =
    Maybe.withDefault [] (Maybe.andThen (\found -> Dict.get review found.marks) (Dict.get layout arrangement.sheets))


source : String -> String
source viewer =
    "mcp:layout/arrangement?" ++ Encode.encode 0 (Encode.object [ ( "viewer", Encode.string viewer ) ])


commit : { viewer : String, layout : String, call : String } -> Change -> Command
commit at change =
    ToolCall
        { call = at.call
        , integration = "layout"
        , tool = "commit"
        , arguments =
            Encode.object
                [ ( "viewer", Encode.string at.viewer )
                , ( "layout", Encode.string at.layout )
                , ( "change"
                  , Encode.object
                        (case change of
                            Resized split sizes ->
                                [ ( "tag", Encode.string "resized" )
                                , ( "split", Encode.string split )
                                , ( "sizes", Encode.list (\( pane, size ) -> Encode.object [ ( "pane", Encode.string pane ), ( "size", Encode.int size ) ]) sizes )
                                ]

                            Toggled pane shown ->
                                [ ( "tag", Encode.string "folded" )
                                , ( "pane", Encode.string pane )
                                , ( "fold"
                                  , Encode.object
                                        [ ( "tag"
                                          , Encode.string
                                                (case shown of
                                                    Shown ->
                                                        "open"

                                                    Hidden ->
                                                        "shut"
                                                )
                                          )
                                        ]
                                  )
                                ]

                            Picked host item ->
                                [ ( "tag", Encode.string "picked" ), ( "host", Encode.string host ), ( "item", Encode.string item ) ]

                            Arranged arranged ->
                                [ ( "tag", Encode.string "arranged" )
                                , ( "groups", Encode.list (\group -> Encode.object [ ( "tabs", Encode.list Encode.string group.tabs ), ( "active", Encode.string group.active ) ]) arranged.groups )
                                , ( "focused", Encode.int arranged.focused )
                                ]

                            Marked review file mark ->
                                [ ( "tag", Encode.string "marked" )
                                , ( "review", Encode.string review )
                                , ( "file", Encode.string file )
                                , ( "mark"
                                  , Encode.object
                                        [ ( "tag"
                                          , Encode.string
                                                (case mark of
                                                    Viewed ->
                                                        "viewed"

                                                    Unviewed ->
                                                        "unviewed"
                                                )
                                          )
                                        ]
                                  )
                                ]
                        )
                  )
                ]
        }


decoder : Decode.Decoder Arrangement
decoder =
    let
        listed field value =
            Decode.oneOf
                [ Decode.list (Decode.map2 Tuple.pair (Decode.field field Decode.string) value) |> Decode.map Dict.fromList
                , Decode.succeed Dict.empty
                ]

        sheetOf =
            Decode.map5 (\name sizes shown picks marks -> ( name, { sizes = sizes, shown = shown, picks = picks, marks = marks } ))
                (Decode.field "name" Decode.string)
                (Decode.field "sizes" (listed "split" (Decode.field "panes" (listed "pane" (Decode.field "size" Decode.int)))))
                (Decode.field "shown"
                    (listed "pane"
                        (Decode.field "fold"
                            (Decode.map
                                (\fold ->
                                    if fold == "shut" then
                                        Hidden

                                    else
                                        Shown
                                )
                                Decode.string
                            )
                        )
                    )
                )
                (Decode.field "picks" (listed "host" (Decode.field "item" Decode.string)))
                (Decode.field "marks" (listed "review" (Decode.field "files" (Decode.list Decode.string))))
    in
    Decode.map2 Arrangement
        (Decode.oneOf [ Decode.field "layouts" (Decode.map Dict.fromList (Decode.list sheetOf)), Decode.succeed Dict.empty ])
        (Decode.oneOf
            [ Decode.field "documents"
                (Decode.nullable
                    (Decode.map2 Documents
                        (Decode.field "groups" (Decode.list (Decode.map2 (\tabs active -> { tabs = tabs, active = active }) (Decode.field "tabs" (Decode.list Decode.string)) (Decode.field "active" Decode.string))))
                        (Decode.field "focused" Decode.int)
                    )
                )
            , Decode.succeed Nothing
            ]
        )
