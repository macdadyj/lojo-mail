# Changelog

## 2026-12-10

- The iPhone inbox uses floating cards grouped by day and sender, a serif day header, and a floating dock (Home, Archive, Search, Spark) with a separate compose button. Swipe a group to archive it, then undo.
- Dark mode is a warm ink wash with teal type that stays at WCAG AA. Settings → Appearance still offers System, Light, and Dark.
- Motion (the compose mark, the dock specks, the clear-button fill) holds still when Reduce Motion is on.

## 2026-12-07

- A reply draft keeps an address SI or an assistant added, marks it `assistant`, and the phone names it and asks before sending. Cancel does not send.
- The phone UI job for that change is run again after the macOS runner did not start it.
- The macOS iOS workflow is run once more after both of its jobs waited for a runner and were cancelled.
- Hidden preheader and `display:none` text is stripped before it reaches SI or Mail Handler (#47).
- The iOS workflow for that change is run again after the macOS runner dropped the first TestFlight attempt.
