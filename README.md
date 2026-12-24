# review-man

A native macOS app for reviewing GitHub pull requests. Read the diff, comment
on lines, reply to threads, resolve, approve or request changes, all anchored
to the authenticated `gh` CLI.

![PR Review](assets/image.jpg)

> **Status**: the desktop app is implemented end-to-end. The original terminal
> UI has been removed. Remaining release gates (Developer ID signing,
> notarization, clean-account Finder testing, and actual macOS 13 testing) are
> external.

## Desktop app

`PR Review.app` is a native SwiftUI application built by Swift Package Manager
(Apple Silicon). One resizable window per pull request, with multiple PRs in
separate windows and no duplicates for the same repository + PR.

- **Read the diff** with SF Mono, fixed line-number gutters, horizontal
  scrolling or wrapped lines (Diff > Wrap Lines, Option-Z, or Settings),
  syntax coloring, and word-level change highlighting.
- **List overview**: next to the canvas, the toolbar's List shows every file's diff stacked in one scroll, like GitHub's "Files changed": each file has a pinned header with its Viewed checkbox and folds away (viewed, binary and very long files start folded). Comments, threads and hidden-line expansion work there too.
- **Expand hidden lines**: each hunk header shows how many unchanged lines sit above it; click it to reveal 20 more (Option-click, or "Show all", for the whole gap). Lines come from the file at the PR's head commit, fetched once per file.
- **Change canvas**: see every changed file as a spatial card with a complete,
  readable patch, status, change density, comment counts, and viewed marks;
  click a card to open the focused diff for line-level comments. Pinch on a
  trackpad or use ⌘+/⌘−/⌘0 to zoom.
- **Large-PR degradation**: the canvas automatically tiers itself by PR size.
  Small PRs render complete patch cards; once the diff grows past a render
  budget (~2,000 patch rows, 60 files, or ~12k diff lines), cards collapse to
  file-name-only. Demo tiers: `small` stays full; `medium`, `large`, and
  `xlarge` degrade to file-name cards (`xlarge` to summaries). Click a card to
  open its focused diff, which is always the full, commentable view.
- **Comment inline**: click a line and add a draft (deleted lines become
  LEFT-side comments), or Shift-click for a multi-line range comment. Drafts
  are edited and deleted in place, with Undo/Redo, and persist automatically.
- **Threads**: expand, reply (retryable on failure), resolve/unresolve with
  optimistic updates and rollback.
- **Review**: comment, approve, or request changes with a summary; orphaned
  drafts (whose anchor left the diff) are excluded from submission and
  reattach automatically when their line returns.
- **Find in file**: Cmd-F searches the open diff's code; Return or Cmd-G
  moves to the next match, Shift-Return or Shift-Cmd-G to the previous, and
  the match is selected, so Cmd-C copies it. Drag across code to select it.
- **File sidebar** with an inline filter, expandable folder tree, status
  letters, ± counts, comment badges, and locally-persisted viewed marks.
  Press Cmd-Option-F to focus the filter, Cmd-Option-Left to collapse folders, or
  Cmd-Option-Right to expand them. Shift-click or Cmd-click files to select
  several: Toggle Viewed, "Viewed & Next" and the row menu then act on the
  whole selection. The eye button next to the filter hides viewed files, so
  the sidebar lists only what is left to review.
  The status button next to it shows only added, modified, deleted or renamed
  files, so "Mark Files Matching Filter Viewed" can take e.g. every deleted file.
  The magnifying glass switches the filter to a regular expression on paths
  or on the lines files add and remove; "Mark Files Matching Filter Viewed"
  then marks what it found. A file's menu also marks every file with the
  same change, or a similar one (most changed lines in common), viewed.
- **Focused file bar**: the open file's path, a Viewed checkbox and "Viewed & Next". Shift-Option-Cmd-V marks the file viewed and opens the next unviewed one; Ctrl-Option-Cmd-Down/Up jump between unviewed files; Cmd-[ and Cmd-] go back and forward between the canvas and the files you visited. Cmd-+ and Cmd-- change the diff text size (Cmd-0 resets it); on the canvas they zoom instead.
- **PR header** with state, review decision, CI checks (passed, failed, pending) and the description, shown as plain text.
- **Live status by Refresh**: while a pull request is open the toolbar checks GitHub every minute, shows its checks next to Refresh (click to open them on github.com), and shows "New changes" once commits land after the review loaded.
- **Inbox**: the sidebar's Inbox tab lists pull requests across all your repositories in collapsible sections: waiting for your review and your open PRs, plus optional Team (open PRs in organizations you choose) and Recently closed (your merged and closed PRs) sections. The filter menu switches sections on and off, groups by repository (each group folds), switches repositories on and off, and narrows every section to PRs with chosen labels; rows show their labels in GitHub colors. It refreshes every 5 minutes, when the filter changes, or on demand; choosing a PR opens it in the window.
- **`gh` onboarding**: the app discovers `gh` from your PATH, Apple Silicon
  Homebrew, or MacPorts (or a user-selected executable) and shows actionable
  status for missing, unauthenticated, expired, or under-scoped
  installations — without ever invoking a login shell.
