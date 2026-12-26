module People exposing (Audience(..), Agent, Found(..), Invite, Invited, Person, Problem(..), Role(..), Scope(..), Secret, Secrets, Standing(..), Where, agents, here, invite, inviteTo, invites, project, revoke, secrets, zone)

{-| The people of this project, for a widget whose app.json holds `"people": "see"` (who is here) or
`"people": "invite"` (also invite links) in its `rights`. A widget acts for the person who pressed it and never gets
more than that person's rights: only an owner or an approver invites, never with a role above their own.

    subscriptions _ =
        Sub.batch [ People.here GotPeople, People.agents GotAgents, People.project GotProject, People.invites GotInvites ]

    update msg model =
        case msg of
            Invite ->
                ( model
                , Live.attempt Invited
                    (People.invite { name = "Ana", role = People.Comment, hours = 24, scope = People.ThisProject })
                )

`People.here` gives everyone in the project now: their id, name, Carbon tag colour, role, whether they are the owner,
and where they are (`Nothing` while away). `People.agents` gives the agents in the chat the owner is in (the chat Share
was pressed in): the model it answers with first, then each other model its agents ran on, once each, by the name people
know it by ("Claude", "Codex", "Qwen", or the model's own name), with its colour and its maker's mark; any model counts
the same, and nothing while the owner is in no chat. `People.zone` gives the owner's clock in minutes east of UTC. `People.project` gives the project's name, its folder's (such as
"sqlgg"; "this project" when it cannot be told), to say what an invite opens. `People.invites` gives the invite links that still admit: who for, the role,
when they stop (seconds since the epoch) and what they open; a link's secret is shown once, in the `Invite` that
`People.invite` answers, and never again. `People.revoke` ends one by its id. The roles are the board's words: `Watch`
(sees, writes nothing), `Comment`, `Drive` (the agents) and `RunAndApprove`. A link opens `ThisProject` or `ThisChat`
(one chat by its key, as a person's `here.item` names it, such as "goal:g1@sqlgg"): whoever comes in with it sees that
chat, its changes and the files it touches, and nothing else; `UnknownChat` says the key names no chat. A link opens
at an address other computers reach (Tailscale, or this Wi-Fi once the owner allows it, `Phone.reach`); with none,
`People.invite` makes no link and answers `Unreachable`. `People.inviteTo` also says whom the link lets in: `Anyone` who
has it, or `OnlyMyCompany`, people who sign in at the owner's company; `People.invite` keeps it to the company when there
is one.
`People.secrets` gives, before a link exists, the secrets an invite would let its guest reach: to the chat the owner is
in, and to the whole project. Each `Secret` says what it is in plain words ("a GitHub token") and where (`InChat` a
step as the chat shows it, `InFile` a path). A guest never gets any of them: they read [redacted], and files of secrets
never open for them.

-}

import Agent exposing (Task)
import Feed
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| What a person may do here: watch, comment, drive the agents, or run and approve (and invite).
-}
type Role
    = Watch
    | Comment
    | Drive
    | RunAndApprove


{-| What an invite opens: this project, or one chat of it by its key (such as "goal:g1@sqlgg").
-}
type Scope
    = ThisProject
    | ThisChat String


{-| Whom an invite's link lets in: anyone who has it, or only people of the owner's company in the cloud.
-}
type Audience
    = Anyone
    | OnlyMyCompany


{-| Whether a person here is the project's owner or came in later.
-}
type Standing
    = Owner
    | Joined


{-| Where a person is: the screen they look at, the file open there, and the item they look at.
-}
type alias Where =
    { screen : String, file : Maybe String, item : Maybe String }


{-| Someone in the project now.
-}
type alias Person =
    { id : String, name : String, colour : String, role : Role, standing : Standing, here : Maybe Where }


{-| An agent in the chat: the name people know its model by, the model as named, its Carbon tag colour, and the name of
its maker's mark ("claude", "openai", "qwen") when one is known.
-}
type alias Agent =
    { name : String, model : String, colour : String, mark : Maybe String }


{-| A live invite link, without its secret.
-}
type alias Invited =
    { id : String, name : String, role : Role, expires : Int, scope : Scope, company : Maybe String, by : String }


{-| A link just made: the only time its `link` is told.
-}
type alias Invite =
    { id : String, person : String, name : String, link : String, role : Role, expires : Int, scope : Scope, company : Maybe String }


{-| Where a secret is: in a step or a message of the chat (as the chat shows it, such as "Ran gh auth status"), in a
file of the project, or a whole file of secrets such as .env (by its path).
-}
type Found
    = InChat String
    | InFile String
    | FileOfSecrets String


{-| A secret an invite would let its guest reach: what it is, in plain words ("a GitHub token"), and where.
-}
type alias Secret =
    { what : String, found : Found }


