module Store exposing (Landing(..), Model, Msg, Order(..), Showing(..), answered, appView, empty, integrations, journaled, linked, opened, refreshed, said, skeleton, update, view, window)

{-| The IDE Store (docs/store.md): the apps the stores in the person's settings list, an app's page, and the apps installed. It reads and asks through the core-hosted `store` integration; an install is only proposed here and lands on the person's consent card.
-}

import Dict exposing (Dict)
import Html exposing (Html)
import Html.Attributes exposing (attribute, class, id, property, src)
import Html.Events
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol exposing (Command(..))
import Skeleton
import Ui.AppPage
import Widget


type Load a
    = Loading
    | Loaded a
    | Broken String


{-| Which part of the Store is shown: the apps, one app's page, or the installed apps.
-}
type Showing
    = Browse
    | Page String
    | Owned


type ViewMode
    = DocumentView
    | AppView


{-| How a package's seal stands: signed by a key a store vouches for, by an unknown key, unsigned, or refused because it does not match.
-}
type Seal
    = Verified String
    | UnknownKey String String
    | Unsigned
    | Refused String


{-| Whether the person's organisation pinned the stores.
-}
type Pinning
    = OpenSources
    | PinnedByOrganisation


{-| What happens to an app's data when it is removed.
-}
type Data
    = KeepData
    | DeleteData


{-| The removal the person is deciding on, if any.
-}
type Removal
    = NotRemoving
    | Removing String Data


{-| A line under the Store's header: what an action came to, or why it failed.
-}
type Notice
    = Said String
    | Failed String


{-| The shelf a store files an app on (docs/store.md).
-}
type Category
    = DeveloperTools
    | Browsing
    | Docs
    | Productivity
    | Games
    | Utilities


