module NotionComments exposing (main)

import Feed
import Json.Decode
import Json.Encode
import Live
import Notion
import Widget


{-| A page or a database, as Notion lists them.
-}
type Kind
    = PageKind
    | DatabaseKind


type alias Entry =
    { id : String, title : String, kind : Kind, note : String }


{-| Whether a discussion still waits for an answer.
-}
type Resolution
    = Open
    | Resolved


type alias Remark =
    { author : String, created : String, text : String }


type alias Thread =
    { id : String, anchor : String, state : Resolution, remarks : List Remark }




{-| Which page's discussions the widget shows: the most recent page, or one the person picked.
-}
type Focus
    = Home
    | OnPage String


{-| The last change sent to Notion and how it ended.
-}
type Outcome
    = Quiet
    | Working String
    | Done String
    | Failed String String




type alias Model =
    { listing : Feed.Feed (List Entry), focus : Focus, threads : Feed.Feed (List Thread), outcome : Outcome }


type Msg
    = GotListing Json.Decode.Value
    | Choose String
    | GotThreads Json.Decode.Value
    | Comment String
    | Reply String String
    | Settle String Resolution
    | Ran String (Result String Json.Decode.Value)


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { listing = Feed.Waiting, focus = Home, threads = Feed.Waiting, outcome = Quiet }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


key : String -> String
key raw =
    let
        bare =
            Maybe.withDefault "" (List.head (String.split "?" (String.replace "}}" "" (String.replace "{{" "" (String.trim raw)))))
    in
    if String.startsWith "collection://" bare then
        bare

    else
        String.replace "-" "" (Maybe.withDefault bare (List.head (List.reverse (String.split "/" bare))))


between : String -> String -> String -> String
between open close text =
    case String.split open text of
        _ :: rest ->
            if List.isEmpty rest then
                ""

            else
                Maybe.withDefault "" (List.head (String.split close (String.join open rest)))

        [] ->
            ""


attribute : String -> String -> String
attribute name tag =
    between (" " ++ name ++ "=\"") "\"" tag


plain : String -> String
plain text =
    let
        stripped =
            String.concat
                (List.indexedMap
                    (\index part ->
                        if index == 0 then
                            part

                        else
                            String.join ">" (List.drop 1 (String.split ">" part))
                    )
                    (String.split "<" text)
                )
    in
    String.trim
        (String.replace "&amp;" "&"
            (String.replace "&quot;" "\""
                (String.replace "&gt;" ">"
                    (String.replace "&lt;" "<" (String.replace "**" "" (String.replace "`" "" stripped)))
                )
            )
        )


when : String -> String
when iso =
    if String.length iso >= 16 then
        String.left 10 iso ++ " " ++ String.slice 11 16 iso

    else
        iso


kindOf : String -> Kind
kindOf name =
    if name == "database" || name == "data_source" then
        DatabaseKind

    else
        PageKind


titled : String -> String
titled title =
    if String.isEmpty (String.trim title) then
        "Untitled"

    else
        String.trim title


threads : Json.Decode.Value -> Feed.Feed (List Thread)
threads value =
    let
        xml =
            String.replace "\\\\" "\\" (String.replace "\\\"" "\"" (String.replace "\\n" "\n" (Json.Encode.encode 0 value)))

        remark chunk =
            { author = titled (plain (attribute "author" (" " ++ chunk)))
            , created = attribute "created" (" " ++ chunk)
            , text = plain (between ">" "</comment>" chunk)
            }

        thread chunk =
            { id = attribute "id" (" " ++ chunk)
            , anchor = plain (between "<context>" "</context>" chunk)
            , state =
                if attribute "resolved" (" " ++ chunk) == "true" then
                    Resolved

                else
                    Open
            , remarks = List.map remark (List.drop 1 (String.split "<comment " chunk))
            }
    in
    case Json.Decode.decodeValue (Json.Decode.field "error" Json.Decode.value) value of
        Ok error ->
            Feed.Refused error

        Err _ ->
            Feed.Ready (List.map thread (List.drop 1 (String.split "<discussion " xml)))


entries : Json.Decode.Decoder (List Entry)
entries =
    Json.Decode.field "results"
        (Json.Decode.list
            (Json.Decode.map4 (\url title kind note -> { id = key url, title = titled title, kind = kind, note = note })
                (Json.Decode.field "url" Json.Decode.string)
                (Json.Decode.oneOf [ Json.Decode.field "title" Json.Decode.string, Json.Decode.succeed "" ])
                (Json.Decode.map kindOf (Json.Decode.oneOf [ Json.Decode.field "type" Json.Decode.string, Json.Decode.succeed "page" ]))
                (Json.Decode.oneOf [ Json.Decode.field "highlight" Json.Decode.string, Json.Decode.succeed "" ])
            )
        )




pages : Model -> List Entry
pages model =
    List.filter (\entry -> entry.kind == PageKind) (Feed.withDefault [] model.listing)


