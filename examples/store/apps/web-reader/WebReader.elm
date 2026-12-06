module WebReader exposing (main)

{-| Web reader: fetches a page through the Fetch MCP server the app brings and shows it as Markdown, without its scripts or ads.
-}

import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Web
import Widget exposing (Widget)


{-| Where the page stands.
-}
type Page
    = Unread
    | Reading String
    | Read String String
    | Unreadable String String


type Msg
    = Go String
    | Fetched String (Result String Decode.Value)


main : Live.Program Page Msg (Widget Msg)
main =
    Live.program
        { init = ( Unread, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Page -> ( Page, Cmd Msg )
update msg page =
    case msg of
        Go typed ->
            case String.trim typed of
                "" ->
                    ( page, Cmd.none )

                url ->
                    ( Reading url, Live.attempt (Fetched url) (Web.fetch (Encode.object [ ( "url", Encode.string url ), ( "max_length", Encode.int 20000 ) ])) )

        Fetched url (Ok value) ->
            ( Read url (Result.withDefault (Encode.encode 2 value) (Decode.decodeValue (Decode.oneOf [ Decode.string, Decode.field "text" Decode.string ]) value)), Cmd.none )

        Fetched url (Err why) ->
            ( Unreadable url why, Cmd.none )


view : Page -> Widget Msg
view page =
    Widget.panel "Web reader"
        [ Widget.field "An address, such as https://example.com ↵" Go
        , case page of
            Unread ->
                Widget.emptyState Widget.NoData "No page yet" "Type an address above to read the page as plain Markdown." []

            Reading url ->
                Widget.loading Widget.Active ("Reading " ++ url ++ "…")

            Read url text ->
                Widget.column [ Widget.label url, Widget.markdown text ]

            Unreadable url why ->
                Widget.notification Widget.Error ("Could not read " ++ url) why
        ]