{-| What a page sells (store.json's page): its promise, whose server it is, sample screens, three asks, three facts, what it may reach, and what it brings to Waiting for you.
-}
type alias Sold =
    { promise : String, by : String, screens : List Ui.AppPage.Screen, asks : List Asked, facts : List Ui.AppPage.Fact, reach : List String, feeds : Maybe String }


{-| Something to ask an agent, with what it reaches in words.
-}
type alias Asked =
    { words : String, reach : String }


{-| How an installed app's server is connected: signing in on the service's site, a token made on a site, values typed in, or the person's own sign-in.
-}
type Joining
    = SignsIn
    | TokenFrom { variable : String, site : String, link : Maybe String, placeholder : String }
    | FieldsOf (List { variable : String, label : String, placeholder : String })
    | OwnSignIn String


{-| What a connected app opens on: rows the Store reads from its server, or its own entry.
-}
type Opening
    = RowsFirst
    | EntryFirst


type alias Connecting =
    { integration : String, joining : Joining, opening : Opening }


{-| How an integration stands, as the integrations catalog says.
-}
type Link
    = Linked
    | Starting
    | SignInAt String
    | Lacking
    | Down String


{-| What the person did to connect an app that has not answered yet: secrets sent, or the browser opened to sign in.
-}
type Join
    = Sent
    | SigningIn


type alias FirstScreen =
    { title : String, count : String, rows : List Ui.AppPage.Row }


type alias Listing =
    { name : String
    , title : String
    , summary : String
    , author : String
    , store : String
    , kinds : List String
    , category : Maybe Category
    , icon : Maybe String
    , tags : List String
    , version : String
    , size : Int
    , installed : Maybe String
    , update : Maybe String
    , opens : Maybe String
    , feeds : Maybe String
    }


{-| Which apps Browse lists: all of them, one kind, or the integrations, the apps that bring something to Waiting for you.
-}
type Shelf
    = AllApps
    | OfKind String
    | Integrations


type alias Release =
    { version : String, size : Int, hash : String }


type alias Detail =
    { listing : Listing
    , rights : List String
    , licence : String
    , key : String
    , seal : Seal
    , checked : String
    , releases : List Release
    , screenshots : List String
    , data : Maybe Int
    , sold : Maybe Sold
    }


type alias Installed =
    { name : String
    , title : String
    , opens : String
    , version : String
    , author : String
    , kinds : List String
    , source : String
    , seal : Seal
    , data : Int
    , update : Maybe String
    , icon : Maybe String
    , sold : Maybe Sold
    , connecting : Maybe Connecting
    }


type alias Source =
    { name : String, title : String, apps : Int }


type alias Model =
    { showing : Showing
    , search : String
    , shelf : Shelf
    , apps : Load (List Listing)
    , stores : List Source
    , pinning : Pinning
    , unread : List ( String, String )
    , pages : Dict String (Load Detail)
    , owned : Load (List Installed)
    , notice : Maybe Notice
    , removal : Removal
    , links : Dict String Link
    , drafts : Dict String String
    , joins : Dict String Join
    , firsts : Dict String (Load FirstScreen)
    , installing : Maybe String
    }


type Msg
    = Searched String
    | Picked Shelf
    | Show Showing
    | Install String
    | Update (Maybe String)
    | Open String
    | AskRemove String
    | Chose Data
    | CancelRemove
    | Remove String
    | Refresh
    | Typed String String
    | Join String
    | SignIn String
    | CancelSignIn String
    | Asking String


{-| What the Store asks of the shell around it: to open an installed app's module, to put a new app on Home and open it when it has something to connect, to take a removed one off Home, or to ask an agent in a new chat.
-}
type Order
    = OpenApp String
    | Arrived { opens : String, landing : Landing }
    | Left String
    | AskAgent String


{-| Where the person is taken when an app is installed: to the app, which has a service to connect, or nowhere.
-}
type Landing
    = OnItsScreen
    | InTheStore


empty : Model
empty =
    { showing = Browse
    , search = ""
    , shelf = AllApps
    , apps = Loading
    , stores = []
    , pinning = OpenSources
    , unread = []
    , pages = Dict.empty
    , owned = Loading
    , notice = Nothing
    , removal = NotRemoving
    , links = Dict.empty
    , drafts = Dict.empty
    , joins = Dict.empty
    , firsts = Dict.empty
    , installing = Nothing
    }


kinds : List ( String, String )
kinds =
    [ ( "view", "Views" ), ( "canvas", "Canvas" ), ( "game", "Games" ), ( "server", "Servers" ), ( "filesystem", "Filesystems" ), ( "agent", "Agents" ), ( "layer", "Layers" ) ]


call : String -> String -> List ( String, Encode.Value ) -> Command
call key tool fields =
    ToolCall { call = "store:" ++ key, integration = "store", tool = tool, arguments = Encode.object fields }


refreshed : Model -> List Command
refreshed model =
    call "search" "search" []
        :: call "installed" "installed" []
        :: (case model.showing of
                Page name ->
                    [ call ("app:" ++ name) "app" [ ( "name", Encode.string name ) ] ]

                Browse ->
                    []

                Owned ->
                    []
           )


{-| The Store opened on what the person's words asked for.
-}
said : Protocol.StoreView -> String -> Model -> ( Model, List Command )
said asked words model =
    case asked of
        Protocol.StoreBrowse browse ->
            opened Browse { model | search = browse.search, shelf = Maybe.withDefault AllApps (Maybe.map OfKind browse.kind), notice = Just (Said words) }

        Protocol.StoreAppPage page ->
            opened (Page page.app) { model | notice = Just (Said words) }

        Protocol.StoreInstalledApps ->
            opened Owned { model | notice = Just (Said words) }


{-| What the journal says an install, update or removal came to, as the Store's line.
-}
journaled : Protocol.Body -> Model -> Model
journaled body model =
    case body of
        Protocol.AppInstalled installed ->
            { model | notice = Just (Said (installed.app ++ " " ++ installed.version ++ " is installed.")) }

        Protocol.AppUpdated updated ->
            { model | notice = Just (Said (updated.app ++ " is updated from " ++ updated.from ++ " to " ++ updated.version ++ ".")) }

        Protocol.AppRemoved removed ->
            { model | notice = Just (Said (removed.app ++ " " ++ removed.version ++ " is removed.")) }

        _ ->
            model


{-| The Store on its integrations, every word of a search let go.
-}
integrations : Model -> Model
integrations model =
    { model | search = "", shelf = Integrations, notice = Nothing }


opened : Showing -> Model -> ( Model, List Command )
opened showing model =
    let
        next =
            { model | showing = showing, removal = NotRemoving }
    in
    ( next, refreshed next )


ownedApp : String -> Model -> Maybe Installed
ownedApp name model =
    case model.owned of
        Loaded apps ->
            List.head (List.filter (\app -> app.name == name) apps)

        _ ->
            Nothing


update : Msg -> Model -> ( Model, List Command, Maybe Order )
update msg model =
    let
        firstAgain : String -> ( Model, List Command )
        firstAgain opens =
            case model.owned of
                Loaded apps ->
                    List.foldl
                        (\app ( next, commands ) ->
                            if app.opens == opens && Dict.get (Maybe.withDefault "" (Maybe.map .integration app.connecting)) model.links == Just Linked then
                                ( { next | firsts = Dict.insert app.name Loading next.firsts }, call ("first:" ++ app.name) "first" [ ( "name", Encode.string app.name ) ] :: commands )

                            else
                                ( next, commands )
                        )
                        ( model, [] )
                        apps

                _ ->
                    ( model, [] )

        variables : Joining -> List String
        variables joining =
            case joining of
                TokenFrom token ->
                    [ token.variable ]

                FieldsOf fields ->
                    List.map .variable fields

                SignsIn ->
                    []

                OwnSignIn _ ->
                    []
    in
    case msg of
        Searched text ->
            ( { model | search = text, showing = Browse }, [], Nothing )

        Picked shelf ->
            ( { model | shelf = shelf, showing = Browse }, [], Nothing )

        Show showing ->
            let
                ( next, commands ) =
                    opened showing { model | notice = Nothing }
            in
            ( next, commands, Nothing )

        Install name ->
            ( { model | notice = Just (Said "Asking the store…"), installing = Just name }, [ call ("install:" ++ name) "install" [ ( "name", Encode.string name ) ] ], Nothing )

        Update chosen ->
            ( { model | notice = Just (Said "Looking for updates…") }
            , [ call "update" "update" (List.map (\name -> ( "name", Encode.string name )) (Maybe.withDefault [] (Maybe.map List.singleton chosen))) ]
            , Nothing
            )

        Open opens ->
            let
                ( next, commands ) =
                    firstAgain opens
            in
            ( next, commands, Just (OpenApp opens) )

        AskRemove name ->
            ( { model | removal = Removing name KeepData }, [], Nothing )

        Chose data ->
            case model.removal of
                Removing name _ ->
                    ( { model | removal = Removing name data }, [], Nothing )

                NotRemoving ->
                    ( model, [], Nothing )

        CancelRemove ->
            ( { model | removal = NotRemoving }, [], Nothing )

        Remove name ->
            case model.removal of
                Removing removing data ->
                    ( { model | removal = NotRemoving, notice = Just (Said ("Removing " ++ removing ++ "…")) }
                    , [ call ("remove:" ++ name)
                            "remove"
                            [ ( "name", Encode.string name )
                            , ( "data"
                              , Encode.string
                                    (case data of
                                        KeepData ->
                                            "keep"

                                        DeleteData ->
                                            "delete"
                                    )
                              )
                            ]
                      ]
                    , Nothing
                    )

                NotRemoving ->
                    ( model, [], Nothing )

        Refresh ->
            ( { model | notice = Nothing }, refreshed model, Nothing )

        Typed key value ->
            ( { model | drafts = Dict.insert key value model.drafts }, [], Nothing )

        Join name ->
            case Maybe.andThen .connecting (ownedApp name model) of
                Just connecting ->
                    let
                        sent variable =
                            Maybe.map (\value -> IntegrationSecret { integration = connecting.integration, variable = variable, value = String.trim value }) (Dict.get (connecting.integration ++ "/" ++ variable) model.drafts)
                    in
                    ( { model | joins = Dict.insert name Sent model.joins, drafts = Dict.filter (\key _ -> not (String.startsWith (connecting.integration ++ "/") key)) model.drafts }
                    , List.filterMap sent (variables connecting.joining)
                    , Nothing
                    )

                Nothing ->
                    ( model, [], Nothing )

        SignIn name ->
            ( { model | joins = Dict.insert name SigningIn model.joins }, [], Nothing )

        CancelSignIn name ->
            ( { model | joins = Dict.remove name model.joins }, [], Nothing )

        Asking words ->
            ( model, [], Just (AskAgent words) )


{-| The integrations catalog read for the apps' links, and the first screens of the apps that are now connected asked for.
-}
linked : Decode.Value -> Model -> ( Model, List Command )
linked catalog model =
    let
        link =
            Protocol.constructorDecoder
                |> Decode.andThen
                    (\constructor ->
                        case constructor of
                            "ready" ->
                                Decode.succeed Linked

                            "starting" ->
                                Decode.succeed Starting

                            "needs_secrets" ->
                                Decode.succeed Lacking

                            "needs_auth" ->
                                Decode.index 1 (Decode.map SignInAt (Decode.field "url" Decode.string))

                            "authorizing" ->
                                Decode.index 1 (Decode.map SignInAt (Decode.field "url" Decode.string))

                            "off" ->
                                Decode.succeed (Down "It is turned off. Turn it on in Integrations.")

                            _ ->
                                Decode.succeed (Down "Its server did not take it. Check what you gave, then connect again.")
                    )

        links =
            Dict.fromList
                (List.filterMap identity
                    (Result.withDefault []
                        (Decode.decodeValue (Decode.list (Decode.oneOf [ Decode.map Just (Decode.map2 Tuple.pair (Decode.field "name" Decode.string) (Decode.field "link" link)), Decode.succeed Nothing ])) catalog)
                    )
                )
    in
    asked { model | links = links }


asked : Model -> ( Model, List Command )
asked model =
    case model.owned of
        Loaded apps ->
            List.foldl
                (\app ( next, commands ) ->
                    case ( Maybe.map .opening app.connecting, Maybe.andThen (\connecting -> Dict.get connecting.integration next.links) app.connecting, Dict.get app.name next.firsts ) of
                        ( Just RowsFirst, Just Linked, Nothing ) ->
                            ( { next | firsts = Dict.insert app.name Loading next.firsts, joins = Dict.remove app.name next.joins }, call ("first:" ++ app.name) "first" [ ( "name", Encode.string app.name ) ] :: commands )

                        ( _, Just Linked, _ ) ->
                            ( { next | joins = Dict.remove app.name next.joins }, commands )

                        _ ->
                            ( next, commands )
                )
                ( model, [] )
                apps

        _ ->
            ( model, [] )


text : String -> Decode.Decoder String
text key =
    Decode.oneOf [ Decode.field key Decode.string, Decode.succeed "" ]


maybeText : String -> Decode.Decoder (Maybe String)
maybeText key =
    Decode.oneOf [ Decode.field key (Decode.nullable Decode.string), Decode.succeed Nothing ]


texts : String -> Decode.Decoder (List String)
texts key =
    Decode.oneOf [ Decode.field key (Decode.list Decode.string), Decode.succeed [] ]


listingDecoder : Decode.Decoder Listing
listingDecoder =
    Decode.map8 (\name title summary author store kindsOf tags version -> { name = name, title = title, summary = summary, author = author, store = store, kinds = kindsOf, category = Nothing, icon = Nothing, tags = tags, version = version, size = 0, installed = Nothing, update = Nothing, opens = Nothing, feeds = Nothing })
        (text "name")
        (text "title")
        (text "summary")
        (text "author")
        (text "store")
        (texts "kinds")
        (texts "tags")
        (text "version")
        |> Decode.andThen
            (\listing ->
                Decode.map7 (\size installed newer opens category icon feeds -> { listing | size = size, installed = installed, update = newer, opens = opens, category = category, icon = icon, feeds = feeds })
                    (Decode.oneOf [ Decode.field "size" Decode.int, Decode.succeed 0 ])
                    (maybeText "installed")
                    (maybeText "update")
                    (maybeText "opens")
                    (Decode.map
                        (\slug ->
                            case slug of
                                "developer-tools" ->
                                    Just DeveloperTools

                                "browser" ->
                                    Just Browsing

                                "docs" ->
                                    Just Docs

                                "productivity" ->
                                    Just Productivity

                                "games" ->
                                    Just Games

                                "utilities" ->
                                    Just Utilities

                                _ ->
                                    Nothing
                        )
                        (text "category")
                    )
                    (maybeText "icon")
                    (maybeText "feeds")
            )


sealDecoder : Decode.Decoder Seal
sealDecoder =
    Decode.andThen
        (\seal ->
            case seal of
                "verified" ->
                    Decode.map Verified (text "author")

                "unknown_author" ->
                    Decode.map2 UnknownKey (text "author") (text "key")

                "refused" ->
                    Decode.map Refused (text "said")

                _ ->
                    Decode.succeed Unsigned
        )
        (text "seal")


detailDecoder : Decode.Decoder Detail
detailDecoder =
    Decode.map8 Detail
        listingDecoder
        (texts "rights")
        (text "licence")
        (text "key")
        (Decode.oneOf [ Decode.field "seal" sealDecoder, Decode.succeed Unsigned ])
        (Decode.oneOf [ Decode.at [ "seal", "said" ] Decode.string, Decode.succeed "" ])
        (Decode.oneOf [ Decode.field "releases" (Decode.list (Decode.map3 Release (text "version") (Decode.oneOf [ Decode.field "size" Decode.int, Decode.succeed 0 ]) (text "hash"))), Decode.succeed [] ])
        (texts "screenshots")
        |> Decode.andThen (\detail -> Decode.map2 detail (Decode.oneOf [ Decode.field "data" (Decode.nullable Decode.int), Decode.succeed Nothing ]) (Decode.maybe (Decode.field "page" soldDecoder)))


soldDecoder : Decode.Decoder Sold
soldDecoder =
    let
        ask =
            Decode.map3
                (\words reach from ->
                    { words = words
                    , reach =
                        case ( reach, from ) of
                            ( "writes", _ ) ->
                                "Asks you before it writes"

                            ( _, Just source ) ->
                                "Reads " ++ source

                            ( _, Nothing ) ->
                                "Reads"
                    }
                )
                (text "ask")
                (text "reach")
                (maybeText "from")
    in
    Decode.map7 Sold
        (text "promise")
        (text "by")
        (Decode.oneOf [ Decode.field "screens" (Decode.list (Decode.map2 Ui.AppPage.Screen (text "caption") (Decode.field "rows" (Decode.list rowDecoder)))), Decode.succeed [] ])
        (Decode.field "asks" (Decode.list ask))
        (Decode.field "facts" (Decode.list (Decode.map2 Ui.AppPage.Fact (text "title") (text "says"))))
        (texts "reach")
        (maybeText "feeds")


rowDecoder : Decode.Decoder Ui.AppPage.Row
rowDecoder =
    let
        tone =
            Decode.map
                (\word ->
                    case word of
                        "green" ->
                            Ui.AppPage.Green

                        "red" ->
                            Ui.AppPage.Red

                        "blue" ->
                            Ui.AppPage.Blue

                        "purple" ->
                            Ui.AppPage.Purple

                        _ ->
                            Ui.AppPage.Gray
                )
                Decode.string
    in
    Decode.map5
        (\toned title under pill note ->
            { tone = toned
            , title = title
            , under = under
            , right = Maybe.withDefault (Maybe.withDefault Ui.AppPage.Bare (Maybe.map Ui.AppPage.Note note)) (Maybe.map Ui.AppPage.Pill pill)
            }
        )
        (Decode.field "tone" tone)
        (text "title")
        (maybeText "under")
        (maybeText "pill")
        (maybeText "note")


installedDecoder : Decode.Decoder Installed
installedDecoder =
    let
        connectingDecoder : Decode.Decoder Connecting
        connectingDecoder =
            let
                joining =
                    Protocol.constructorDecoder
                        |> Decode.andThen
                            (\constructor ->
                                case constructor of
                                    "token" ->
                                        Decode.index 1
                                            (Decode.map4 (\variable site link placeholder -> TokenFrom { variable = variable, site = site, link = link, placeholder = placeholder })
                                                (text "variable")
                                                (text "site")
                                                (maybeText "link")
                                                (text "placeholder")
                                            )

                                    "fields" ->
                                        Decode.index 1 (Decode.field "fields" (Decode.map FieldsOf (Decode.list (Decode.map3 (\variable label placeholder -> { variable = variable, label = label, placeholder = placeholder }) (text "variable") (text "label") (text "placeholder")))))

                                    "own" ->
                                        Decode.index 1 (Decode.map OwnSignIn (text "how"))

                                    _ ->
                                        Decode.succeed SignsIn
                            )
            in
            Decode.map3 Connecting
                (text "integration")
                (Decode.field "joined" joining)
                (Decode.map
                    (\first ->
                        case first of
                            "rows" ->
                                RowsFirst

                            _ ->
                                EntryFirst
                    )
                    (text "first")
                )
    in
    Decode.map8 (\name title opens version author kindsOf source seal -> { name = name, title = title, opens = opens, version = version, author = author, kinds = kindsOf, source = source, seal = seal, data = 0, update = Nothing, icon = Nothing, sold = Nothing, connecting = Nothing })
        (text "name")
        (text "title")
        (text "opens")
        (text "version")
        (text "author")
        (texts "kinds")
        (text "source")
        (Decode.oneOf [ Decode.field "seal" sealDecoder, Decode.succeed Unsigned ])
        |> Decode.andThen
            (\installed ->
                Decode.map5 (\data newer icon sold connecting -> { installed | data = data, update = newer, icon = icon, sold = sold, connecting = connecting })
                    (Decode.oneOf [ Decode.field "data" Decode.int, Decode.succeed 0 ])
                    (maybeText "update")
                    (maybeText "icon")
                    (Decode.maybe (Decode.field "page" soldDecoder))
                    (Decode.maybe (Decode.field "connect" connectingDecoder))
            )


answered : String -> Result String Decode.Value -> Model -> ( Model, List Command, Maybe Order )
answered key outcome model =
    let
        answeredPlainly : ( Model, List Command )
        answeredPlainly =
            let
                decoded decoder found =
                    case Result.andThen (\value -> Result.mapError Decode.errorToString (Decode.decodeValue decoder value)) outcome of
                        Ok result ->
                            found result

                        Err problem ->
                            ( { model | notice = Just (Failed problem) }, [] )

                saying =
                    Decode.field "said" Decode.string
            in
            case String.split ":" (String.dropLeft 6 key) of
                [ "search" ] ->
                    case outcome of
                        Err problem ->
                            ( { model | apps = Broken problem }, [] )

                        Ok _ ->
                            decoded
                                (Decode.map4 (\apps stores pinning unread -> { model | apps = Loaded apps, stores = stores, pinning = pinning, unread = unread })
                                    (Decode.field "apps" (Decode.list listingDecoder))
                                    (Decode.oneOf [ Decode.field "stores" (Decode.list (Decode.map3 Source (text "name") (text "title") (Decode.oneOf [ Decode.field "apps" Decode.int, Decode.succeed 0 ]))), Decode.succeed [] ])
                                    (Decode.map
                                        (\pinned ->
                                            if pinned then
                                                PinnedByOrganisation

                                            else
                                                OpenSources
                                        )
                                        (Decode.oneOf [ Decode.field "pinned" Decode.bool, Decode.succeed False ])
                                    )
                                    (Decode.oneOf [ Decode.field "unread" (Decode.list (Decode.map2 Tuple.pair (text "store") (text "why"))), Decode.succeed [] ])
                                )
                                (\next -> ( next, [] ))

                [ "installed" ] ->
                    case outcome of
                        Err problem ->
                            ( { model | owned = Broken problem }, [] )

                        Ok _ ->
                            ( model, [] )

                [ "app", name ] ->
                    case Result.andThen (\value -> Result.mapError Decode.errorToString (Decode.decodeValue detailDecoder value)) outcome of
                        Ok detail ->
                            ( { model | pages = Dict.insert name (Loaded detail) model.pages }, [] )

                        Err problem ->
                            ( { model | pages = Dict.insert name (Broken problem) model.pages }, [] )

                [ "install", _ ] ->
                    decoded saying (\words -> ( { model | notice = Just (Said words) }, refreshed model ))

                [ "update" ] ->
                    decoded (Decode.field "apps" (Decode.list (Decode.map2 Tuple.pair (maybeText "name") (text "result"))))
                        (\results ->
                            ( { model
                                | notice =
                                    Just
                                        (Said
                                            (case results of
                                                [] ->
                                                    "No apps are installed from a store."

                                                _ ->
                                                    String.join " "
                                                        (List.map
                                                            (\( name, result ) ->
                                                                case name of
                                                                    Just app ->
                                                                        app ++ ": " ++ result

                                                                    Nothing ->
                                                                        result
                                                            )
                                                            results
                                                        )
                                            )
                                        )
                              }
                            , refreshed model
                            )
                        )

                [ "remove", _ ] ->
                    decoded saying (\words -> ( { model | notice = Just (Said words) }, refreshed model ))

                _ ->
                    ( model, [] )

        firstDecoder : Decode.Decoder FirstScreen
        firstDecoder =
            Decode.map3 FirstScreen (text "title") (text "count") (Decode.field "rows" (Decode.list rowDecoder))
    in
    case ( String.split ":" (String.dropLeft 6 key), outcome ) of
        ( [ "installed" ], Ok value ) ->
            case Decode.decodeValue (Decode.field "apps" (Decode.list installedDecoder)) value of
                Ok owned ->
                    let
                        ( next, commands ) =
                            asked { model | owned = Loaded owned }

                        fresh =
                            Maybe.andThen (\name -> List.head (List.filter (\app -> app.name == name) owned)) model.installing
                    in
                    ( Maybe.withDefault next (Maybe.map (\_ -> { next | installing = Nothing }) fresh), commands, Maybe.map (\app -> Arrived { opens = app.opens, landing = Maybe.withDefault InTheStore (Maybe.map (\_ -> OnItsScreen) app.connecting) }) fresh )

                Err problem ->
                    ( { model | notice = Just (Failed (Decode.errorToString problem)) }, [], Nothing )

        ( [ "remove", name ], Ok _ ) ->
            let
                ( next, commands ) =
                    answeredPlainly
            in
            ( next, commands, Maybe.map (\app -> Left app.opens) (ownedApp name model) )

        ( [ "first", name ], _ ) ->
            ( { model
                | firsts =
                    Dict.insert name
                        (case Result.andThen (\value -> Result.mapError Decode.errorToString (Decode.decodeValue firstDecoder value)) outcome of
                            Ok first ->
                                Loaded first

                            Err problem ->
                                Broken problem
                        )
                        model.firsts
              }
            , []
            , Nothing
            )

        _ ->
            let
                ( next, commands ) =
                    answeredPlainly
            in
            ( next, commands, Nothing )


sizeText : Int -> String
sizeText bytes =
    if bytes < 1024 then
        String.fromInt bytes ++ " B"

    else if bytes < 1024 * 1024 then
        String.fromInt ((bytes + 512) // 1024) ++ " KB"

    else
        String.fromInt ((bytes + 524288) // 1048576) ++ " MB"


kindIcon : String -> String
kindIcon kind =
    case kind of
        "game" ->
            "game--console"

        "canvas" ->
            "paint-brush"

        "server" ->
            "server--proxy"

        "filesystem" ->
            "folder"

        "agent" ->
            "bot"

        "layer" ->
            "layers"

        _ ->
            "dashboard"


kindWord : String -> String
kindWord kind =
    Maybe.withDefault kind (Maybe.map Tuple.second (List.head (List.filter (\( known, _ ) -> known == kind) kinds)))


button : String -> String -> String -> Msg -> Html Msg
button kind label key msg =
    Html.node "cds-button" [ attribute "kind" kind, attribute "size" "sm", attribute "data-store" key, Html.Events.onClick msg ] [ Html.text label ]


tag : String -> String -> Html msg
tag colour label =
    Html.span [ class ("cds--tag cds--tag--sm cds--tag--" ++ colour) ] [ Html.span [ class "cds--tag__label" ] [ Html.text label ] ]


sealLine : Seal -> Html msg
sealLine seal =
    let
        line glyph tone words =
            Html.span [ class ("store-seal cds--type-body-compact-01 " ++ tone) ] [ Widget.icon glyph [], Html.span [] [ Html.text words ] ]
    in
    case seal of
        Verified author ->
            line "certificate--check" "store-seal-verified" ("Verified · " ++ author)

        UnknownKey author _ ->
            line "warning--alt--filled" "store-seal-unknown" ("Unknown key · " ++ author)

        Unsigned ->
            line "warning--alt--filled" "store-seal-unknown" "Unsigned"

        Refused _ ->
            line "error--filled" "store-seal-refused" "Refused"


action : Listing -> Html Msg
action listing =
    case ( listing.installed, listing.update, listing.opens ) of
        ( Just _, Just newer, _ ) ->
            button "secondary" ("Update to " ++ newer) ("update-" ++ listing.name) (Update (Just listing.name))

        ( Just _, Nothing, Just opens ) ->
            button "ghost" "Open" ("open-" ++ listing.name) (Open opens)

        ( Just _, Nothing, Nothing ) ->
            tag "gray" "Installed"

        ( Nothing, _, _ ) ->
            button "tertiary" "Install" ("install-" ++ listing.name) (Install listing.name)


matches : Model -> Listing -> Bool
matches model listing =
    let
        words =
            String.words (String.toLower model.search)

        haystack =
            String.toLower (String.join " " (listing.name :: listing.title :: listing.summary :: listing.author :: listing.tags))
    in
    List.all (\word -> String.contains word haystack) words
        && (case model.shelf of
                AllApps ->
                    True

                OfKind kind ->
                    List.member kind listing.kinds

                Integrations ->
                    listing.feeds /= Nothing
           )


rows : List (Html Msg) -> Html Msg
rows items =
    Html.ul [ class "store-rows" ] items


glyph : Int -> Listing -> Html Msg
glyph size listing =
    Maybe.withDefault (Widget.icon (kindIcon (Maybe.withDefault "view" (List.head listing.kinds))) [])
        (Maybe.map (\source -> Html.img [ src source, attribute "alt" "", Html.Attributes.width size, Html.Attributes.height size ] []) listing.icon)


labels : Listing -> List String
labels listing =
    let
        word category =
            case category of
                DeveloperTools ->
                    "Developer tools"

                Browsing ->
                    "Browser"

                Docs ->
                    "Docs"

                Productivity ->
                    "Productivity"

                Games ->
                    "Games"

                Utilities ->
                    "Utilities"
    in
    List.foldr (\label kept -> if List.member label kept then kept else label :: kept) [] (List.map word (List.filterMap identity [ listing.category ]) ++ List.map kindWord listing.kinds)


row : Listing -> Html Msg
row listing =
    Html.li [ class "store-row", attribute "data-app" listing.name ]
        [ Html.div [ class "store-glyph" ] [ glyph 32 listing ]
        , Html.a
            [ class "store-row-main"
            , attribute "href" "#"
            , Html.Events.preventDefaultOn "click" (Decode.succeed ( Show (Page listing.name), True ))
            ]
            [ Html.span [ class "store-row-title cds--type-heading-compact-01" ] [ Html.text listing.title ]
            , Html.span [ class "store-row-summary cds--type-body-compact-01" ] [ Html.text listing.summary ]
            , Html.span [ class "store-row-meta cds--type-label-01" ]
                (Html.span [] [ Html.text listing.author ]
                    :: Html.span [ class "store-mono" ] [ Html.text listing.version ]
                    :: List.map (\word -> Html.span [] [ Html.text word ]) (labels listing)
                )
            ]
        , Html.div [ class "store-row-action" ] [ action listing ]
        ]


browse : Model -> Html Msg
browse model =
    let
        chip value label =
            Html.button
                [ class
                    ("cds--tag cds--tag--sm cds--tag--selectable store-kind"
                        ++ (if model.shelf == value then
                                " cds--tag--selectable-selected"

                            else
                                ""
                           )
                    )
                , attribute "aria-pressed"
                    (if model.shelf == value then
                        "true"

                     else
                        "false"
                    )
                , attribute "data-kind"
                    (case value of
                        AllApps ->
                            "all"

                        OfKind kind ->
                            kind

                        Integrations ->
                            "integrations"
                    )
                , Html.Events.onClick (Picked value)
                ]
                [ Html.span [ class "cds--tag__label" ] [ Html.text label ] ]
    in
    Html.div [ class "store-browse" ]
        [ Html.div [ class "store-kinds", attribute "role" "group", attribute "aria-label" "Kinds" ]
            (chip AllApps "All" :: chip Integrations "Integrations" :: List.map (\( value, label ) -> chip (OfKind value) label) kinds)
        , case model.apps of
            Loading ->
                Skeleton.rows 5

            Broken problem ->
                Html.div [ class "store-empty" ]
                    [ Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "The stores could not be read." ]
                    , Html.p [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text problem ]
                    ]

            Loaded apps ->
                case List.filter (matches model) apps of
                    [] ->
                        Html.div [ class "store-empty" ]
                            [ Html.p [ class "cds--type-heading-compact-01" ]
                                [ Html.text
                                    (if List.isEmpty apps then
                                        "No store lists any apps yet."

                                     else
                                        "Nothing matches."
                                    )
                                ]
                            , Html.p [ class "cds--type-body-compact-01 tone-muted" ]
                                [ Html.text
                                    (if List.isEmpty apps then
                                        "Add a store to store.sources in your settings, or publish one with teaide app publish."

                                     else
                                        "Try fewer words, or another kind."
                                    )
                                ]
                            ]

                    found ->
                        rows (List.map row found)
        ]


removing : Model -> String -> String -> List (Html Msg)
removing model name title =
    case model.removal of
        Removing chosen data ->
            if chosen == name then
                [ Html.div [ class "store-remove", id "store-remove", attribute "role" "group", attribute "aria-label" ("Remove " ++ title) ]
                    [ Html.p [ class "cds--type-heading-compact-01" ] [ Html.text ("Remove " ++ title ++ "?") ]
                    , Html.p [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text "Its code goes. Its data folder is yours: keep it for a later install, or delete it now." ]
                    , Html.node "cds-radio-button-group"
                        [ attribute "orientation" "vertical"
                        , attribute "name" ("store-data-" ++ name)
                        , attribute "legend-text" "Its data"
                        , attribute "value"
                            (case data of
                                KeepData ->
                                    "keep"

                                DeleteData ->
                                    "delete"
                            )
                        , Html.Events.on "cds-radio-button-group-changed"
                            (Decode.map
                                (\value ->
                                    if value == "delete" then
                                        Chose DeleteData

                                    else
                                        Chose KeepData
                                )
                                (Decode.at [ "detail", "value" ] Decode.string)
                            )
                        ]
                        [ Html.node "cds-radio-button" [ attribute "value" "keep", attribute "label-text" "Keep its data" ] []
                        , Html.node "cds-radio-button" [ attribute "value" "delete", attribute "label-text" "Delete its data" ] []
                        ]
                    , Html.div [ class "store-pair" ]
                        [ button "secondary" "Cancel" "remove-cancel" CancelRemove
                        , button "danger" "Remove" "remove-confirm" (Remove name)
                        ]
                    ]
                ]

            else
                []

        NotRemoving ->
            []


page : Model -> String -> Html Msg
page model name =
    let
        plainPage : Detail -> Html Msg
        plainPage detail =
                    let
                        fact label value =
                            Html.div [ class "store-fact" ]
                                [ Html.dt [ class "cds--type-label-01 tone-muted" ] [ Html.text label ]
                                , Html.dd [ class "cds--type-body-compact-01" ] [ value ]
                                ]

                        listing =
                            detail.listing

                        decisions =
                            case ( listing.installed, listing.update, listing.opens ) of
                                ( Nothing, _, _ ) ->
                                    [ button "primary" "Install" "install" (Install listing.name) ]

                                ( Just _, newer, opens ) ->
                                    List.filterMap identity
                                        [ Just (button "ghost" "Remove" "remove" (AskRemove listing.name))
                                        , Maybe.map (\opening -> button "secondary" "Open" "open" (Open opening)) opens
                                        , Maybe.map (\version -> button "primary" ("Update to " ++ version) "update" (Update (Just listing.name))) newer
                                        ]
                    in
                    Html.div [ class "store-page", id "store-page", attribute "data-app" listing.name ]
                        ([ back
                         , Html.div [ class "store-page-head" ]
                            [ Html.div [ class "store-glyph store-glyph-large" ] [ glyph 48 listing ]
                            , Html.div [ class "store-page-title" ]
                                [ Html.h2 [ class "cds--type-heading-03" ] [ Html.text listing.title ]
                                , Html.p [ class "cds--type-body-01 tone-muted" ] [ Html.text listing.summary ]
                                , Html.div [ class "store-page-tags" ] (sealLine detail.seal :: List.map (tag "outline") (labels listing) ++ List.map (tag "gray") listing.tags)
                                ]
                            , Html.div [ class "store-pair store-page-actions" ] decisions
                            ]
                         ]
                            ++ removing model listing.name listing.title
                            ++ [ Html.div [ class "store-page-grid" ]
                                    [ Html.div [ class "store-page-main" ]
                                        [ case detail.screenshots of
                                            [] ->
                                                Html.div [ class "store-shots store-shots-none" ]
                                                    [ Widget.icon "image" [], Html.span [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text "No screenshots were published with it." ] ]

                                            shots ->
                                                Html.div [ class "store-shots" ] (List.indexedMap (\at shot -> Html.img [ src shot, attribute "alt" (listing.title ++ ", screenshot " ++ String.fromInt (at + 1)), attribute "loading" "lazy" ] []) shots)
                                        , Html.section [ class "store-section", attribute "aria-label" "Rights" ]
                                            [ Html.h3 [ class "cds--type-heading-compact-01" ] [ Html.text "Rights" ]
                                            , Html.p [ class "cds--type-body-compact-01 tone-muted" ]
                                                [ Html.text
                                                    (if List.isEmpty detail.rights then
                                                        "It asks for no rights: it only draws. Installing it still asks you first."

                                                     else
                                                        "Installing asks you for these, on the same card."
                                                    )
                                                ]
                                            , Html.ul [ class "cds--list--unordered store-rights" ] (List.map (\line -> Html.li [ class "cds--list__item" ] [ Html.text line ]) detail.rights)
                                            ]
                                        , Html.section [ class "store-section", attribute "aria-label" "Versions" ]
                                            [ Html.h3 [ class "cds--type-heading-compact-01" ] [ Html.text "Versions" ]
                                            , Html.ul [ class "store-releases" ]
                                                (List.map
                                                    (\release ->
                                                        Html.li [ class "store-release" ]
                                                            [ Html.span [ class "store-mono cds--type-code-01" ] [ Html.text release.version ]
                                                            , Html.span [ class "cds--type-label-01 tone-muted" ] [ Html.text (sizeText release.size) ]
                                                            , Html.span [ class "store-hash cds--type-code-01 tone-muted" ] [ Html.text release.hash ]
                                                            ]
                                                    )
                                                    detail.releases
                                                )
                                            ]
                                        ]
                                    , Html.dl [ class "store-facts" ]
                                        ([ fact "Seal" (Html.span [] [ sealLine detail.seal, Html.span [ class "store-checked cds--type-label-01 tone-muted" ] [ Html.text detail.checked ] ])
                                         , fact "Author" (Html.text listing.author)
                                         , fact "Key" (Html.span [ class "store-key cds--type-code-01" ] [ Html.text detail.key ])
                                         , fact "Store" (Html.text listing.store)
                                         , fact "Version" (Html.span [ class "store-mono" ] [ Html.text listing.version ])
                                         , fact "Size" (Html.text (sizeText listing.size))
                                         , fact "Licence" (Html.text detail.licence)
                                         ]
                                            ++ (case ( listing.installed, detail.data ) of
                                                    ( Just version, data ) ->
                                                        [ fact "Installed" (Html.span [ class "store-mono" ] [ Html.text version ])
                                                        , fact "Its data" (Html.text (sizeText (Maybe.withDefault 0 data)))
                                                        ]

                                                    ( Nothing, _ ) ->
                                                        []
                                               )
                                        )
                                    ]
                               ]
                        )

        sellingPage : Detail -> Sold -> Html Msg
        sellingPage detail sold =
            let
                listing =
                    detail.listing
            in
            Ui.AppPage.page
                { app = listing.name
                , icon = listing.icon
                , title = listing.title
                , promise = sold.promise
                , meta =
                    (case detail.seal of
                        Verified _ ->
                            Ui.AppPage.Verified sold.by

                        UnknownKey author _ ->
                            Ui.AppPage.Plain ("Unknown key · " ++ author)

                        Unsigned ->
                            Ui.AppPage.Plain "Unsigned"

                        Refused _ ->
                            Ui.AppPage.Plain "Refused"
                    )
                        :: List.map Ui.AppPage.Plain (List.take 1 (labels listing) ++ [ "Free" ])
                , actions =
                    case ( listing.installed, listing.update, listing.opens ) of
                        ( Nothing, _, _ ) ->
                            [ { label = "Install", slot = "install", weight = Ui.AppPage.Primary, onPress = Install listing.name } ]

                        ( Just _, newer, opens ) ->
                            List.filterMap identity
                                [ Maybe.map (\opening -> { label = "Open", slot = "open", weight = Ui.AppPage.Primary, onPress = Open opening }) opens
                                , Maybe.map (\version -> { label = "Update to " ++ version, slot = "update", weight = Ui.AppPage.Secondary, onPress = Update (Just listing.name) }) newer
                                , Just { label = "Remove", slot = "remove", weight = Ui.AppPage.Quiet, onPress = AskRemove listing.name }
                                ]
                , above = back :: removing model listing.name listing.title
                , screens = sold.screens
                , asks = List.map (\ask -> { words = ask.words, reach = ask.reach, onAsk = Asking ask.words }) sold.asks
                , facts = sold.facts
                }

        back =
            Html.a [ class "store-back cds--type-body-compact-01", attribute "href" "#", Html.Events.preventDefaultOn "click" (Decode.succeed ( Show Browse, True )) ]
                [ Widget.icon "arrow--left" [], Html.span [] [ Html.text "All apps" ] ]
    in
    case Dict.get name model.pages of
        Nothing ->
            Html.div [ class "store-page" ] [ back, Skeleton.title Skeleton.Half, Skeleton.lines 4 ]

        Just Loading ->
            Html.div [ class "store-page" ] [ back, Skeleton.title Skeleton.Half, Skeleton.lines 4 ]

        Just (Broken problem) ->
            Html.div [ class "store-page" ]
                [ back
                , Html.div [ class "store-empty" ]
                    [ Html.p [ class "cds--type-heading-compact-01" ] [ Html.text (name ++ " is not in your stores.") ]
                    , Html.p [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text problem ]
                    ]
                ]

        Just (Loaded detail) ->
            Maybe.withDefault (plainPage detail) (Maybe.map (sellingPage detail) detail.sold)


{-| An installed app's own window while it connects and once it is connected (board N), for an app whose store sold it with a page and whose server needs connecting.
-}
window : String -> Model -> Maybe { title : String, body : Html Msg }
window opens model =
    let
        windowed : Installed -> Sold -> Connecting -> Html Msg
        windowed app sold connecting =
            let
                link =
                    Dict.get connecting.integration model.links

                join =
                    Dict.get app.name model.joins

                draft variable =
                    Maybe.withDefault "" (Dict.get (connecting.integration ++ "/" ++ variable) model.drafts)

                typed variable =
                    Typed (connecting.integration ++ "/" ++ variable)

                press values =
                    case ( join, link ) of
                        ( Just Sent, Just (Down _) ) ->
                            if List.any (\value -> String.isEmpty (String.trim value)) values then
                                Ui.AppPage.Cannot

                            else
                                Ui.AppPage.Can (Join app.name)

                        ( Just Sent, _ ) ->
                            Ui.AppPage.Busy "Connecting…"

                        _ ->
                            if List.any (\value -> String.isEmpty (String.trim value)) values then
                                Ui.AppPage.Cannot

                            else
                                Ui.AppPage.Can (Join app.name)

                hostOf url =
                    Maybe.withDefault url (Maybe.andThen (String.split "/" >> List.head) (List.head (List.drop 1 (String.split "//" url))))
            in
            case link of
                Just Linked ->
                    Ui.AppPage.connected
                        { title = app.title
                        , feeds = sold.feeds
                        , first =
                            case connecting.opening of
                                EntryFirst ->
                                    Ui.AppPage.Surface ("tab:doc:widget:" ++ app.opens)

                                RowsFirst ->
                                    case Dict.get app.name model.firsts of
                                        Just (Loaded first) ->
                                            Ui.AppPage.Rows first

                                        Just (Broken why) ->
                                            Ui.AppPage.Unavailable why

                                        _ ->
                                            Ui.AppPage.Coming
                        , asks = List.map (\ask -> { words = ask.words, reach = ask.reach, onAsk = Asking ask.words }) sold.asks
                        }

                _ ->
                    Ui.AppPage.connect
                        { icon = app.icon
                        , title = app.title
                        , promise = sold.promise
                        , reach = sold.reach
                        , problem =
                            case link of
                                Just (Down words) ->
                                    Just words

                                _ ->
                                    Nothing
                        , joined =
                            case connecting.joining of
                                TokenFrom token ->
                                    Ui.AppPage.Token { site = token.site, link = token.link, placeholder = token.placeholder, value = draft token.variable, onInput = typed token.variable, press = press [ draft token.variable ] }

                                FieldsOf fields ->
                                    Ui.AppPage.Fields
                                        { fields = List.map (\field -> { label = field.label, placeholder = field.placeholder, value = draft field.variable, onInput = typed field.variable }) fields
                                        , press = press (List.map (\field -> draft field.variable) fields)
                                        }

                                SignsIn ->
                                    Ui.AppPage.SignInWith
                                        { service = app.title
                                        , signIn =
                                            case ( join, link ) of
                                                ( Just SigningIn, Just (SignInAt url) ) ->
                                                    Ui.AppPage.Waiting { host = hostOf url, onCancel = CancelSignIn app.name }

                                                ( Just SigningIn, _ ) ->
                                                    Ui.AppPage.Waiting { host = app.title, onCancel = CancelSignIn app.name }

                                                ( _, Just (SignInAt url) ) ->
                                                    Ui.AppPage.NotStarted { url = Just url, onStart = SignIn app.name }

                                                _ ->
                                                    Ui.AppPage.NotStarted { url = Nothing, onStart = SignIn app.name }
                                        }

                                OwnSignIn how ->
                                    Ui.AppPage.OwnSignIn how
                        }

        apps =
            case model.owned of
                Loaded found ->
                    found

                _ ->
                    []
    in
    List.head
        (List.filterMap
            (\app ->
                if app.opens == opens then
                    Maybe.map2 (\sold connecting -> { title = app.title, body = windowed app sold connecting }) app.sold app.connecting

                else
                    Nothing
            )
            apps
        )


owned : Model -> Html Msg
owned model =
    case model.owned of
        Loading ->
            Skeleton.rows 3

        Broken problem ->
            Html.div [ class "store-empty" ] [ Html.p [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text problem ] ]

        Loaded [] ->
            Html.div [ class "store-empty" ]
                [ Html.p [ class "cds--type-heading-compact-01" ] [ Html.text "Nothing is installed from a store yet." ]
                , Html.p [ class "cds--type-body-compact-01 tone-muted" ] [ Html.text "Browse the apps and install one; it asks you for its rights first." ]
                , button "tertiary" "Browse apps" "browse" (Show Browse)
                ]

        Loaded apps ->
            let
                updates =
                    List.length (List.filter (\app -> app.update /= Nothing) apps)
            in
            Html.div [ class "store-owned" ]
                [ Html.div [ class "store-owned-bar" ]
                    [ Html.p [ class "cds--type-body-compact-01 tone-muted" ]
                        [ Html.text
                            (case updates of
                                0 ->
                                    "Every app is up to date."

                                1 ->
                                    "1 update is available."

                                n ->
                                    String.fromInt n ++ " updates are available."
                            )
                        ]
                    , if updates > 0 then
                        button "primary" "Update all" "update-all" (Update Nothing)

                      else
                        Html.text ""
                    ]
                , Html.div [] (List.concatMap (\app -> removing model app.name app.title) apps)
                , rows
                    (List.map
                        (\app ->
                            Html.li [ class "store-row", attribute "data-app" app.name ]
                                [ Html.div [ class "store-glyph" ] [ Widget.icon (kindIcon (Maybe.withDefault "view" (List.head app.kinds))) [] ]
                                , Html.a [ class "store-row-main", attribute "href" "#", Html.Events.preventDefaultOn "click" (Decode.succeed ( Show (Page app.name), True )) ]
                                    [ Html.span [ class "store-row-title cds--type-heading-compact-01" ] [ Html.text app.title ]
                                    , Html.span [ class "store-row-meta cds--type-label-01" ]
                                        [ sealLine app.seal
                                        , Html.span [ class "store-mono" ] [ Html.text app.version ]
                                        , Html.span [] [ Html.text ("data " ++ sizeText app.data) ]
                                        , Html.span [] [ Html.text app.source ]
                                        ]
                                    ]
                                , Html.div [ class "store-row-action store-pair" ]
                                    (button "ghost" "Remove" ("remove-" ++ app.name) (AskRemove app.name)
                                        :: (case app.update of
                                                Just newer ->
                                                    [ button "secondary" ("Update to " ++ newer) ("update-" ++ app.name) (Update (Just app.name)) ]

                                                Nothing ->
                                                    [ button "secondary" "Open" ("open-" ++ app.name) (Open app.opens) ]
                                           )
                                    )
                                ]
                        )
                        apps
                    )
                ]


frame : ViewMode -> List (Html.Attribute Msg) -> Model -> List (Html Msg) -> Html Msg
frame mode attributes model body =
    let
        updates =
            case model.owned of
                Loaded apps ->
                    List.length (List.filter (\app -> app.update /= Nothing) apps)

                Loading ->
                    0

                Broken _ ->
                    0

        installedLabel =
            case ( model.owned, updates ) of
                ( Loaded [], 0 ) ->
                    "Installed"

                ( Loaded apps, 0 ) ->
                    "Installed · " ++ String.fromInt (List.length apps)

                ( Loaded _, n ) ->
                    "Installed · " ++ String.fromInt n ++ " to update"

                _ ->
                    "Installed"

        switched =
            case model.showing of
                Owned ->
                    "installed"

                Browse ->
                    "browse"

                Page _ ->
                    "browse"

        bar =
            Html.div [ class "store-bar" ]
            [ Html.node "cds-content-switcher"
                [ attribute "size" "sm"
                , attribute "low-contrast" ""
                , attribute "value" switched
                , class "store-switch"
                , Html.Events.on "cds-content-switcher-selected"
                    (Decode.map
                        (\value ->
                            if value == "installed" then
                                Show Owned

                            else
                                Show Browse
                        )
                        (Decode.at [ "detail", "item", "value" ] Decode.string)
                    )
                ]
                [ Html.node "cds-content-switcher-item" [ attribute "value" "browse" ] [ Html.text "Browse" ]
                , Html.node "cds-content-switcher-item" [ attribute "value" "installed" ] [ Html.text installedLabel ]
                ]
            , Html.node "cds-search"
                [ id "store-search"
                , class "store-search"
                , attribute "size" "sm"
                , attribute "label-text" "Search the stores"
                , attribute "placeholder" "Search apps, authors, tags"
                , attribute "close-button-label-text" "Clear"
                , property "value" (Encode.string model.search)
                , Html.Events.on "cds-search-input" (Decode.map Searched (Decode.at [ "detail", "value" ] Decode.string))
                ]
                []
            ]

        barred =
            case model.showing of
                Page name ->
                    case Dict.get name model.pages of
                        Just (Loaded { sold }) ->
                            Maybe.withDefault [ bar ] (Maybe.map (\_ -> []) sold)

                        _ ->
                            [ bar ]

                Browse ->
                    [ bar ]

                Owned ->
                    [ bar ]
    in
    Html.div (class "w-page store" :: attributes)
        ((case mode of
            DocumentView ->
                [ Widget.pageHeader
                    { title = "IDE Store"
                    , description = "Apps for TeaIDE from the stores in your settings. Each install shows you who signed it and the rights it asks for, and waits for your yes."
                    , aside =
                        List.map (\source -> tag "outline" (source.title ++ " · " ++ String.fromInt source.apps)) model.stores
                            ++ (case model.pinning of
                                    PinnedByOrganisation ->
                                        [ tag "blue" "Pinned by your organisation" ]

                                    OpenSources ->
                                        []
                               )
                            ++ List.map (\( store, _ ) -> tag "red" (store ++ " unread")) model.unread
                    , actions = [ button "ghost" "Refresh" "refresh" Refresh ]
                    }
                ]

            AppView ->
                []
         )
            ++ [ Html.div [ class "store-body" ]
                    (barred
                        ++ (case model.notice of
                                Just (Said words) ->
                                    [ Html.p [ class "store-notice cds--type-body-compact-01", id "store-notice", attribute "role" "status" ] [ Html.text words ] ]
        
                                Just (Failed problem) ->
                                    [ Html.p [ class "store-notice store-notice-failed cds--type-body-compact-01", id "store-notice", attribute "role" "alert" ] [ Widget.icon "error--filled" [], Html.text problem ] ]
        
                                Nothing ->
                                    []
                           )
                        ++ body
                    )
               ]
        )


view : Model -> Html Msg
view model =
    draw DocumentView model


appView : Model -> Html Msg
appView model =
    draw AppView model


draw : ViewMode -> Model -> Html Msg
draw mode model =
    frame mode [ id "store" ]
        model
        [ case model.showing of
            Browse ->
                browse model

            Page name ->
                page model name

            Owned ->
                owned model
        ]


skeleton : Html msg
skeleton =
    Html.div [ class "w-page store", id "store-loading", attribute "aria-busy" "true" ]
        [ Widget.pageHeader { title = "IDE Store", description = "", aside = [], actions = [] }
        , Html.div [ class "store-body" ] [ Skeleton.field, Skeleton.rows 5 ]
        ]
