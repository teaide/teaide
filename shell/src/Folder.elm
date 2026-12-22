module Folder exposing (Model, Msg, Next(..), Order(..), answered, opened, update, view)

{-| Open a folder (board O, `folder` and `open-wide`), opened by a folder path in Home's prompt.
-}

import Dict exposing (Dict)
import FolderFacts
import Html exposing (Html)
import Json.Decode as Decode
import Json.Encode as Encode
import Protocol exposing (Command(..))
import Ui.Sheet


type Load a
    = Loading
    | Loaded a
    | Broken String


{-| How a folder stands in git, as the core reads its HEAD.
-}
type Branch
    = OnBranch String
    | Detached String
    | Unborn String
    | NoRepository


type alias Entry =
    { name : String, path : String, branch : Branch, changed : Float }


type alias Commit =
    { subject : String, time : Float }


{-| Whether a folder's files were all counted, or the count stopped at the core's limit.
-}
type Extent
    = Whole
    | Partial


type alias Preview =
    { branch : Branch
    , changes : Maybe Int
    , commit : Maybe Commit
    , languages : List ( String, Int )
    , files : Int
    , bytes : Int
    , extent : Extent
    , chats : Int
    , readme : Maybe { name : String, lines : List String }
    }


{-| Whether the sheet is opening a folder: nothing yet, or the folder it asked the core to open.
-}
type Opening
    = Idle
    | Opening String


type alias Model =
    { home : String
    , now : Float
    , recents : List { name : String, path : String }
    , path : String
    , size : Ui.Sheet.Size
    , active : Int
    , listings : Dict String (Load (List Entry))
    , changes : Dict String (Load (Dict String Int))
    , previews : Dict String (Load Preview)
    , opening : Opening
    , problem : Maybe String
    }


type Msg
    = Typed String
    | Moved Int
    | Completed
    | Chose Entry
    | Opened Entry
    | Placed String
    | Resized
    | Closed
    | Handed
    | Ran


{-| What the sheet asks of the shell: a call to the core, a project's address to go to, or a field to focus.
-}
type Order
    = Call Command
    | Go String
    | Focus String


{-| After a step: the sheet stays, it closes with the words kept, or it hands the words to an agent.
-}
type Next
    = Stays Model
    | Leaves
    | Hands


fieldId : String
fieldId =
    "cs-folder"


call : String -> String -> String -> Order
call key tool path =
    Call (ToolCall { call = "folder:" ++ key ++ ":" ++ path, integration = "node", tool = tool, arguments = Encode.object [ ( "path", Encode.string path ) ] })


opened : { home : String, now : Float, recents : List { name : String, path : String } } -> String -> ( Model, List Order )
opened known path =
    listed
        { home = known.home
        , now = known.now
        , recents = known.recents
        , path = path
        , size = Ui.Sheet.Compact
        , active = 0
        , listings = Dict.empty
        , changes = Dict.empty
        , previews = Dict.empty
        , opening = Idle
        , problem = Nothing
        }
        |> Tuple.mapSecond ((::) (Focus fieldId))


listed : Model -> ( Model, List Order )
listed model =
    let
        folder =
            FolderFacts.folderOf model.path

        listing =
            if Dict.member folder model.listings then
                ( model, [] )

            else
                ( { model | listings = Dict.insert folder Loading model.listings }, [ call "folders" "folders" folder ] )

        counted ( next, orders ) =
            case ( next.size, Dict.member folder next.changes ) of
                ( Ui.Sheet.Roomy, False ) ->
                    ( { next | changes = Dict.insert folder Loading next.changes }, orders ++ [ call "changes" "folder_changes" folder ] )

                _ ->
                    ( next, orders )
    in
    previewed (counted listing)


previewed : ( Model, List Order ) -> ( Model, List Order )
previewed ( model, orders ) =
    case ( model.size, chosen model ) of
        ( Ui.Sheet.Roomy, Just entry ) ->
            if Dict.member entry.path model.previews then
                ( model, orders )

            else
                ( { model | previews = Dict.insert entry.path Loading model.previews }, orders ++ [ call "preview" "folder_preview" entry.path ] )

        _ ->
            ( model, orders )


