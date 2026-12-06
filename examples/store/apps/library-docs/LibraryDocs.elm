module LibraryDocs exposing (main)

{-| Library docs: finds a library by name through the Context7 MCP server the app brings, then answers questions from its current documentation and code examples.
-}

import Context7
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget exposing (Widget)


{-| A library Context7 knows: its name and the ID its docs are filed under.
-}
type alias Library =
    { title : String, id : String }


{-| Where the search for a library stands.
-}
type Search
    = Unsearched
    | Searching String
    | Found String (List Library) String
    | Unfound String


{-| Where the answer from the chosen library's docs stands.
-}
type Docs
    = Unchosen
    | Chosen Library
    | Asking Library String
    | Answered Library String String
    | Unanswered Library String


type alias Model =
    { search : Search, docs : Docs }


type Msg
    = Find String
    | Pick Library
    | Ask String
    | Listed String (Result String Decode.Value)
    | Read Library String (Result String Decode.Value)


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { search = Unsearched, docs = Unchosen }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        said : Decode.Value -> String
        said value =
            Result.withDefault (Encode.encode 2 value) (Decode.decodeValue (Decode.oneOf [ Decode.string, Decode.field "text" Decode.string ]) value)
    in
    case msg of
        Find typed ->
            case String.trim typed of
                "" ->
                    ( model, Cmd.none )

                name ->
                    if String.startsWith "/" name then
                        ( { model | docs = Chosen { title = name, id = name } }, Cmd.none )

                    else
                        ( { model | search = Searching name }
                        , Live.attempt (Listed name) (Context7.resolveLibraryId (Encode.object [ ( "libraryName", Encode.string name ), ( "query", Encode.string name ) ]))
                        )

        Pick library ->
            ( { model | docs = Chosen library }, Cmd.none )

        Ask typed ->
            let
                asked library =
                    case String.trim typed of
                        "" ->
                            ( model, Cmd.none )

                        question ->
                            ( { model | docs = Asking library question }
                            , Live.attempt (Read library question) (Context7.queryDocs (Encode.object [ ( "libraryId", Encode.string library.id ), ( "query", Encode.string question ) ]))
                            )
            in
            case model.docs of
                Unchosen ->
                    ( model, Cmd.none )

                Chosen library ->
                    asked library

                Asking library _ ->
                    asked library

                Answered library _ _ ->
                    asked library

                Unanswered library _ ->
                    asked library

        Listed name (Ok value) ->
            let
                text =
                    said value

                libraries =
                    List.foldr
                        (\line ( titles, found ) ->
                            let
                                trimmed =
                                    String.trim (String.replace "- " "" line)
                            in
                            if String.startsWith "Title:" trimmed then
                                ( String.trim (String.dropLeft 6 trimmed) :: titles, found )

                            else if String.contains "library ID:" trimmed then
                                ( titles, String.trim (Maybe.withDefault "" (List.head (List.reverse (String.split "library ID:" trimmed)))) :: found )

                            else
                                ( titles, found )
                        )
                        ( [], [] )
                        (String.lines text)
                        |> (\( titles, ids ) -> List.map2 Library titles ids)
            in
            ( { model | search = Found name libraries text }, Cmd.none )

        Listed name (Err why) ->
            ( { model | search = Unfound (name ++ ": " ++ why) }, Cmd.none )

        Read library question (Ok value) ->
            ( { model | docs = Answered library question (said value) }, Cmd.none )

        Read library _ (Err why) ->
            ( { model | docs = Unanswered library why }, Cmd.none )


view : Model -> Widget Msg
view model =
    let
        found =
            case model.search of
                Unsearched ->
                    [ Widget.emptyState Widget.NoData "No library yet" "Type a library's name, such as next.js or prisma, or its Context7 ID, such as /vercel/next.js." [] ]

                Searching name ->
                    [ Widget.loading Widget.Active ("Looking for " ++ name ++ "…") ]

                Unfound why ->
                    [ Widget.notification Widget.Error "Context7 could not look" why ]

                Found _ [] text ->
                    [ Widget.markdown text ]

                Found _ libraries _ ->
                    [ Widget.table [ "Library", "ID", "" ]
                        (List.map (\library -> [ Widget.text library.title, Widget.code library.id, Widget.button "Read its docs" (Pick library) ]) libraries)
                    ]

        docs =
            case model.docs of
                Unchosen ->
                    []

                Chosen library ->
                    [ Widget.heading library.title, Widget.textArea ("Ask " ++ library.title ++ "'s docs, ⌘↵ to send") Ask ]

                Asking library question ->
                    [ Widget.heading library.title, Widget.loading Widget.Active ("Reading the docs for “" ++ question ++ "”…") ]

                Answered library question answer ->
                    [ Widget.heading library.title, Widget.textArea ("Ask " ++ library.title ++ "'s docs, ⌘↵ to send") Ask, Widget.label question, Widget.markdown answer ]

                Unanswered library why ->
                    [ Widget.heading library.title, Widget.textArea ("Ask " ++ library.title ++ "'s docs, ⌘↵ to send") Ask, Widget.notification Widget.Error "Context7 could not answer" why ]
    in
    Widget.panel "Library docs"
        ([ Widget.field "A library, such as next.js ↵" Find
         , Widget.column found
         ]
            ++ docs
        )
