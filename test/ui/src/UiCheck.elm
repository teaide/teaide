module UiCheck exposing (main)

import Html exposing (Html)
import Html.Attributes exposing (id)
import Ui exposing (Gutter(..), Large(..), Level(..), Medium(..), Orientation(..), Small(..), Spans(..), Step(..))
import Ui.Button
import Ui.Content
import Ui.DataTable
import Ui.Disclosure
import Ui.Field
import Ui.Ide
import Ui.IconButton
import Ui.Lists
import Ui.Modal
import Ui.Notification
import Ui.OverflowMenu
import Ui.Products
import Ui.Shell
import Ui.Status
import Ui.Switching
import Ui.Tag
import Ui.Text


main : Html ()
main =
    Html.main_ []
        [ section "grid"
            [ Ui.gridHtml
                (Ui.grid Narrow
                    Ui.FullWidth
                    [ Ui.column (Spans Sm4 Md8 Lg16) [ words "whole" ]
                    , Ui.column (Spans SmHidden Md4 Lg4) [ words "side" ]
                    , Ui.subgrid (Spans Sm4 Md4 Lg12) Condensed [ Ui.column (Spans Sm2 Md2 Lg6) [ words "inner" ] ]
                    ]
                )
            ]
        , section "grid-wide" [ Ui.gridHtml (Ui.grid Wide Ui.Contained [ Ui.column (Spans Sm1 Md1 Lg1) [] ]) ]
        , block "stack"
            (Ui.stack Vertical
                Spacing05
                [ Ui.stack Horizontal Spacing03 [ words "a", words "b" ]
                , Ui.stack Vertical Spacing13 []
                ]
            )
        , block "layer" (Ui.layer One Ui.Transparent [ Ui.layer Two Ui.WithBackground [ Ui.layer Three Ui.Transparent [] ] ])
        , section "shell"
            [ Ui.Shell.header { label = "TeaIDE", product = "TeaIDE", home = "#/" }
                [ Ui.Shell.menu { key = "project-menu", label = "Project", trigger = "sqlgg", glyph = "folder--details" }
                    [ Ui.Shell.entry "sqlgg" Ui.Shell.Current (Ui.Shell.Hook "project" "sqlgg") (), Ui.Shell.note "Recent" ]
                , Ui.Shell.item { label = "Diff", place = Ui.Shell.Elsewhere, hooks = [ Ui.Shell.Hook "mode" "Diff" ] } ()
                ]
                [ Ui.Shell.press { key = "notifications-action", label = "Notifications", glyph = "notification", badge = Ui.Shell.Counted 3, stance = Ui.Shell.Expanded Ui.Shell.Elsewhere, hooks = [] } ()
                , Ui.Shell.opens { key = "switcher", label = "All apps", glyph = "switcher", badge = Ui.Shell.Unbadged, hooks = [] }
                    [ Ui.Shell.switcher "All apps" [ Ui.Shell.switch { label = "Classic IDE", place = Ui.Shell.Current, hook = Ui.Shell.Unhooked } () ] ]
                ]
                (Ui.Shell.Rail [ Ui.Shell.link { label = "Explorer", glyph = "folder", place = Ui.Shell.Current, hook = Ui.Shell.Hook "view" "explorer" } () ] [ Ui.Shell.link { label = "Settings", glyph = "settings", place = Ui.Shell.Elsewhere, hook = Ui.Shell.Unhooked } () ])
            ]
        , section "ide"
            [ Ui.Ide.window Ui.Ide.WithRail
                { label = "Code", front = Just (Ui.Ide.front { picked = "editors", regions = [ { key = "editors", label = "Code" } ], onPick = \_ -> () }) }
                (Ui.Ide.SideBySide
                    (Ui.Ide.Leading
                        { region =
                            Ui.Ide.region { key = "left", ground = Ui.WithBackground }
                                [ Ui.Ide.stack { drop = "left", surface = "view:explorer", onZoom = () } (Ui.Ide.titled { title = "Explorer", drag = "explorer" }) [] ]
                        , width = Ui.Ide.Pixels 240
                        , label = "Resize the left dock"
                        , onResize = \_ -> ()
                        , onReset = ()
                        }
                        (Ui.Ide.Trailing
                            (Ui.Ide.Alone
                                (Ui.Ide.region { key = "center", ground = Ui.Transparent }
                                    [ Ui.Ide.stack { drop = "bottom", surface = "view:terminal", onZoom = () } (Ui.Ide.tabbed { picked = "terminal", tabs = [ { value = "terminal", label = "Terminal" } ], onPick = \_ -> () }) [ Html.text "act" ] ]
                                )
                            )
                            { region = Ui.Ide.region { key = "code", ground = Ui.Transparent } [], width = Ui.Ide.Shares 5 8, label = "Resize the code panel", onResize = \_ -> (), onReset = () }
                        )
                    )
                )
                []
            , Ui.Ide.window Ui.Ide.WithoutRail
                { label = "Narrow", front = Just (Ui.Ide.front { picked = "left", regions = [ { key = "left", label = "Explorer" } ], onPick = \_ -> () }) }
                (Ui.Ide.OneAtATime [ Ui.Ide.region { key = "left", ground = Ui.WithBackground } [] ])
                []
            ]
        , block "text"
            (Ui.stack Vertical
                Spacing03
                [ Ui.Text.heading Ui.Text.H2 Ui.Text.HeadingCompact01 "Title"
                , Ui.Text.paragraph Ui.Text.Label01 "label"
                , Ui.Text.paragraph Ui.Text.FluidHeading04 "page"
                ]
            )
        , block "button" (Ui.Button.view Ui.Button.Ghost Ui.Button.Small "Cancel" ())
        , block "button-pair" (Ui.Button.pair Ui.Button.Medium ( "Cancel", () ) ( "Invite", () ))
        , block "icon-button" (Ui.IconButton.view Ui.IconButton.Ghost Ui.IconButton.Small Ui.IconButton.BottomEnd { glyph = "close", label = "Close", onPress = () })
        , block "tag" (Ui.Tag.view Ui.Tag.Small Ui.Tag.CoolGray "draft")
        , block "notification" (Ui.Notification.inline Ui.Notification.Error Ui.Notification.LowContrast Ui.Notification.Persistent { title = "Failed", subtitle = "The tool did not answer." })
        , block "actionable"
            (Ui.Notification.actionable Ui.Notification.Warning
                Ui.Notification.LowContrast
                (Ui.Notification.Dismissible ())
                { title = "Waiting", subtitle = "Connect GitHub.", action = "Connect", onAction = () }
            )
        , block "text-input" (Ui.Field.textInput Ui.Field.Small (Ui.Field.Invalid "Not an email") { label = "Email", helper = "Who to invite", placeholder = "", value = "x", onInput = \_ -> () })
        , block "search" (Ui.Field.search Ui.Field.Small { label = "Search", placeholder = "Search tools", value = "", onSearch = \_ -> () })
        , block "content-switcher"
            (Ui.Switching.contentSwitcher Ui.Switching.SmallSwitcher Ui.Switching.LowContrast { label = "Mode", picked = "a", items = [ { value = "a", label = "Agents" } ], onPick = \_ -> () })
        , block "tabs" (Ui.Switching.tabs (Ui.Switching.ContainedTabs Ui.Switching.LargeContained) { label = "Sections", picked = "a", items = [ { value = "a", label = "Tools" } ], onPick = \_ -> () })
        , block "data-table" (Ui.DataTable.view Ui.DataTable.Small Ui.DataTable.Plain Ui.DataTable.Unselectable Ui.DataTable.AllRows { label = "Tools", title = "Tools", description = "", toolbar = [ Ui.DataTable.search "Search tools" ], columns = [ "Name" ], rows = [ { key = "git", cells = [ words "git" ] } ] })
        , block "structured-list" (Ui.Lists.structured Ui.Lists.Condensed Ui.Lists.Flush { columns = [ "Tool" ], rows = [ [ words "git" ] ] })
        , block "contained-list" (Ui.Lists.contained Ui.Lists.Disclosed Ui.Lists.Small { label = "People", items = [ words "Ada" ] })
        , block "modal"
            (Ui.Modal.view Ui.Modal.Small
                Ui.Modal.Open
                (Ui.Modal.Transactional { cancel = "Cancel", confirm = "Invite", onConfirm = () })
                { label = "Session", heading = "Invite people", body = [ words "body" ], onClose = () }
            )
        , block "inline-loading" (Ui.Status.inlineLoading Ui.Status.Active "Loading tools")
        , block "skeleton" (Ui.Status.skeleton Ui.Status.Heading)
        , block "progress" (Ui.Status.progress Ui.Status.SmallBar { label = "Budget", helper = "3 of 10", value = 3, max = 10 })
        , block "accordion" (Ui.Disclosure.accordion Ui.Disclosure.Small Ui.Disclosure.ChevronEnd [ { title = "More", openness = Ui.Disclosure.Open, body = [ words "x" ] } ])
        , block "tree"
            (Ui.Disclosure.tree Ui.Disclosure.ExtraSmallTree
                { label = "Files"
                , picked = "a.ml"
                , nodes = [ Ui.Disclosure.Branch { key = "src", label = "src", openness = Ui.Disclosure.Open, children = [ Ui.Disclosure.Leaf { key = "a.ml", label = "a.ml" } ] } ]
                , onPick = \_ -> ()
                }
            )
        , block "tile" (Ui.Content.tile [ words "t" ])
        , block "clickable-tile" (Ui.Content.clickableTile () [ words "t" ])
        , block "snippet" (Ui.Content.codeSnippet Ui.Content.Single Ui.Content.WithCopy "opam install")
        , block "definition" (Ui.Content.definition "Gate" "A check that blocks a merge")
        , block "toggletip" (Ui.Content.toggletip Ui.Content.Below { label = "About", body = "Why" })
        , block "overflow" (Ui.OverflowMenu.view Ui.OverflowMenu.Small "Options" [ Ui.OverflowMenu.Item "Rename" (), Ui.OverflowMenu.DangerItem "Delete" () ])
        , block "empty-state" (Ui.Products.emptyState Ui.Products.NoData Ui.Products.SmallEmpty Ui.Products.Illustrated { title = "No tools yet", subtitle = "Connect one.", actions = [], links = [] })
        , block "page-header" (Ui.Products.pageHeader { title = "Integrations", description = "", tags = [], actions = [] })
        , block "side-panel" (Ui.Products.sidePanel Ui.Products.Medium Ui.Products.FromRight Ui.Products.Open { title = "Settings", label = "TeaIDE", body = [ words "b" ], onClose = () })
        , block "tearsheet" (Ui.Products.tearsheet Ui.Products.Narrow Ui.Products.Closed { label = "Store", title = "Install", description = "d", body = [], actions = [], onClose = () })
        ]


section : String -> List (Html ()) -> Html ()
section name body =
    Html.section [ id name ] body


block : String -> Ui.Block () -> Html ()
block name drawn =
    section name [ Ui.blockHtml drawn ]


words : String -> Ui.Block ()
words text =
    Ui.embed (Html.text text)