entries : Model -> List Entry
entries model =
    case Dict.get (FolderFacts.folderOf model.path) model.listings of
        Just (Loaded found) ->
            found

        _ ->
            []


matches : Model -> List Entry
matches model =
    FolderFacts.matching model.path (entries model)


shownRows : Model -> List Entry
shownRows model =
    case model.size of
        Ui.Sheet.Compact ->
            matches model

        Ui.Sheet.Roomy ->
            entries model


chosen : Model -> Maybe Entry
chosen model =
    case model.size of
        Ui.Sheet.Compact ->
            List.head (List.drop model.active (matches model))

        Ui.Sheet.Roomy ->
            List.head (List.drop model.active (entries model))


aligned : Model -> Model
aligned model =
    case model.size of
        Ui.Sheet.Compact ->
            { model | active = 0 }

        Ui.Sheet.Roomy ->
            { model
                | active =
                    Maybe.withDefault 0
                        (Maybe.map Tuple.first
                            (List.head (List.filter (\( _, entry ) -> Just entry.path == Maybe.map .path (List.head (matches model))) (List.indexedMap Tuple.pair (entries model)))))
            }


update : Msg -> Model -> ( Next, List Order )
update msg model =
    let
        staying ( next, orders ) =
            ( Stays next, orders )

        opening entry =
            ( Stays { model | opening = Opening entry.path, problem = Nothing }
            , [ Call (ToolCall { call = "folder:open:" ++ entry.path, integration = "node", tool = "open", arguments = Encode.object [ ( "folder", Encode.string entry.path ) ] }) ]
            )

        into entry =
            listed (aligned { model | path = FolderFacts.shown model.home entry.path ++ "/" })
    in
    case msg of
        Typed text ->
            staying (listed (aligned { model | path = text, problem = Nothing }))

        Moved by ->
            case List.length (shownRows model) of
                0 ->
                    ( Stays model, [] )

                count ->
                    staying (previewed ( { model | active = modBy count (model.active + by) }, [] ))

        Completed ->
            Maybe.withDefault ( Stays model, [] ) (Maybe.map (into >> staying) (chosen model))

        Chose entry ->
            staying
                (previewed
                    ( { model
                        | active =
                            Maybe.withDefault model.active
                                (Maybe.map Tuple.first (List.head (List.filter (\( _, row ) -> row.path == entry.path) (List.indexedMap Tuple.pair (shownRows model)))))
                      }
                    , []
                    )
                )

        Opened entry ->
            opening entry

        Placed path ->
            staying (listed (aligned { model | path = FolderFacts.shown model.home path ++ "/" }))

        Resized ->
            staying
                (listed
                    (aligned
                        { model
                            | size =
                                case model.size of
                                    Ui.Sheet.Compact ->
                                        Ui.Sheet.Roomy

                                    Ui.Sheet.Roomy ->
                                        Ui.Sheet.Compact
                        }
                    )
                )
                |> Tuple.mapSecond (\orders -> orders ++ [ Focus fieldId ])

        Closed ->
            ( Leaves, [] )

        Handed ->
            ( Hands, [] )

        Ran ->
            Maybe.withDefault ( Stays model, [] ) (Maybe.map opening (chosen model))