- Full native menus and shortcuts, dark/light + high-contrast appearance,
  reduced-motion and reduced-transparency handling, and VoiceOver labels.

### Build and run the app

```sh
git clone https://github.com/namuan/review-man.git
cd review-man
make app     # debug build at build/PR Review.app
make run     # build + launch
make demo    # build + launch the offline load-test demo (250 files / 40k lines)
make app CONFIG=release   # release build
```

`make app` runs `swift build` and `scripts/build-app`, which assembles the
`.app` bundle, Info.plist, and `.icns` icon. It does not invoke `xcodebuild` or
`xcodegen`. To package without Make:

```sh
bash scripts/build-app release
```

To compile only the app executable (without a `.app` bundle):

```sh
swift build --configuration release --product PRReviewApp
```

The app registers the `pr-review://` URL scheme. `open pr-review://open/owner/repo/123`
opens or focuses that PR's window.

### The `pr-review` launcher

The `pr-review` executable is a thin desktop launcher: it resolves a PR
reference and hands it to the app through the `pr-review://` scheme.

```sh
make launcher               # builds .build/release/pr-review
pr-review https://github.com/owner/repo/pull/123   # full URL
pr-review owner/repo#123                           # shorthand
pr-review 123                                      # current repo, bare number
pr-review --demo                                   # open the app in demo mode
pr-review --help                                   # usage
pr-review --version                                # version
```