{-| The secrets an invite would let its guest reach: one to the chat the owner is in, and one to the whole project.
-}
type alias Secrets =
    { thisChat : List Secret, project : List Secret }


{-| Why an invite or a revoke did not happen.
-}
type Problem
    = NotAllowed
    | AboveYourRole
    | UnknownChat
    | NameEmpty
    | NameTooLong
    | NameNotText
    | UnknownInvite
    | Unreachable
    | NobodyPressed
    | Declined
    | NotGranted
    | Failed String


here : (List Person -> msg) -> Sub msg
here toMsg =
    let
        place =
            Decode.map3 (\screen file item -> { screen = screen, file = file, item = item })
                (Decode.field "screen" Decode.string)
                (Decode.oneOf [ Decode.field "file" (Decode.nullable Decode.string), Decode.succeed Nothing ])
                (Decode.oneOf [ Decode.field "item" (Decode.nullable Decode.string), Decode.succeed Nothing ])

        person =
            Decode.map6 (\id name colour given standing at -> { id = id, name = name, colour = colour, role = given, standing = standing, here = at })
                (Decode.field "person" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.oneOf [ Decode.field "colour" Decode.string, Decode.succeed "gray" ])
                (Decode.field "role" (Decode.map role Decode.string))
                (Decode.oneOf
                    [ Decode.field "owner" Decode.bool
                        |> Decode.map
                            (\owner ->
                                if owner then
                                    Owner

                                else
                                    Joined
                            )
                    , Decode.succeed Joined
                    ]
                )
                (Decode.oneOf [ Decode.field "here" (Decode.nullable place), Decode.succeed Nothing ])
    in
    Live.listen "people.here" (\value -> toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list person) value)))


agents : (List Agent -> msg) -> Sub msg
agents toMsg =
    let
        agent =
            Decode.map4 (\name model colour mark -> { name = name, model = model, colour = colour, mark = mark })
                (Decode.field "name" Decode.string)
                (Decode.field "model" Decode.string)
                (Decode.oneOf [ Decode.field "colour" Decode.string, Decode.succeed "gray" ])
                (Decode.oneOf [ Decode.field "mark" (Decode.nullable Decode.string), Decode.succeed Nothing ])
    in
    Live.listen "people.agents" (\value -> toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list agent) value)))


project : (String -> msg) -> Sub msg
project toMsg =
    Live.listen "people.project" (\value -> toMsg (Result.withDefault "this project" (Decode.decodeValue (Decode.field "project" Decode.string) value)))


zone : (Int -> msg) -> Sub msg
zone toMsg =
    Live.listen "people.project" (\value -> toMsg (Result.withDefault 0 (Decode.decodeValue (Decode.field "offset" Decode.int) value)))


invites : (List Invited -> msg) -> Sub msg
invites toMsg =
    let
        invited =
            Decode.map7 (\id name given expires scope by company -> { id = id, name = name, role = given, expires = expires, scope = scope, company = company, by = by })
                (Decode.field "invite" Decode.string)
                (Decode.field "name" Decode.string)
                (Decode.field "role" (Decode.map role Decode.string))
                (Decode.field "expires" Decode.int)
                (Decode.field "scope" scoped)
                (Decode.field "by" Decode.string)
                keptFor
    in
    Live.listen "people.invites" (\value -> toMsg (Result.withDefault [] (Decode.decodeValue (Decode.list invited) value)))


invite : { name : String, role : Role, hours : Int, scope : Scope } -> Task Problem Invite
invite order =
    minting [] order


inviteTo : Audience -> { name : String, role : Role, hours : Int, scope : Scope } -> Task Problem Invite
inviteTo audience order =
    minting
        [ ( "audience"
          , Encode.string
                (case audience of
                    Anyone ->
                        "anyone"

                    OnlyMyCompany ->
                        "company"
                )
          )
        ]
        order


