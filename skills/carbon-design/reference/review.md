# What good TeaIDE UI looks like: a critique checklist

Use it on a screenshot (`Design.screenshot`) next to the findings of `Design.critique`. Each item names what fails
and what to do instead.

## It reads as a tool, not a dashboard

- No page header above a workspace surface (an editor, a terminal, a preview, a review). A document page gets a
  `heading-03` title, not a 165 px header.
- Regions touch, divided by 1 px hairlines. Fail: 16 px gutters of `$background` around panes, tiles inside panes,
  cards of one line each.
- Figures that belong together are a line of facts or a summary strip, not a row of big-number tiles.

## Hierarchy survives grayscale

- Squint, or look at the critique's hierarchy finding: one thing is the most important, and it is the largest or the
  boldest. Fail: five headings of the same size competing; a title no larger than its body; everything bold.
- One primary button per view. Fail: two primaries, or blue text buttons in every row.

## The colour budget holds

- The accent appears at most in: the active tab, the current rail item, the selected row, one primary button, focus.
- Status is an icon plus a word. Fail: filled coloured pills, red badges on several icons, colour as the only signal.
- Large coloured areas are only diff tints and syntax colours.

## Spacing and type are on the scale

- Every gap is 2, 4, 8, 12, 16, 24, 32, 40 or 48 px; text starts on one left edge 16 px in. The critique's spacing
  finding lists what is off the scale.
- In a pane, a title, its text, the first row's icon, an accordion's heading, a table's first header and a notification
  start on that one edge; rows, tables and accordions run edge to edge with their text on it. Nothing touches the tab
  strip above. Fail: a title flush with the pane's edge, a table inset twice. The critique's inset and alignment
  findings list them.
- Headings, table headers, tab labels and buttons wrap between words or cut with an ellipsis and a title; never
  "Severit / y". The critique's word_breaks finding lists them.
- Three or four type sizes in a view, all from the productive set; nothing under 12 px; code at 14/20.

## Density fits the place

- In panes: `xs` 24 px rows, `sm` 32 px headers and tabs, `sm` buttons. Fail: 48 px rows in a side panel, `lg` buttons
  in a toolbar.
- Targets at least 24×24. The critique's density finding lists smaller ones.

## Nothing breaks at the edges

- Nothing overflows sideways at 1024 px or in a 17 rem dock; long names wrap or truncate with the full text in a
  tooltip; numbers do not push columns out. The critique's overflow finding lists clipped elements.
- Contrast: body text 4.5:1, large text and icons 3:1, in g100 and g10.

## Every state has copy

- Loading (skeleton first, inline loading for actions), empty (one line, one action, no illustration in a pane), error
  (what happened and what to do), partial, offline. A capture shows one state: shoot the others (an empty project, a
  failing tool) or say which you did not check.

## Words

- Sentence case; verbs on buttons; no "Click here", no exclamation marks; short relative times; units on numbers.
