module WaitingForYou exposing (main)

{-| Waiting for you (board M, Waiting.dc.html): what every integration the person connected needs from them, newest
first, from the core's `waiting` integration. On Home it is a large tile: the count, the newest four with their
source's mark and age, and the sources line, or the last change by words with its Undo; with no source connected yet it
says so and offers Connect from the Store, which opens the Store on its integrations. Opened, it is the feed: chips
by source, the new items with Mark all seen, the earlier ones, each with Ask an agent (a chat with the item attached),
Open, and ⋯ for Later or Mute this kind; on the phone an item tapped rises as a sheet. A factory widget: it uses only
the `Waiting` module and the rights in its app.json.
-}

import Action
import Feed exposing (Feed)
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Waiting
import Widget exposing (Widget)


type Filter
    = Everything
    | Only String


type Picking
    = NothingPicked
    | Picking String


type Menu
    = NoMenu
    | MenuOn String


type alias Model =
    { listed : Feed Waiting.Items
    , filter : Filter
    , picking : Picking
    , menu : Menu
    , details : List ( String, List String )
    }


type Msg
    = Listed (Feed Waiting.Items)
    | Filtered Filter
    | Picked String
    | Closed
    | Detailed String (Feed Waiting.Detail)
    | Seen
    | Later String
    | Muted String
    | Menued String
    | Undone
    | Done (Result String Decode.Value)


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { listed = Feed.Waiting, filter = Everything, picking = NothingPicked, menu = NoMenu, details = [] }, Cmd.none )
        , update = update
        , subscriptions = \_ -> Waiting.itemsLive (Encode.object []) Listed
        , view = view
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        keyed key =
            Encode.object [ ( "key", Encode.string key ) ]
    in
    case msg of
        Listed listed ->
            ( { model | listed = listed }, Cmd.none )

        Filtered filter ->
            ( { model | filter = filter, menu = NoMenu }, Cmd.none )

        Picked key ->
            ( { model | picking = Picking key, menu = NoMenu }, Waiting.detailOnce (keyed key) (Detailed key) )

        Closed ->
            ( { model | picking = NothingPicked }, Cmd.none )

        Detailed key detail ->
            ( { model | details = ( key, Feed.withDefault [] (Feed.map (\shown -> shown.item.detail) detail) ) :: List.filter (\( known, _ ) -> known /= key) model.details }, Cmd.none )

        Seen ->
            ( model, Live.attempt Done (Waiting.seen (Encode.object [])) )

        Later key ->
            ( { model | picking = NothingPicked, menu = NoMenu }, Live.attempt Done (Waiting.later (keyed key)) )

        Muted kind ->
            ( { model | menu = NoMenu }, Live.attempt Done (Waiting.mute (Encode.object [ ( "kind", Encode.string kind ) ])) )

        Menued key ->
            ( { model
                | menu =
                    if model.menu == MenuOn key then
                        NoMenu

                    else
                        MenuOn key
              }
            , Cmd.none
            )

        Undone ->
            ( model, Live.attempt Done (Waiting.undo (Encode.object [])) )

        Done _ ->
            ( model, Cmd.none )


view : Model -> Widget Msg
view model =
    let
        listed =
            Feed.withDefault { items = [], sources = [], fresh = 0, change = Nothing, connected = [], offers = [] } model.listed

        appearing =
            List.foldl
                (\shown seen ->
                    if List.member shown.item.source seen then
                        seen

                    else
                        seen ++ [ shown.item.source ]
                )
                []
                listed.items

        titleOf source =
            Maybe.withDefault source (List.head (List.filterMap (\known -> if known.source == source then Just known.title else Nothing) listed.sources))

        counted source =
            List.length (List.filter (\shown -> shown.item.source == source) listed.items)

        shownHere =
            case model.filter of
                Everything ->
                    listed.items

                Only source ->
                    List.filter (\shown -> shown.item.source == source) listed.items

        card shown =
            { source = shown.item.source
            , sourceTitle = titleOf shown.item.source
            , scope = shown.item.scope
            , age = shown.age
            , title = shown.item.title
            , meta = shown.item.meta
            , detail = Maybe.withDefault shown.item.detail (List.head (List.filterMap (\( key, lines ) -> if key == shown.item.key && not (List.isEmpty lines) then Just lines else Nothing) model.details))
            , link = shown.item.link
            , arrival =
                if shown.standing == "new" then
                    Widget.Arrived

                else
                    Widget.Earlier
            , menu =
                if model.menu == MenuOn shown.item.key then
                    Widget.MenuOpen

                else
                    Widget.MenuShut
            , onAsk = Action.AskAgent shown.item.key
            , onPick = Picked shown.item.key
            , onLater = Later shown.item.key
            , onMute = Muted shown.item.kind
            , onMenu = Menued shown.item.key
            }

        chip source label count =
            { source = source
            , label = label
            , count = count
            , lit =
                if Maybe.withDefault Everything (Maybe.map Only source) == model.filter then
                    Widget.Picked

                else
                    Widget.Unpicked
            , onPick = Filtered (Maybe.withDefault Everything (Maybe.map Only source))
            }

        named titles =
            case List.reverse titles of
                [] ->
                    ""

                [ one ] ->
                    one

                last :: rest ->
                    String.join ", " (List.reverse rest) ++ " and " ++ last

        testMode source =
            if List.any (\shown -> shown.item.source == source && String.endsWith "test mode" shown.item.scope) listed.items then
                titleOf source ++ " (test mode)"

            else
                titleOf source

        tile =
            Widget.waitingTile
                { count = List.length listed.items
                , rows = List.map (\shown -> { source = shown.item.source, title = shown.item.title, age = shown.age }) (List.take 4 listed.items)
                , sources = List.map (\source -> { source = source, title = titleOf source }) appearing
                , change = Maybe.map (\words -> { words = words, onUndo = Undone }) listed.change
                }

        feed =
            Widget.waitingFeed
                { chips = chip Nothing "All" (List.length listed.items) :: List.map (\source -> chip (Just source) (titleOf source) (counted source)) appearing
                , fresh = List.map card (List.filter (\shown -> shown.standing == "new") shownHere)
                , earlier = List.map card (List.filter (\shown -> shown.standing /= "new") shownHere)
                , onSeen = Seen
                , foot = "From your own sign-ins: " ++ named (List.map (\source -> testMode source.source) listed.sources) ++ ". Connect more in Store. ⋯ on an item: Later, or Mute this kind."
                , picked =
                    case model.picking of
                        Picking key ->
                            Maybe.map card (List.head (List.filter (\shown -> shown.item.key == key) listed.items))

                        NothingPicked ->
                            Nothing
                , onClose = Closed
                }
        offers =
            List.map (\offer -> { source = offer.source, title = offer.title, brings = offer.brings }) listed.offers

        connect =
            Action.Open Action.StoreIntegrations
    in
    case ( listed.connected, listed.items, model.listed ) of
        ( [], [], Feed.Ready _ ) ->
            Widget.liveTile { badge = Nothing, faces = [ ( Widget.Large, [ Widget.waitingNone { offers = offers, onConnect = connect } ] ) ] }
                (Widget.screen "Waiting for you" (Widget.waitingNoneFeed { offers = offers, onConnect = connect }))

        _ ->
            Widget.liveTile { badge = Nothing, faces = [ ( Widget.Large, [ tile ] ) ] } (Widget.screen "Waiting for you" feed)
