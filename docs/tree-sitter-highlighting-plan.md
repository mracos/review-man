# Tree-sitter syntax highlighting

Replace the hand-rolled line tokenizer (`PRReviewKit/Highlight`: `Highlighter`, `LanguageDefs`, `SyntaxTokenCache`) with tree-sitter grammars and their upstream `highlights.scm` queries, drawn by the AppKit diff surface.

## Why

The line tokenizer sees one line at a time and knows keywords from a hard-coded list. It cannot color a multi-line string or block comment, a function name, a property or a parameter, and every new language means another hand-written `Language` table. Tree-sitter parses the code, so all of that comes from the grammar's own query, and a new language is one package line plus one registry entry.

Deleting the old tokenizer, its cache and their tests removes about 670 lines.

## Spike results (2026-12-24)

Spike package built with Swift 6.1 tools, macOS 13 target, `swiftLanguageModes: [.v5]`, the same settings as `Package.swift`.

- Core: `tree-sitter/swift-tree-sitter` 0.10.0 (the old `ChimeHQ/SwiftTreeSitter` URL redirects there). It pulls `tree-sitter/tree-sitter` 0.25.x.
- These grammars resolve and link together, each with a `queries` resource bundle:

  | Grammar | Pin | Note |
  | --- | --- | --- |
  | `alex-pinkus/tree-sitter-swift` | `0.7.4-with-generated-files` | plain tags ship without `src/tree_sitter/parser.h` |
  | `tree-sitter/tree-sitter-php` | 0.26.0 | diff fragments need `tree_sitter_php_only`: the full grammar treats code without `<?php` as text |
  | `tree-sitter/tree-sitter-typescript` | 0.23.2 | query must be JavaScript's `highlights.scm` followed by TypeScript's |
  | `tree-sitter/tree-sitter-javascript` | 0.23.1 | 0.25.0 drops its scanner (see below) |
  | `tree-sitter/tree-sitter-python` | 0.23.6 | 0.25.0 drops its scanner |
  | `tree-sitter/tree-sitter-go` | 0.25.0 | |
  | `tree-sitter/tree-sitter-rust` | 0.24.2 | |
  | `tree-sitter/tree-sitter-ruby` | 0.23.1 | |
  | `tree-sitter/tree-sitter-bash` | 0.25.1 | |
  | `tree-sitter/tree-sitter-json` | 0.24.8 | |
  | `tree-sitter-grammars/tree-sitter-yaml` | 0.7.0 | 0.7.2 drops its scanner |
  | `tree-sitter/tree-sitter-css` | 0.23.2 | 0.25.0 drops its scanner |
  | `tree-sitter/tree-sitter-html` | 0.23.2 | |
  | `tree-sitter-grammars/tree-sitter-markdown` | 0.5.4 | block and inline grammars |
  | `tree-sitter/tree-sitter-cpp` | 0.23.4 | its query only adds to C's, so it yields nothing alone |
  | `tree-sitter/tree-sitter-java` | 0.23.5 | |
  | `tree-sitter-grammars/tree-sitter-toml` | 0.7.0 | |

- Broken upstream, left out:
  - `tree-sitter-c` (0.23.6 and 0.24.1): its test target names the `SwiftTreeSitter` product without a package, which SwiftPM 6.1 rejects, and the error fails resolution for the whole graph. `.c`/`.h` files parse with the C++ grammar using C's `highlights.scm`, vendored as a small resource next to the registry.
  - `tree-sitter-hcl` 1.2.0 builds but ships no queries.
  - Newer releases generated from the current tree-sitter template (`javascript`, `python` 0.25.0, `yaml` 0.7.2, `css` 0.25.0) add `scanner.c` only when `FileManager.default.fileExists(atPath: "src/scanner.c")`, which is evaluated against the wrong working directory when the package is a dependency, so the external scanner never links. Hence the older pins. Bump only to a release whose manifest lists the scanner unconditionally.
- Speed, release build, synthetic 5000-line TypeScript file: parse 45ms, highlight query plus capture resolution 206ms. A small hunk is well under 1ms. Highlighting a 40k-line PR therefore costs seconds of CPU in total: it has to run off the main actor and only for files being looked at.
- Size: the spike binary with six grammars linked is 7.0MB; the current release `PRReviewApp` is 9.8MB. Expect the app to grow by roughly 10-15MB with all grammars (an estimate, to be measured). Query bundles total about 200KB.

## Design

### Parsing a diff, not a file

A diff only carries hunks. Per file and per side, build one text from the hunk lines: the old side from context and removed lines, the new side from context and added lines, hunks joined by a newline. Parse each side once, run the highlight query, and split every capture at line boundaries into per-line spans. Context lines take the new side's spans.

A hunk that starts inside a block comment or a multi-line string colors that part wrong until the next delimiter. Tree-sitter recovers from errors, so the rest of the hunk is still right, and it is still far better than one line at a time. When the head file is already fetched for expanding hidden lines, parsing it whole fixes this; that is a follow-up, not part of this plan.

### Types

- `SyntaxLanguage` (PRReviewKit): maps a path to a grammar pointer and the query bundles to concatenate. Replaces `LanguageDefs`. `languageID` stays an `Int?` so cache keys stay cheap.
- `TokenKind` grows `function`, `property` and `constant`. Capture names map by their first component (`keyword.import` is a keyword, `type.builtin` a type, `variable.member` a property, `boolean` and `constant.builtin` constants); `variable`, `operator` and `punctuation` stay plain, which keeps the diff calm.
- `SyntaxHighlighter.highlight(file:) -> FileSyntax`, where `FileSyntax` holds UTF-16 `NSRange` spans per diff line. `NSAttributedString` takes UTF-16 ranges directly, so the per-token `Array(content.indices)` conversion in `AppKitDiffTextBuilder.nsRange` goes away too.

### Threading and caching

- The store asks for a file's syntax when its rows are built and keeps the result keyed by path and head SHA, bounded like the current caches.
- The work runs on a background task. Until it lands the surface draws lines in their base colors, then it invalidates its `AppKitDiffTextCache` and redraws once.
- Files folded away in the list overview are not highlighted until unfolded.

### Shipping the queries

`scripts/build-app` copies only the executable. It must also copy every `*.bundle` from the SwiftPM bin path into `Contents/Resources` before signing, and the registry loads queries from `Bundle.main.resourceURL`, falling back to the bin directory for `swift run` and `swift test`. Check the installed `.app` from `~/Applications` after `make clean`, since a debug build otherwise still finds the bundles in `.build`.

## Phases

1. **Dependency and registry.** Add `swift-tree-sitter` and the grammars to `Package.swift`, write `SyntaxLanguage` and `SyntaxHighlighter` with tests that highlight real snippets per language (multi-line comment, PHP without `<?php`, TypeScript inheriting JavaScript, C through C++). Bundles copied by `scripts/build-app`.
2. **Surface.** `AppKitDiffTextBuilder` takes spans instead of calling `Highlighter.tokenize`; palette gains the three new kinds in light, dark and high contrast; background computation plus redraw in the store. Screenshot tests updated.
3. **Delete the old tokenizer.** `Highlighter`, `LanguageDefs`, `SyntaxTokenCache`, their tests, and the callers in `PRReviewBench`, `SyntheticDiffFixture` and the SwiftUI fallback views. `make bench` reports highlight time with the new engine; README's language list updated.

Kotlin, SQL, Elixir, Vue and HCL are follow-ups: each needs its own build check before it goes in.