current : Model -> Maybe Entry
current model =
    case model.focus of
        Home ->
            List.head (pages model)

        OnPage id ->
            List.head (List.filter (\entry -> entry.id == id) (pages model))


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Notion.notionListRecentPagesFeed (Json.Encode.object [ ( "limit", Json.Encode.int 25 ) ]) GotListing
            :: Maybe.withDefault []
                (Maybe.map
                    (\entry -> [ Notion.notionGetCommentsFeed (Json.Encode.object [ ( "page_id", Json.Encode.string entry.id ), ( "include_resolved", Json.Encode.bool True ) ]) GotThreads ])
                    (current model)
                )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    let
        run label task =
            ( { model | outcome = Working label }, Live.attempt (Ran label) task )

        onPage act =
            Maybe.withDefault ( model, Cmd.none ) (Maybe.map (\entry -> act entry.id) (current model))
    in
    case msg of
        GotListing value ->
            ( { model | listing = Feed.decode entries value }, Cmd.none )

        Choose title ->
            Maybe.withDefault ( model, Cmd.none )
                (Maybe.map (\entry -> ( { model | focus = OnPage entry.id, threads = Feed.Waiting }, Cmd.none )) (List.head (List.filter (\entry -> entry.title == title) (pages model))))

        GotThreads value ->
            ( { model | threads = threads value }, Cmd.none )

        Comment text ->
            onPage
                (\id ->
                    if String.isEmpty (String.trim text) then
                        ( model, Cmd.none )

                    else
                        run "Comment" (Notion.notionCreateComment (Json.Encode.object [ ( "page_id", Json.Encode.string id ), ( "markdown", Json.Encode.string text ) ]))
                )

        Reply discussion text ->
            onPage
                (\id ->
                    if String.isEmpty (String.trim text) then
                        ( model, Cmd.none )

                    else
                        run "Reply"
                            (Notion.notionCreateComment
                                (Json.Encode.object [ ( "page_id", Json.Encode.string id ), ( "discussion_id", Json.Encode.string discussion ), ( "markdown", Json.Encode.string text ) ])
                            )
                )

        Settle discussion state ->
            run
                (case state of
                    Resolved ->
                        "Resolve the discussion"

                    Open ->
                        "Reopen the discussion"
                )
                (Notion.notionSetDiscussionResolved
                    (Json.Encode.object
                        [ ( "discussion_id", Json.Encode.string discussion )
                        , ( "resolved", Json.Encode.bool (state == Resolved) )
                        ]
                    )
                )

        Ran label (Ok _) ->
            ( { model | outcome = Done label }, Cmd.none )

        Ran label (Err why) ->
            ( { model | outcome = Failed label why }, Cmd.none )


shown : (a -> Widget.Widget Msg) -> Feed.Feed a -> Widget.Widget Msg
shown draw feed =
    case feed of
        Feed.Waiting ->
            Widget.skeleton 4

        Feed.Ready value ->
            draw value

        Feed.Refused error ->
            Widget.notification Widget.Error "Notion refused" (Json.Encode.encode 0 error)

        Feed.Garbled report ->
            Widget.notification Widget.Error "Unexpected answer from Notion" report


threadsView : List Thread -> Widget.Widget Msg
threadsView all =
    let
        tile thread =
            Widget.tile
                ((if String.isEmpty thread.anchor then
                    [ Widget.label "On the page" ]

                  else
                    [ Widget.toned Widget.Muted ("“" ++ thread.anchor ++ "”") ]
                 )
                    ++ [ Widget.feed (List.map (\remark -> { title = remark.author, text = remark.text, meta = when remark.created }) thread.remarks) ]
                    ++ (case thread.state of
                            Open ->
                                [ Widget.field "Reply" (Reply thread.id), Widget.tonedButton Widget.Muted "Resolve" (Settle thread.id Resolved) ]

                            Resolved ->
                                [ Widget.tonedButton Widget.Muted "Reopen" (Settle thread.id Open) ]
                       )
                )

        ( open, resolved ) =
            List.partition (\thread -> thread.state == Open) all
    in
    Widget.column
        (List.map tile open
            ++ [ Widget.field "Add a comment" Comment ]
            ++ (if List.isEmpty resolved then
                    []

                else
                    [ Widget.details ("Resolved (" ++ String.fromInt (List.length resolved) ++ ")") (Widget.column (List.map tile resolved)) ]
               )
        )




view : Model -> Widget.Widget Msg
view model =
    let
        heading =
            Maybe.withDefault "" (Maybe.map .title (current model))

        outcome =
            case model.outcome of
                Quiet ->
                    []

                Working label ->
                    [ Widget.loading Widget.Active (label ++ "…") ]

                Done label ->
                    [ Widget.notification Widget.Success label "Saved in Notion" ]

                Failed label why ->
                    [ Widget.notification Widget.Error (label ++ " did not happen") why ]
    in
    Widget.card "Notion comments"
        (Widget.column
            (Widget.dropdown "Page" (List.map .title (pages model)) heading Choose
                :: outcome
                ++ [ shown threadsView model.threads ]
            )
        )
        []
