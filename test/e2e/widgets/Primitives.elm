module Primitives exposing (main)

import Action
import Bus
import Live
import Widget


type alias Model =
    { environment : String, region : String, service : String, labels : List String, status : String, from : String, to : String, page : Int }


type Msg
    = Picked String String
    | Labelled (List String)
    | Typed String
    | Pressed String
    | Paged Int
    | Switched Widget.Switch
    | Numbered Float


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { environment = "production", region = "eu-west-1", service = "checkout", labels = [ "web" ], status = "All", from = "main", to = "release/2026.12", page = 1 }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Picked "environment" value ->
            ( { model | environment = value }, Cmd.none )

        Picked "region" value ->
            ( { model | region = value }, Cmd.none )

        Picked "service" value ->
            ( { model | service = value }, Cmd.none )

        Picked "status" value ->
            ( { model | status = value }, Cmd.none )

        Picked "from" value ->
            ( { model | from = value }, Cmd.none )

        Picked "to" value ->
            ( { model | to = value }, Cmd.none )

        Picked _ _ ->
            ( model, Cmd.none )

        Labelled labels ->
            ( { model | labels = labels }, Cmd.none )

        Paged page ->
            ( { model | page = page }, Cmd.none )

        Typed _ ->
            ( model, Cmd.none )

        Pressed _ ->
            ( model, Cmd.none )

        Switched _ ->
            ( model, Cmd.none )

        Numbered _ ->
            ( model, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    let
        deploys =
            [ ( "d-1042", [ Widget.text "checkout", Widget.status Bus.Done "Live", Widget.text "12 min ago" ] )
            , ( "d-1041", [ Widget.text "search", Widget.status Bus.Running "Rolling out", Widget.text "31 min ago" ] )
            , ( "d-1040", [ Widget.text "payments", Widget.status Bus.Failed "Rolled back", Widget.text "2 h ago" ] )
            ]

        throughput =
            List.map (\( hour, value ) -> { group = "Requests", key = hour, value = value }) [ ( "08:00", 120 ), ( "09:00", 180 ), ( "10:00", 240 ), ( "11:00", 210 ) ]
    in
    Widget.screen "Primitives" <| Widget.column
        [ Widget.paneBar
            [ Widget.iconButton Widget.RefreshIcon "Refresh" (Action.Tell (Pressed "refresh"))
            , Widget.iconButton Widget.SettingsIcon "Settings" (Action.Tell (Pressed "settings"))
            ]
        , Widget.toolbar
            [ Widget.select "Environment" [ "production", "staging", "preview" ] model.environment (Picked "environment")
            , Widget.dropdown "Region" [ "eu-west-1", "us-east-1", "ap-south-1" ] model.region (Picked "region")
            , Widget.comboBox "Service" [ "checkout", "search", "payments" ] model.service (Picked "service")
            , Widget.multiSelect "Labels" [ "web", "worker", "cron" ] model.labels Labelled
            ]
        , Widget.toolbar
            [ Widget.search "Search the log" Typed
            , Widget.tonedButton Widget.Normal "Export" (Pressed "export")
            , Widget.iconButton Widget.FilterIcon "Filter" (Action.Tell (Pressed "filter"))
            , Widget.menu [ ( "Rename", Pressed "rename" ), ( "Archive", Pressed "archive" ) ]
            ]
        , Widget.heading "New service"
        , Widget.form
            [ Widget.textInput "Name" "checkout-v2" Typed
            , Widget.select "Team" [ "Payments", "Search", "Platform" ] "Payments" (Picked "team")
            , Widget.number "Replicas" { value = 3, min = 1, max = 12, step = 1 } Numbered
            , Widget.date "Start" "2026-12-08" Typed
            , Widget.textArea "What it serves" Typed
            , Widget.toggle "Autoscale" Widget.On Switched
            , Widget.checkbox "Page the owner on failure" Widget.Off Switched
            , Widget.radio "Tier" [ "Gold", "Silver", "Bronze" ] "Silver" (Picked "tier")
            ]
            "Create service"
            (Pressed "create")
        , Widget.line
            [ Widget.select "From" [ "main", "develop" ] model.from (Picked "from")
            , Widget.select "To" [ "release/2026.12", "release/2026.11" ] model.to (Picked "to")
            ]
        , Widget.columns
            [ Widget.card "Throughput" (Widget.chart Widget.LineChart "Requests per hour" throughput) []
            , Widget.card "Today" (Widget.column [ Widget.stat "Deploys" "14", Widget.progress "Error budget" 72 100 ]) [ Widget.link "Open the dashboard" (Pressed "dashboard") ]
            ]
        , Widget.dataTable
            { title = "Deploys"
            , description = "The latest deploys of every service"
            , toolbar = [ Widget.tableSearch "Search deploys", Widget.dropdown "Status" [ "All", "Live", "Failed" ] model.status (Picked "status"), Widget.tonedButton Widget.Normal "Add" (Pressed "add") ]
            , columns = [ "Service", "State", "When" ]
            }
            deploys
        , Widget.tabs
            [ ( "Overview", Widget.keyValue [ ( "Owner", "Payments team" ), ( "Runtime", "OCaml 5.4" ), ( "Region", model.region ) ] )
            , ( "Review: The counts were right: 475 cases before and 478 after, the three new ones are the duplicates we expected", Widget.text "The three new cases are the duplicates the migration was meant to show." )
            , ( "History", Widget.timeline [ { label = "Built", note = "08:12", step = Widget.Complete }, { label = "Deployed", note = "08:20", step = Widget.Current } ] )
            ]
        , Widget.grid
            [ ( 4, Widget.tile [ Widget.stat "Requests" "1.2k" ] )
            , ( 4, Widget.tile [ Widget.stat "Errors" "3" ] )
            , ( 4, Widget.tile [ Widget.stat "Latency" "84 ms" ] )
            , ( 4, Widget.clickableTile (Pressed "incidents") [ Widget.label "Incidents", Widget.muted "None open" ] )
            ]
        , Widget.columns
            [ Widget.emptyState Widget.NoData "No alerts yet" "Alerts show here when a monitor fires." [ Widget.tonedButton Widget.Normal "Add a monitor" (Pressed "monitor") ]
            , Widget.column [ Widget.loading Widget.Active "Loading the logs", Widget.skeleton 3 ]
            , Widget.notification Widget.Error "The deploy failed" "The health check timed out after 30 s."
            ]
        , Widget.columns
            [ Widget.canvas
                [ { id = "web", x = 16, y = 16, width = 160, height = 64, body = Widget.label "Web" }
                , { id = "api", x = 224, y = 16, width = 160, height = 64, body = Widget.label "API" }
                ]
                [ { from = "web", to = "api", label = "calls" } ]
            , Widget.table [ "Service", "Calls" ] [ [ Widget.text "web", Widget.text "1,204" ], [ Widget.text "api", Widget.text "3,310" ] ]
            ]
        , Widget.accordion [ ( "Runbook", Widget.bullets [ Widget.text "Check the health endpoint", Widget.text "Roll back if it fails twice" ] ) ]
        , Widget.line [ Widget.tag Widget.Green "healthy", Widget.tag Widget.Blue "web", Widget.status Bus.Running "Rolling out" ]
        , Widget.steps [ ( "Build", Widget.Complete ), ( "Test", Widget.Current ), ( "Deploy", Widget.Incomplete ) ]
        , Widget.pagination { page = model.page, size = 10, total = 42 } Paged
        ]
