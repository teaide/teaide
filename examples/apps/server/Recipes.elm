module Recipes exposing (main, server)

{-| Recipes: a server for the `recipes:` scheme, a read-only folder of recipes, with a view that browses it.
-}

import Live
import Scheme
import Widget exposing (Widget)


book : List ( String, String )
book =
    [ ( "tea.md", "Boil water, pour it over the leaves, wait three minutes." )
    , ( "toast.md", "Slice the bread, toast it until golden, butter it while warm." )
    ]


server : Scheme.Server ()
server =
    { scheme = "recipes"
    , answer = \request model -> ( answer request, model )
    }


answer : Scheme.Request -> Scheme.Response
answer request =
    case request of
        Scheme.List "" ->
            Scheme.Listing (List.map (\( name, text ) -> { name = name, kind = Scheme.File, size = String.length text }) book)

        Scheme.List path ->
            Scheme.Missing path

        Scheme.Read path ->
            case List.filter (\( name, _ ) -> name == path) book of
                ( _, text ) :: _ ->
                    Scheme.Contents text

                [] ->
                    Scheme.Missing path

        Scheme.Write _ _ ->
            Scheme.Refused "recipes: is read-only"

        Scheme.Remove _ ->
            Scheme.Refused "recipes: is read-only"


type alias Model =
    { listing : Scheme.Response, opened : Maybe ( String, Scheme.Response ) }


type Msg
    = Open String


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { listing = Tuple.first (server.answer (Scheme.List "") ()), opened = Nothing }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Open path ->
            ( { model | opened = Just ( path, Tuple.first (server.answer (Scheme.Read path) ()) ) }, Cmd.none )


view : Model -> Widget Msg
view model =
    Widget.panel (server.scheme ++ ":")
        [ case model.listing of
            Scheme.Listing entries ->
                Widget.line (List.map (\entry -> Widget.button entry.name (Open entry.name)) entries)

            _ ->
                Widget.muted "Nothing to list."
        , case model.opened of
            Just ( path, Scheme.Contents text ) ->
                Widget.column [ Widget.heading path, Widget.text text ]

            Just ( path, _ ) ->
                Widget.muted ("Nothing at " ++ path)

            Nothing ->
                Widget.muted "Pick a recipe."
        ]