answered : String -> Result String Decode.Value -> Model -> ( Model, List Order )
answered key outcome model =
    let
        loaded decoder =
            case outcome of
                Ok value ->
                    Result.withDefault (Broken "The core's answer could not be read.") (Result.map Loaded (Decode.decodeValue decoder value))

                Err text ->
                    Broken text

        branch =
            Decode.oneOf
                [ Decode.field "branch"
                    (Decode.oneOf
                        [ Decode.map OnBranch (Decode.field "on" Decode.string)
                        , Decode.map Detached (Decode.field "detached" Decode.string)
                        , Decode.map Unborn (Decode.field "unborn" Decode.string)
                        , Decode.succeed NoRepository
                        ]
                    )
                , Decode.succeed NoRepository
                ]

        andField field decoder =
            Decode.map2 (|>) field decoder

        rest prefix =
            if String.startsWith ("folder:" ++ prefix ++ ":") key then
                Just (String.dropLeft (String.length ("folder:" ++ prefix ++ ":")) key)

            else
                Nothing
    in
    case ( rest "folders", rest "changes", ( rest "preview", rest "open" ) ) of
        ( Just folder, _, _ ) ->
            previewed
                ( aligned
                    { model
                        | listings =
                            Dict.insert folder
                                (loaded
                                    (Decode.field "folders"
                                        (Decode.list
                                            (Decode.map4 Entry
                                                (Decode.field "name" Decode.string)
                                                (Decode.field "path" Decode.string)
                                                branch
                                                (Decode.oneOf [ Decode.field "changed" Decode.float, Decode.succeed 0 ])
                                            )
                                        )
                                    )
                                )
                                model.listings
                    }
                , []
                )

        ( _, Just folder, _ ) ->
            ( { model
                | changes =
                    Dict.insert folder
                        (loaded (Decode.map Dict.fromList (Decode.field "repositories" (Decode.list (Decode.map2 Tuple.pair (Decode.field "path" Decode.string) (Decode.field "changes" Decode.int))))))
                        model.changes
              }
            , []
            )

        ( _, _, ( Just path, _ ) ) ->
            ( { model
                | previews =
                    Dict.insert path
                        (loaded
                            (Decode.succeed Preview
                                |> andField branch
                                |> andField (Decode.maybe (Decode.field "changes" Decode.int))
                                |> andField (Decode.maybe (Decode.field "commit" (Decode.map2 Commit (Decode.field "subject" Decode.string) (Decode.field "time" Decode.float))))
                                |> andField (Decode.field "languages" (Decode.list (Decode.map2 Tuple.pair (Decode.field "language" Decode.string) (Decode.field "bytes" Decode.int))))
                                |> andField (Decode.field "files" Decode.int)
                                |> andField (Decode.field "bytes" Decode.int)
                                |> andField
                                    (Decode.field "extent"
                                        (Decode.andThen
                                            (\extent ->
                                                case extent of
                                                    "partial" ->
                                                        Decode.succeed Partial

                                                    _ ->
                                                        Decode.succeed Whole
                                            )
                                            Decode.string
                                        )
                                    )
                                |> andField (Decode.field "chats" Decode.int)
                                |> andField (Decode.maybe (Decode.field "readme" (Decode.map2 (\name lines -> { name = name, lines = lines }) (Decode.field "name" Decode.string) (Decode.field "lines" (Decode.list Decode.string)))))
                            )
                        )
                        model.previews
              }
            , []
            )

        ( _, _, ( _, Just _ ) ) ->
            case outcome of
                Ok value ->
                    case Decode.decodeValue (Decode.oneOf [ Decode.field "url" Decode.string, Decode.at [ "project", "url" ] Decode.string ]) value of
                        Ok url ->
                            ( { model | opening = Idle }, [ Go url ] )

                        Err _ ->
                            ( { model | opening = Idle, problem = Just "The project opened, but its core gave no address yet. Try again in a moment." }, [] )

                Err text ->
                    ( { model | opening = Idle, problem = Just text }, [] )

        _ ->
            ( model, [] )