minting : List ( String, Encode.Value ) -> { name : String, role : Role, hours : Int, scope : Scope } -> Task Problem Invite
minting kept order =
    let
        minted =
            Decode.field "kind" Decode.string
                |> Decode.andThen
                    (\kind ->
                        if kind == "invite.minted" then
                            Decode.field "payload"
                                (Decode.map8 (\id person name link given expires scope company -> { id = id, person = person, name = name, link = link, role = given, expires = expires, scope = scope, company = company })
                                    (Decode.field "invite" Decode.string)
                                    (Decode.field "person" Decode.string)
                                    (Decode.field "name" Decode.string)
                                    (Decode.field "link" Decode.string)
                                    (Decode.field "role" (Decode.map role Feed.constructor))
                                    (Decode.field "expires" Decode.int)
                                    (Decode.oneOf [ Decode.field "scope" scoped, Decode.succeed ThisProject ])
                                    keptFor
                                )

                        else
                            Decode.fail kind
                    )

        command =
            Encode.object
                [ ( "kind", Encode.string "person.invite" )
                , ( "payload"
                  , Encode.object
                        (kept ++ [ ( "name", Encode.string order.name )
                        , ( "role"
                          , Encode.string
                                (case order.role of
                                    Watch ->
                                        "guest"

                                    Comment ->
                                        "member"

                                    Drive ->
                                        "builder"

                                    RunAndApprove ->
                                        "approver"
                                )
                          )
                        , ( "hours", Encode.int order.hours )
                        , ( "scope"
                          , case order.scope of
                                ThisProject ->
                                    Encode.string "project"

                                ThisChat chat ->
                                    Encode.list identity [ Encode.string "chat", Encode.object [ ( "chat", Encode.string chat ) ] ]
                          )
                        ])
                  )
                ]
    in
    Elm.Kernel.Agent.call "people.invite" command
        |> Agent.mapErr problem
        |> Agent.andThen
            (\answer ->
                case Decode.decodeValue (Decode.index 0 minted) answer of
                    Ok made ->
                        Agent.succeed made

                    Err _ ->
                        Agent.fail (Failed "no invite came back")
            )


secrets : (Secrets -> msg) -> Sub msg
secrets toMsg =
    let
        what word =
            case word of
                "github_token" ->
                    "a GitHub token"

                "gitlab_token" ->
                    "a GitLab token"

                "slack_token" ->
                    "a Slack token"

                "anthropic_key" ->
                    "an Anthropic key"

                "openai_key" ->
                    "an OpenAI key"

                "stripe_key" ->
                    "a Stripe key"

                "aws_key" ->
                    "an AWS key"

                "google_key" ->
                    "a Google key"

                "npm_token" ->
                    "an npm token"

                "bearer_token" ->
                    "a bearer token"

                "jwt" ->
                    "a sign-in token"

                "private_key" ->
                    "a private key"

                "secrets_file" ->
                    "a file of secrets"

                _ ->
                    "a password or key"

        found =
            Feed.constructor
                |> Decode.andThen
                    (\word ->
                        if word == "chat" then
                            Decode.index 1 (Decode.map InChat (Decode.field "step" Decode.string))

                        else
                            Decode.index 1 (Decode.map InFile (Decode.field "path" Decode.string))
                    )

        listed =
            Decode.list
                (Decode.map2
                    (\word at ->
                        { what = what word
                        , found =
                            case ( word, at ) of
                                ( "secrets_file", InFile path ) ->
                                    FileOfSecrets path

                                _ ->
                                    at
                        }
                    )
                    (Decode.field "kind" Feed.constructor)
                    (Decode.field "place" found)
                )

        nothing =
            { thisChat = [], project = [] }
    in
    Live.listen "people.secrets"
        (\value ->
            toMsg
                (Result.withDefault nothing
                    (Decode.decodeValue (Decode.map2 (\thisChat project -> { thisChat = thisChat, project = project }) (Decode.field "this_chat" listed) (Decode.field "project" listed)) value)
                )
        )


revoke : String -> Task Problem ()
revoke id =
    Elm.Kernel.Agent.call "people.revoke" (Encode.object [ ( "kind", Encode.string "invite.revoke" ), ( "payload", Encode.object [ ( "invite", Encode.string id ) ] ) ])
        |> Agent.mapErr problem
        |> Agent.map (\_ -> ())


keptFor : Decode.Decoder (Maybe String)
keptFor =
    Decode.oneOf [ Decode.field "company" (Decode.nullable Decode.string), Decode.succeed Nothing ]


role : String -> Role
role word =
    case word of
        "approver" ->
            RunAndApprove

        "builder" ->
            Drive

        "member" ->
            Comment

        _ ->
            Watch


scoped : Decode.Decoder Scope
scoped =
    Feed.constructor
        |> Decode.andThen
            (\word ->
                if word == "chat" then
                    Decode.index 1 (Decode.map ThisChat (Decode.field "chat" Decode.string))

                else
                    Decode.succeed ThisProject
            )


problem : String -> Problem
problem said =
    case said of
        "not_permitted" ->
            NotAllowed

        "owner_only" ->
            NotAllowed

        "invite_role_above" ->
            AboveYourRole

        "invite_chat_unknown" ->
            UnknownChat

        "name_empty" ->
            NameEmpty

        "name_too_long" ->
            NameTooLong

        "name_not_text" ->
            NameNotText

        "invite_unknown" ->
            UnknownInvite

        "invite_company_only" ->
            Failed "your company keeps what its people share inside"

        "invite_no_company" ->
            Failed "you are in no company here"

        "invite_unreachable" ->
            Unreachable

        "unattended" ->
            NobodyPressed

        "declined" ->
            Declined

        _ ->
            if String.startsWith "the manifest does not grant" said then
                NotGranted

            else
                Failed said
