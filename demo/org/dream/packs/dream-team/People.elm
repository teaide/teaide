module People exposing (main)

{-| Who owns what: the rules of the project's CODEOWNERS with the people behind each handle (from the organization's members), the lines GitHub would skip, and the most active authors by churn from the history; then the team.
-}

import Feed exposing (Feed(..))
import Git
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Onboarding
import Widget


type alias Member =
    { handle : String, name : String, team : String, title : String }


type alias Rule =
    { pattern : String, owners : List String, line : Int }


type alias Author =
    { name : String, commits : Int, churn : Int }


type alias Owners =
    { file : Maybe String, rules : List Rule, skipped : List String, authors : List Author }


type Model
    = Model { owners : Feed Owners, members : Feed (List Member), you : String }


type Msg
    = GotOwners Decode.Value
    | GotPeople Decode.Value


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( Model { owners = Waiting, members = Waiting, you = "" }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.batch [ Git.gitOwnersFeed (Encode.object []) GotOwners, Onboarding.peopleFeed (Encode.object []) GotPeople ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg (Model model) =
    case msg of
        GotOwners value ->
            let
                rule =
                    Decode.map3 Rule (Decode.field "pattern" Decode.string) (Decode.field "owners" (Decode.list Decode.string)) (Decode.field "line" Decode.int)

                author =
                    Decode.map3 (\name commits churn -> Author name commits churn)
                        (Decode.field "name" Decode.string)
                        (Decode.field "commits" Decode.int)
                        (Decode.map2 (+) (Decode.field "added" Decode.int) (Decode.field "removed" Decode.int))

                skipped =
                    Decode.map3 (\line text why -> "Line " ++ String.fromInt line ++ ", " ++ text ++ ": " ++ why) (Decode.field "line" Decode.int) (Decode.field "text" Decode.string) (Decode.field "why" Decode.string)

                owners =
                    Decode.map4 Owners
                        (Decode.field "file" (Decode.nullable Decode.string))
                        (Decode.field "rules" (Decode.list rule))
                        (Decode.field "problems" (Decode.list skipped))
                        (Decode.field "authors" (Decode.list author))
            in
            ( Model { model | owners = Feed.decode owners value }, Cmd.none )

        GotPeople value ->
            let
                member =
                    Decode.map4 Member (Decode.field "handle" Decode.string) (Decode.field "name" Decode.string) (Decode.field "team" Decode.string) (Decode.field "title" Decode.string)
            in
            ( Model
                { model
                    | members = Feed.decode (Decode.field "members" (Decode.list member)) value
                    , you = Result.withDefault model.you (Decode.decodeValue (Decode.field "you" Decode.string) value)
                }
            , Cmd.none
            )


view : Model -> Widget.Widget Msg
view (Model model) =
    let
        members =
            Feed.withDefault [] model.members

        named owner =
            Maybe.withDefault owner (List.head (List.filterMap (\member -> if "@" ++ member.handle == owner then Just member.name else Nothing) members))

        failed title feed =
            case feed of
                Refused error ->
                    Widget.notification Widget.Error title (Result.withDefault (Encode.encode 0 error) (Decode.decodeValue Decode.string error))

                Garbled report ->
                    Widget.notification Widget.Error title report

                Waiting ->
                    Widget.skeleton 3

                Ready _ ->
                    Widget.none

        owners =
            case model.owners of
                Ready found ->
                    Widget.column
                        ([ Widget.label ("Owners · " ++ Maybe.withDefault "no CODEOWNERS file" found.file)
                         , Widget.table [ "Path", "Owners" ]
                            (List.map
                                (\rule ->
                                    [ Widget.code rule.pattern
                                    , Widget.text
                                        (if List.isEmpty rule.owners then
                                            "nobody"

                                         else
                                            String.join ", " (List.map named rule.owners)
                                        )
                                    ]
                                )
                                (List.reverse found.rules)
                            )
                         , Widget.muted "The last matching rule wins, so the most specific rules are listed first."
                         ]
                            ++ List.map (Widget.notification Widget.Warning "GitHub skips this line") found.skipped
                            ++ [ Widget.label "Most active in the history"
                               , Widget.column
                                    (List.map
                                        (\author ->
                                            Widget.row
                                                { icon = Just Widget.UserIcon
                                                , title = author.name
                                                , detail = String.fromInt author.commits ++ " commits"
                                                , meta = String.fromInt author.churn ++ " lines"
                                                , pick = Widget.Unpicked
                                                , run = Nothing
                                                }
                                        )
                                        (List.take 5 found.authors)
                                    )
                               ]
                        )

                other ->
                    failed "The owners were not read" other

        team =
            case model.members of
                Ready found ->
                    Widget.column
                        (Widget.label "The team"
                            :: List.map
                                (\member ->
                                    Widget.row
                                        { icon = Just Widget.UserIcon
                                        , title =
                                            if member.handle == model.you then
                                                member.name ++ " (you)"

                                            else
                                                member.name
                                        , detail = member.title
                                        , meta = "@" ++ member.handle
                                        , pick = Widget.Unpicked
                                        , run = Nothing
                                        }
                                )
                                found
                        )

                other ->
                    failed "The team was not read" other
    in
    Widget.column [ owners, team ]