view : Model -> List (Html Msg)
view model =
    let
        home =
            model.home

        shownPath path =
            FolderFacts.shown home path

        listingOf =
            FolderFacts.folderOf model.path

        listingAt =
            FolderFacts.expanded home listingOf

        changesOf entry =
            case Dict.get listingOf model.changes of
                Just (Loaded counts) ->
                    Dict.get entry.path counts

                _ ->
                    Nothing

        branchWords branch =
            case branch of
                OnBranch name ->
                    Just name

                Detached commit ->
                    Just commit

                Unborn name ->
                    Just name

                NoRepository ->
                    Nothing

        counted changes =
            case changes of
                0 ->
                    "clean"

                count ->
                    String.fromInt count ++ " changed"

        said =
            case ( model.problem, model.opening, ( Dict.get listingOf model.listings, chosen model ) ) of
                ( Just problem, _, _ ) ->
                    problem

                ( Nothing, Opening path, _ ) ->
                    "Opening " ++ shownPath path ++ "…"

                ( Nothing, Idle, ( Just (Broken reason), _ ) ) ->
                    "I can't read " ++ shownPath listingOf ++ ": " ++ reason

                ( Nothing, Idle, ( Just Loading, _ ) ) ->
                    "Looking in " ++ shownPath listingOf ++ "…"

                ( Nothing, Idle, ( _, Just entry ) ) ->
                    shownPath entry.path
                        ++ Maybe.withDefault " is a folder without git" (Maybe.map (\name -> " is a git repository on " ++ name) (branchWords entry.branch))
                        ++ ". Enter opens it."

                ( Nothing, Idle, ( _, Nothing ) ) ->
                    "No folder in " ++ shownPath listingOf ++ " starts with " ++ FolderFacts.leaf model.path ++ ". Tab completes a folder."

        isChosen entry =
            if Maybe.map .path (chosen model) == Just entry.path then
                Ui.Sheet.Chosen

            else
                Ui.Sheet.Unchosen

        field =
            Ui.Sheet.field { id = fieldId, label = "Folder", value = model.path, placeholder = "A folder to open, such as ~/dev/project", onInput = Typed }

        compact =
            [ field
            , Ui.Sheet.group "Matches"
                (List.map
                    (\entry ->
                        Ui.Sheet.row
                            { icon = "folder"
                            , title = entry.name
                            , detail = shownPath entry.path ++ Maybe.withDefault " · folder" (Maybe.map (\name -> " · git repository · " ++ name) (branchWords entry.branch))
                            , aside =
                                case isChosen entry of
                                    Ui.Sheet.Chosen ->
                                        "Enter"

                                    Ui.Sheet.Unchosen ->
                                        ""
                            , chosen = isChosen entry
                            , onPress = Chose entry
                            , onOpen = Opened entry
                            }
                    )
                    (matches model)
                )
            ]

        gitOf entry =
            case ( branchWords entry.branch, changesOf entry ) of
                ( Nothing, _ ) ->
                    ( "folder, no git", Ui.Sheet.NoGit )

                ( Just name, Nothing ) ->
                    ( "repository · " ++ name, Ui.Sheet.Clean )

                ( Just name, Just 0 ) ->
                    ( "repository · " ++ name ++ " · clean", Ui.Sheet.Clean )

                ( Just name, Just count ) ->
                    ( "repository · " ++ name ++ " · " ++ counted count, Ui.Sheet.Changed )

        places =
            let
                within path =
                    if String.startsWith (home ++ "/") path then
                        let
                            parts =
                                List.filter (\part -> not (String.isEmpty part)) (String.split "/" (String.dropLeft (String.length home + 1) path))
                        in
                        List.map (\depth -> home ++ "/" ++ String.join "/" (List.take depth parts)) (List.range 1 (List.length parts))

                    else
                        []

                folders =
                    List.foldl
                        (\path sofar ->
                            if List.member path sofar then
                                sofar

                            else
                                sofar ++ [ path ]
                        )
                        [ home ]
                        (List.concatMap (\recent -> List.take (List.length (within recent.path) - 1) (within recent.path)) model.recents
                            ++ within (String.dropRight 1 listingAt)
                        )
            in
            Ui.Sheet.places
                [ ( "Recent projects"
                  , List.map (\recent -> { icon = "branch", title = recent.name, chosen = Ui.Sheet.Unchosen, onPress = Typed (shownPath recent.path) }) (List.take 5 model.recents)
                  )
                , ( "Places"
                  , List.map
                        (\path ->
                            { icon = "folder"
                            , title =
                                if path == home then
                                    "Home"

                                else
                                    FolderFacts.leaf path
                            , chosen =
                                if path ++ "/" == listingAt then
                                    Ui.Sheet.Chosen

                                else
                                    Ui.Sheet.Unchosen
                            , onPress = Placed path
                            }
                        )
                        folders
                  )
                ]

        listing =
            Ui.Sheet.entries
                { label = shownPath listingOf
                , status =
                    case Dict.get listingOf model.listings of
                        Just Loading ->
                            Just ("Reading " ++ shownPath listingOf ++ "…")

                        Just (Broken reason) ->
                            Just reason

                        Just (Loaded []) ->
                            Just ("No folders in " ++ shownPath listingOf ++ ".")

                        _ ->
                            Nothing
                , rows =
                    List.map
                        (\entry ->
                            let
                                ( git, tone ) =
                                    gitOf entry
                            in
                            { icon =
                                case tone of
                                    Ui.Sheet.NoGit ->
                                        "folder"

                                    _ ->
                                        "branch"
                            , name = entry.name
                            , git = git
                            , tone = tone
                            , when = FolderFacts.ago model.now entry.changed
                            , chosen = isChosen entry
                            , onPress = Chose entry
                            , onOpen = Opened entry
                            }
                        )
                        (entries model)
                }

        preview =
            Ui.Sheet.preview
                (Maybe.andThen
                    (\entry ->
                        case Dict.get entry.path model.previews of
                            Just (Loaded facts) ->
                                Just
                                    { title = entry.name
                                    , line =
                                        shownPath entry.path
                                            ++ (case branchWords facts.branch of
                                                    Just name ->
                                                        " · git repository · " ++ name ++ Maybe.withDefault "" (Maybe.map (\changes -> " · " ++ counted changes) facts.changes)

                                                    Nothing ->
                                                        " · folder, no git"
                                               )
                                    , languages = FolderFacts.shares (List.take 3 facts.languages)
                                    , facts =
                                        Maybe.withDefault [] (Maybe.map (\commit -> [ { term = "Last commit", value = commit.subject ++ " · " ++ FolderFacts.ago model.now commit.time } ]) facts.commit)
                                            ++ [ { term = "Size"
                                                 , value =
                                                    String.fromInt facts.files
                                                        ++ (case facts.extent of
                                                                Whole ->
                                                                    ""

                                                                Partial ->
                                                                    "+"
                                                           )
                                                        ++ " files · "
                                                        ++ FolderFacts.size facts.bytes
                                                 }
                                               , { term = "Chats"
                                                 , value =
                                                    case facts.chats of
                                                        0 ->
                                                            "None in TeaIDE yet"

                                                        count ->
                                                            String.fromInt count ++ " in TeaIDE"
                                                 }
                                               ]
                                    , readme = Maybe.map (\readme -> { name = readme.name, text = String.join "\n" readme.lines }) facts.readme
                                    }

                            Just Loading ->
                                Just { title = entry.name, line = "Reading " ++ shownPath entry.path ++ "…", languages = [], facts = [], readme = Nothing }

                            Just (Broken reason) ->
                                Just { title = entry.name, line = reason, languages = [], facts = [], readme = Nothing }

                            Nothing ->
                                Nothing
                    )
                    (chosen model)
                )
    in
    Ui.Sheet.view
        { icon = "folder"
        , title = "Open a folder"
        , said = said
        , size = model.size
        , resize = Just Resized
        , close = Closed
        , keys = [ ( Ui.Sheet.Escape, Closed ), ( Ui.Sheet.Enter, Ran ), ( Ui.Sheet.CommandEnter, Resized ), ( Ui.Sheet.Tab, Completed ), ( Ui.Sheet.Up, Moved -1 ), ( Ui.Sheet.Down, Moved 1 ) ]
        , body =
            case model.size of
                Ui.Sheet.Compact ->
                    compact

                Ui.Sheet.Roomy ->
                    [ field, Ui.Sheet.wide [ places, listing, preview ] ]
        , help = "Tab completes a folder, Enter opens it. A folder without git can become a repository once it is open."
        , ask = Just Handed
        , cancel = Closed
        , primary = { label = "Open", onPress = Ran }
        }