> The app must have been launched once so macOS registers the `pr-review://`
> scheme (the Makefile's `make app` / `make run` does this).

## Features

- **Full unified-diff engine** (parsed locally): added/deleted/modified/renamed
  files, binary files, hunk headers with context, correct old/new line numbers,
  word-level intra-line change highlighting, and a per-file "diff too large"
  fallback when the raw diff endpoint fails.
- **Syntax highlighting** with tree-sitter grammars (Swift, PHP, Go, Rust,
  Python, JS/TS/TSX, C/C++, Java, Ruby, shell, JSON, YAML, TOML, CSS, HTML,
  Markdown). Each side of a file's hunks is parsed as one text, so multi-line
  strings and comments color correctly, off the main thread and cached per file.
- **Inline comment threads** anchored to their lines, with LEFT-side (deleted
  line) support, resolved state, and outdated-thread sections.
- **Hide comments by reviewer**: hide every thread that any given comment
  author participated in, from the thread's context menu, the toolbar filter
  menu, or the Review menu. Hidden threads vanish from the diff and sidebar
  counts; a header strip lists hidden reviewers with one-click restore. The
  preference is local and keyed per pull request (it survives head changes and
  restarts).
- **Draft comments** with multi-line editing, multi-line range comments, and
  **automatic persistence to disk** — drafts survive crashes and restarts and
  survive head-SHA changes (valid anchors are kept, invalid ones are marked
  orphaned and excluded from submission until they reattach).
- **Submit**: comment / approve / request-changes, anchored to the head commit
  SHA; submissions reject 422s when the head moved (refresh re-fetches and
  re-anchors).
- **Demo mode with load testing**: `make demo` opens a synthetic monorepo-scale
  PR (250 files / 40k changed lines by default) so the whole pipeline — parse,
  anchor validation, sidebar search, hunk navigation, threads, highlighting —
  can be exercised offline at large scale. Named tiers and fully custom sizes
  are available (see [Demo load testing](#demo-load-testing)).

## Demo load testing

`make demo` launches the app in offline demo mode and opens a synthetic
load-test PR. It needs no `gh`, no network, and no persistence — everything is
generated deterministically, so the same command always opens the same PR.

| Scale    | Files | Changed lines | Typical PR                        |
|----------|------:|--------------:|-----------------------------------|
| `small`  |     4 |            31 | Curated sample (welcome button)   |
| `medium` |    50 |        10,000 | A busy feature PR                 |
| `large`  |   250 |        40,000 | A wide refactor / module split    |
| `xlarge` |   800 |       120,000 | A full monorepo migration         |

```sh
make demo                                            # large (default)
open "build/PR Review.app" --args --demo
open "build/PR Review.app" --args --demo --demo-scale xlarge
open "build/PR Review.app" --args --demo --demo-files 500 --demo-lines 60000
```

- The PR header stats (additions/deletions/changed files) are computed from the
  generated diff, so they always match what you see.
- Review threads are spread across files and anchored on real added lines, so
  thread navigation and inline replies are exercised at scale.
- The welcome screen's **Open demo** button keeps the tiny `small` sample for
  quick onboarding; `--demo` is the load-test path.
- Run `make bench` for release-mode parse/row-build/highlight timings
  (`PRReviewBench --fixture 50000 --files 250 --runs 3`), or `make smoke` for a
  headless debug-build timing sweep across `medium`/`large`/`xlarge`.

## Requirements

- macOS 13+ on Apple Silicon with a Swift 5.9+ toolchain and the macOS SDK.
- The [GitHub CLI](https://cli.github.com/) (`gh`) installed and authenticated:
  `brew install gh && gh auth login` (needs `repo` scope).

## Design notes

- **Drafts are local until you submit.** They are persisted to
  `~/Library/Application Support/pr-review/` keyed by `owner_repo_number_sha`
  and restored when you reopen the same head.
- **Replies are sent immediately** (GitHub's reply API has no pending-review
  batching). Only top-level comments are submitted as one review.
- **Viewed marks are local by default** (per head SHA). Settings > GitHub > "Sync viewed files with GitHub" mirrors them to GitHub's own viewed state: files viewed on github.com load as viewed, and marking a file here marks it there.
- **What a pull request opens into** is set in Settings > General: the pane (last used overview, canvas, list or first file), the diff layout, and whether the sidebar opens on the inbox or the files. On very big pull requests the list or a file opens faster: the canvas is only built once it shows.
- **Big pull requests** show their progress while loading: size, files fetched page by page once GitHub refuses the single diff (over 300 files), and a note when GitHub leaves files out (it lists at most 3,000, and some diffs are too large to show).
- **LEFT-side comments** use old-file line numbers; **RIGHT-side** use new-file
  line numbers, exactly as the GitHub API requires.
- **Orphaned drafts**: when a head changes and a draft's line disappears, the
  draft is marked orphaned, excluded from submission, and shown in its own
  section; it reattaches automatically if its anchor returns.
- **`gh` discovery**: inherited PATH, then Apple Silicon Homebrew and MacPorts,
  or an explicitly selected executable; health is checked with `gh --version`,
  `gh auth status`, and a minimal authenticated API request.

## Diagnostics

The app and `pr-review` launcher write asynchronous diagnostic logs to:

```text
~/Library/Logs/PR Review/PRReview.log
```

The active log rolls at 2 MiB and retains five archived files
(`PRReview.1.log` through `PRReview.5.log`). Logs record launches, URL/window
routing, PR loading and GitHub CLI calls, selection/render transitions,
persistence, refreshes, and review operations. Review bodies, raw `gh`
arguments, and token-shaped values are excluded or redacted.

```sh
tail -f "$HOME/Library/Logs/PR Review/PRReview.log"
```

## Testing

```sh
swift test   # unit tests: diff parser, word diff, tree-sitter highlighting,
             # row/payload builders, draft persistence, async cancellation +
             # ordering, head-SHA migration + orphans, dependency health,
             # incremental presentation updates, cache lifecycle + metrics,
             # desktop store/workflows/commands, launcher + URL handling
```

`PRReviewAppUITests` is an optional Xcode/XCTest UI-test harness for the
packaged app; it is not part of the SwiftPM build or test path. `PRReviewBench`
(release mode) generates 10k/50k/100k line synthetic diffs and measures the
large-diff acceptance targets.

## Project layout

```text
Sources/
  PRReviewKit/          reusable core (diff, GitHub, persistence, review
                        operations, launcher parsing)
  PRReviewSyntax/       tree-sitter grammars and highlight queries per language
  PRReviewDesktop/      SwiftUI app: store, workflows, views, commands, themes
  pr-review/            desktop launcher executable (pr-review:// handoff)
PRReviewApp/            SwiftPM app executable and bundle resources
scripts/build-app       SwiftPM build + macOS app-bundle packager
PRReviewAppUITests/     optional Xcode/XCTest UI tests
PRReview.xcodeproj/     optional Xcode project (xcodegen project.yml)
Tests/
  PRReviewKitTests/     core unit tests
  PRReviewDesktopTests/ desktop store/workflow/command unit tests
  PRReviewSyntaxTests/  highlighting per language
```

## License

MIT — see [LICENSE](LICENSE).
