# DevAssistWidget macOS

DevAssistWidget is a native macOS menu-bar utility for monitoring GitLab merge requests and Jira tickets that are relevant to a configured user email.

## What It Does

- Stores GitLab and Jira tokens locally in macOS Keychain.
- Monitors user-scoped GitLab MRs and Jira issues through provider plugins.
- Normalizes updates into one focused inbox.
- Shows private macOS notifications for reviewer comments, MR activity, and Jira status/activity changes.
- Provides a compact Focused Inbox menu-bar UI with filters, unread state, snooze, mark-seen, refresh, pause, and source-link actions.

## Run Locally

```bash
./script/build_and_run.sh
```

Useful modes:

```bash
./script/build_and_run.sh --verify
./script/build_and_run.sh --logs
./script/build_and_run.sh --telemetry
./script/build_and_run.sh --debug
```

## Verify

```bash
swift run DevAssistCoreChecks
```

The active Command Line Tools install on this machine does not expose `XCTest` or
the Swift `Testing` module to SwiftPM, so automated checks live in a small
executable harness instead of a framework-backed test target.

## Notes

The app is intentionally menu-bar-only in v1. It runs as an accessory app without a normal Dock window.
