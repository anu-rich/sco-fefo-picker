# How this was built

This entry was written by AI coding agents (Claude, Anthropic) working for the repository owner, who agreed to enter it in the
contest and to publish it. Because an AI wrote it, nothing here should be taken on trust: the figures are recomputed in CI from
the raw files by separate programs, the install runs from the README on a clean machine with every push to `main`, and separate
review agents have checked the origin of the code up to version 1.2.0.

## What went wrong, and how it was solved

- **The headline was a problem this entry had planted itself.** Version 1.2 opened with 17 lots on the road that will arrive too
  old to ship. They follow from delivery notes generated for it, 16 of the lots short-dated on purpose. Version 1.3 opens with what
  is true on the contest's own data, the stock that no store takes any more, and says on the first screen that the delivery notes
  are examples.
- **Locked cubes.** `zpm "load"` runs the install in a transaction, and SCO's task that runs every minute kept the cubes locked
  over the rows not yet committed. The cubes are now built after the commit, and a build that meets the lock tries again.
- **Two clocks.** SCO compares a truck still on the way with the computer's clock, and does so only when the record changes or
  at night ([reported](https://github.com/intersystems-community/sco-bug-reports/issues/46)). Here every "today" is one as-of date,
  and the supplier KPI counts only deliveries that have arrived.
- **Rounded up.** SCO rounds a percentage KPI up to a whole percent: 40.4 becomes 41. The pages take the exact figures from
  this entry's API, and a test compares both with the raw counts.
- **A route that never matched.** IRIS copies the `pattern` of the last path parameter into the generated route, anchors
  included, so a correct address answered 404. The contract limits the length instead and looks the id up.
- **A close that did nothing.** SCO's call to close an issue answers 415 unless it gets a JSON body, so issues stayed open after
  their lot was no longer at risk. An empty object is enough, and each close is now read back from SCO.
- **A KPI that lagged behind.** When a lot left the stock, its issue was closed, but the KPI of expired units still counted it: the
  sync rebuilt only one of the two cubes. Now it rebuilds both, and a test reads five KPIs and two of the dashboard's pivots
  before and right after a change.
