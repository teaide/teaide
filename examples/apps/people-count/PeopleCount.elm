module PeopleCount exposing (main)

{-| People here: who is in the project now and where, and a button that makes an invite link for a guest to comment
for a day. It needs `"people": "invite"` in app.json; the link is made as the person who pressed, with their rights.
-}

import Live
import People
import Widget exposing (Widget)


type Link
    = NoLink
    | Making
    | Made People.Invite
    | Refused People.Problem


type alias Model =
    { people : List People.Person, link : Link }


type Msg
    = GotPeople (List People.Person)
    | Invite
    | Invited (Result People.Problem People.Invite)


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { people = [], link = NoLink }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> People.here GotPeople
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotPeople people ->
            ( { model | people = people }, Cmd.none )

        Invite ->
            ( { model | link = Making }
            , Live.attempt Invited (People.invite { name = "Guest", role = People.Comment, hours = 24, scope = People.ThisProject })
            )

        Invited (Ok invite) ->
            ( { model | link = Made invite }, Cmd.none )

        Invited (Err problem) ->
            ( { model | link = Refused problem }, Cmd.none )


view : Model -> Widget Msg
view model =
    let
        role person =
            case person.role of
                People.Watch ->
                    "watches"

                People.Comment ->
                    "comments"

                People.Drive ->
                    "drives the agents"

                People.RunAndApprove ->
                    "runs and approves"

        place person =
            case person.here of
                Just at ->
                    "in " ++ at.screen ++ Maybe.withDefault "" (Maybe.map (\file -> ", " ++ file) at.file)

                Nothing ->
                    "away"

        owner person =
            case person.standing of
                People.Owner ->
                    " (owner)"

                People.Joined ->
                    ""

        count =
            case List.length model.people of
                0 ->
                    "Nobody here yet."

                1 ->
                    "1 person here."

                many ->
                    String.fromInt many ++ " people here."

        said problem =
            case problem of
                People.NotAllowed ->
                    "Only an owner or an approver makes invite links."

                People.AboveYourRole ->
                    "An invite never brings someone in above your own role."

                People.NobodyPressed ->
                    "Press the button yourself to make a link."

                People.Declined ->
                    "You said no to this link."

                People.NotGranted ->
                    "This app may not invite: its app.json has no \"people\": \"invite\"."

                _ ->
                    "The link was not made."
    in
    Widget.panel "People here"
        [ Widget.text count
        , Widget.keyValue (List.map (\person -> ( person.name ++ owner person, role person ++ ", " ++ place person )) model.people)
        , Widget.button "Invite a guest to comment for a day" Invite
        , case model.link of
            NoLink ->
                Widget.muted "A link admits one person; send it only to them."

            Making ->
                Widget.muted "Making the link…"

            Made invite ->
                Widget.text ("Send this link to " ++ invite.name ++ ": " ++ invite.link)

            Refused problem ->
                Widget.muted (said problem)
        ]
