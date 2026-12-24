import Foundation
import SwiftTreeSitter
import TreeSitterBash
import TreeSitterCPP
import TreeSitterCSS
import TreeSitterGo
import TreeSitterHTML
import TreeSitterJSON
import TreeSitterJava
import TreeSitterJavaScript
import TreeSitterMarkdown
import TreeSitterPHP
import TreeSitterPython
import TreeSitterRuby
import TreeSitterRust
import TreeSitterSwift
import TreeSitterTOML
import TreeSitterTSX
import TreeSitterTypeScript
import TreeSitterYAML

/// A grammar and the highlight queries that go with it, picked by file path.
public enum SyntaxLanguage: Int, CaseIterable, Sendable {
    case bash, c, cpp, css, go, html, java, javascript, json, markdown, php
    case python, ruby, rust, swift, toml, tsx, typescript, yaml

    public init?(path: String) {
        let name = (path as NSString).lastPathComponent.lowercased()
        let ext = (name as NSString).pathExtension
        let key = ext.isEmpty ? name : ext
        guard let language = Self.byExtension[key] else { return nil }
        self = language
    }

    private static let byExtension: [String: SyntaxLanguage] = {
        let table: [SyntaxLanguage: [String]] = [
            .bash: ["sh", "bash", "zsh", "bashrc", "zshrc", ".bashrc", ".zshrc", ".zprofile", ".profile"],
            .c: ["c", "h"],
            .cpp: ["cpp", "cc", "cxx", "hpp", "hh", "hxx", "m", "mm"],
            .css: ["css", "scss"],
            .go: ["go"],
            .html: ["html", "htm", "xml", "svg", "vue"],
            .java: ["java"],
            .javascript: ["js", "jsx", "mjs", "cjs"],
            .json: ["json", "jsonc"],
            .markdown: ["md", "markdown"],
            .php: ["php", "phtml"],
            .python: ["py", "pyi"],
            .ruby: ["rb", "rake", "gemspec", "gemfile"],
            .rust: ["rs"],
            .swift: ["swift"],
            .toml: ["toml"],
            .tsx: ["tsx"],
            .typescript: ["ts", "mts", "cts"],
            .yaml: ["yml", "yaml"],
        ]
        var map: [String: SyntaxLanguage] = [:]
        for (language, extensions) in table {
            for ext in extensions { map[ext] = language }
        }
        return map
    }()

    /// Diff hunks carry no `<?php` opening tag, so PHP uses the grammar that
    /// starts in code; C uses the C++ grammar since tree-sitter-c's manifest
    /// does not resolve under SwiftPM 6.
    var grammar: OpaquePointer {
        switch self {
        case .bash: return tree_sitter_bash()
        case .c, .cpp: return tree_sitter_cpp()
        case .css: return tree_sitter_css()
        case .go: return tree_sitter_go()
        case .html: return tree_sitter_html()
        case .java: return tree_sitter_java()
        case .javascript: return tree_sitter_javascript()
        case .json: return tree_sitter_json()
        case .markdown: return tree_sitter_markdown()
        case .php: return tree_sitter_php_only()
        case .python: return tree_sitter_python()
        case .ruby: return tree_sitter_ruby()
        case .rust: return tree_sitter_rust()
        case .swift: return tree_sitter_swift()
        case .toml: return tree_sitter_toml()
        case .tsx: return tree_sitter_tsx()
        case .typescript: return tree_sitter_typescript()
        case .yaml: return tree_sitter_yaml()
        }
    }

    /// Resource bundles whose `queries/highlights.scm` are joined, in order.
    /// Upstream TypeScript and C++ queries only add to JavaScript's and C's.
    var queryBundles: [String] {
        let javascript = "TreeSitterJavaScript_TreeSitterJavaScript"
        let c = "pr-review_PRReviewSyntax"
        switch self {
        case .bash: return ["TreeSitterBash_TreeSitterBash"]
        case .c: return [c]
        case .cpp: return [c, "TreeSitterCPP_TreeSitterCPP"]
        case .css: return ["TreeSitterCSS_TreeSitterCSS"]
        case .go: return ["TreeSitterGo_TreeSitterGo"]
        case .html: return ["TreeSitterHTML_TreeSitterHTML"]
        case .java: return ["TreeSitterJava_TreeSitterJava"]
        case .javascript: return [javascript]
        case .json: return ["TreeSitterJSON_TreeSitterJSON"]
        case .markdown: return ["TreeSitterMarkdown_TreeSitterMarkdown"]
        case .php: return ["TreeSitterPHP_TreeSitterPHP"]
        case .python: return ["TreeSitterPython_TreeSitterPython"]
        case .ruby: return ["TreeSitterRuby_TreeSitterRuby"]
        case .rust: return ["TreeSitterRust_TreeSitterRust"]
        case .swift: return ["TreeSitterSwift_TreeSitterSwift"]
        case .toml: return ["TreeSitterTOML_TreeSitterTOML"]
        case .tsx: return [javascript, "TreeSitterTypeScript_TreeSitterTSX"]
        case .typescript: return [javascript, "TreeSitterTypeScript_TreeSitterTypeScript"]
        case .yaml: return ["TreeSitterYAML_TreeSitterYAML"]
        }
    }
}

/// Finds the SwiftPM resource bundles at run time. The generated
/// `Bundle.module` accessors look in the app bundle's root, where a signed
/// `.app` cannot hold them, so `scripts/build-app` puts them in
/// `Contents/Resources` and this looks there first.
enum SyntaxResources {
    private final class Marker {}

    static let searchDirectories: [URL] = {
        var directories: [URL] = []
        if let resources = Bundle.main.resourceURL { directories.append(resources) }
        if let executable = Bundle.main.executableURL { directories.append(executable.deletingLastPathComponent()) }
        // `swift test`: next to the test bundle, in the build products directory.
        directories.append(Bundle(for: Marker.self).bundleURL.deletingLastPathComponent())
        return directories
    }()

    static func queryText(for language: SyntaxLanguage) -> String? {
        var parts: [String] = []
        for bundle in language.queryBundles {
            let relative = bundle == "pr-review_PRReviewSyntax"
                ? "\(bundle).bundle/Queries/c-highlights.scm"
                : "\(bundle).bundle/queries/highlights.scm"
            guard let text = searchDirectories.lazy
                .map({ $0.appendingPathComponent(relative) })
                .compactMap({ try? String(contentsOf: $0, encoding: .utf8) })
                .first
            else { return nil }
            parts.append(text)
        }
        return parts.joined(separator: "\n")
    }
}
