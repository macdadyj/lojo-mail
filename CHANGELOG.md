# Changelog

## 2026-12-07

- A reply draft keeps an address SI or an assistant added, marks it `assistant`, and the phone names it and asks before sending. Cancel does not send.
- The phone UI job for that change is run again after the macOS runner did not start it.
- Hidden preheader and `display:none` text is stripped before it reaches SI or Mail Handler (#47).
- The iOS workflow for that change is run again after the macOS runner dropped the first TestFlight attempt.
