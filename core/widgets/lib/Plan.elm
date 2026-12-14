module Plan exposing (Changed, Claim(..), Planned, Plan, Problem(..), give, read, retitle, write)

{-| A room's plan (board L), as the person who pressed, for a widget whose app.json holds `"plan": "reads"` (read) or
`"plan": "acts"` (also change it) in `rights.modules`. `Plan.read` gives the tasks in order, each open or held by an
agent with its lease, and the next lease number. `Plan.write` adds a task, `Plan.retitle` renames one, and `Plan.give`
gives one to an agent by its key, with a lease number from `next` to take it over from the agent holding it; each
answers the task's number and its lease. Changing the plan needs the Steer right and asks the person first.

    update msg model =
        case msg of
            Add ->
                ( model, Live.attempt Written (Plan.write "c1" "Write the parser") )

-}

import Agent exposing (Task)
import Feed
import Json.Decode as Decode
import Json.Encode as Encode


{-| Whether a task is open, or held by an agent (its key) under a lease.
-}
type Claim
    = Open
    | Held { agent : String, lease : Int }


{-| A task of the plan: its number, title and claim.
-}
type alias Planned =
    { number : Int, title : String, claim : Claim }


{-| The tasks, and the lease number the next claim gets.
-}
type alias Plan =
    { tasks : List Planned, next : Int }


{-| A task just changed: its number, and its lease when an agent holds it.
-}
type alias Changed =
    { task : Int, lease : Maybe Int }


{-| Why a call did not happen.
-}
type Problem
    = NotAllowed
    | NoRoom
    | Refused
    | NobodyPressed
    | Declined
    | NotGranted
    | Failed String


read : String -> Task Problem Plan
read conversation =
    let
        claim =
            Feed.constructor
                |> Decode.andThen
                    (\word ->
                        if word == "held" then
                            Decode.index 1 (Decode.map2 (\agent lease -> Held { agent = agent, lease = lease }) (Decode.field "agent" Decode.string) (Decode.field "lease" Decode.int))

                        else
                            Decode.succeed Open
                    )

        planned =
            Decode.map3 (\number title claimed -> { number = number, title = title, claim = claimed })
                (Decode.field "number" Decode.int)
                (Decode.field "title" Decode.string)
                (Decode.field "claim" claim)
    in
    answered "plan.listed" (Elm.Kernel.Agent.call "plan.read" (command "plan.read" conversation [])) (Decode.map2 (\tasks next -> { tasks = tasks, next = next }) (Decode.field "tasks" (Decode.list planned)) (Decode.field "next_lease" Decode.int))


write : String -> String -> Task Problem Changed
write conversation title =
    answered "plan.changed" (Elm.Kernel.Agent.call "plan.write" (command "plan.write" conversation [ ( "title", Encode.string title ) ])) changed


retitle : String -> Int -> String -> Task Problem Changed
retitle conversation number title =
    answered "plan.changed" (Elm.Kernel.Agent.call "plan.retitle" (command "plan.retitle" conversation [ ( "task", Encode.int number ), ( "title", Encode.string title ) ])) changed


give : String -> Int -> String -> Maybe Int -> Task Problem Changed
give conversation number agent lease =
    answered "plan.changed" (Elm.Kernel.Agent.call "plan.give" (command "plan.give" conversation ([ ( "task", Encode.int number ), ( "agent", Encode.string agent ) ] ++ Maybe.withDefault [] (Maybe.map (\given -> [ ( "lease", Encode.int given ) ]) lease)))) changed


changed : Decode.Decoder Changed
changed =
    Decode.map2 (\task lease -> { task = task, lease = lease }) (Decode.field "task" Decode.int) (Decode.oneOf [ Decode.field "lease" (Decode.nullable Decode.int), Decode.succeed Nothing ])


command : String -> String -> List ( String, Encode.Value ) -> Encode.Value
command kind conversation fields =
    Encode.object [ ( "kind", Encode.string kind ), ( "payload", Encode.object (( "conversation", Encode.string conversation ) :: fields) ) ]


answered : String -> Task String Decode.Value -> Decode.Decoder a -> Task Problem a
answered expected call decoder =
    let
        problem said =
            case said of
                "not_permitted" ->
                    NotAllowed

                "beyond_other_chat" ->
                    NotAllowed

                "room_not_found" ->
                    NoRoom

                "correction_refused" ->
                    Refused

                "unattended" ->
                    NobodyPressed

                "declined" ->
                    Declined

                _ ->
                    if String.startsWith "the manifest does not grant" said then
                        NotGranted

                    else
                        Failed said
    in
    call
        |> Agent.mapErr problem
        |> Agent.andThen
            (\answer ->
                Result.withDefault (Agent.fail (Failed "nothing came back"))
                    (Result.map Agent.succeed (Decode.decodeValue (Decode.index 0 (Decode.field "kind" Decode.string |> Decode.andThen (\kind -> if kind == expected then Decode.field "payload" decoder else Decode.fail kind))) answer))
            )
