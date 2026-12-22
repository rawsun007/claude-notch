import Foundation

/// What a recursive `rm` would really delete, as full paths.
///
/// `rm -rf build` says nothing about WHICH build: that depends on the folder
/// the session is in, and on any `cd` earlier in the same line. The card used
/// to show only the project's name. This works the paths out the way the shell
/// would, and where it cannot (a variable, a folder the command picks as it
/// runs) it shows the text as written rather than a path that may be wrong.
///
/// Display only. Whether a command is dangerous is ToolPreviewParser's call.
/// The Python twin is linux/claudenotch/deletetargets.py; keep them in step.
enum DeleteTargets {

    // MARK: - Words

    /// One shell word, unquoted, with what the quoting said about it.
    struct Word: Equatable {
        var text = ""
        /// Holds a `$` or a backtick the shell would expand.
        var dynamic = false
        /// Starts with a `~` the shell would expand.
        var tilde = false
    }

    enum Token: Equatable { case word(Word), end, open, close }

    /// Split a command line into words and the points where commands end.
    /// Quotes and escapes are resolved, redirections and comments dropped.
    nonisolated static func tokens(_ command: String) -> [Token] {
        // A heredoc body is data, not commands.
        let source = Array(command.replacingOccurrences(
            of: #"<<-?\s*['"]?(\w+)['"]?[^\n]*\n[\s\S]*?\n\s*\1\b"#, with: "", options: .regularExpression))
        var out: [Token] = []
        var word = Word()
        var started = false
        var skipNext = false        // the word after a redirection is a file
        var i = 0

        func flush() {
            guard started else { return }
            if skipNext { skipNext = false } else { out.append(.word(word)) }
            word = Word(); started = false
        }

        while i < source.count {
            let c = source[i]
            switch c {
            case "'":
                started = true; i += 1
                while i < source.count, source[i] != "'" { word.text.append(source[i]); i += 1 }
            case "\"":
                started = true; i += 1
                while i < source.count, source[i] != "\"" {
                    if source[i] == "\\", i + 1 < source.count, "\"\\$`".contains(source[i + 1]) { i += 1 }
                    else if source[i] == "$" || source[i] == "`" { word.dynamic = true }
                    word.text.append(source[i]); i += 1
                }
            case "\\":
                if i + 1 < source.count {
                    i += 1
                    if source[i] != "\n" { started = true; word.text.append(source[i]) }
                }
            case " ", "\t":
                flush()
            case "\n", ";", "|", "&":
                flush(); skipNext = false; out.append(.end)
            case "(":
                flush(); out.append(.open)
            case ")":
                flush(); out.append(.close)
            case ">", "<":
                // `2>file`: the digits belong to the redirection.
                if started, word.text.allSatisfy(\.isNumber) { word = Word(); started = false }
                flush()
                while i + 1 < source.count, ">&|<".contains(source[i + 1]) { i += 1 }
                skipNext = true
            case "$" where i + 1 < source.count && source[i + 1] == "(", "`":
                // `$(…)` or backticks: one word, whatever is inside.
                started = true; word.dynamic = true; word.text.append(c)
                var depth = 0
                while i + 1 < source.count {
                    i += 1
                    word.text.append(source[i])
                    if c == "`" { if source[i] == "`" { break } else { continue } }
                    if source[i] == "(" { depth += 1 }
                    if source[i] == ")" { depth -= 1; if depth == 0 { break } }
                }
            case "#" where !started:
                while i + 1 < source.count, source[i + 1] != "\n" { i += 1 }
            default:
                if c == "~", !started { word.tilde = true }
                if c == "$" || c == "`" { word.dynamic = true }
                started = true; word.text.append(c)
            }
            i += 1
        }
        flush()
        return out
    }

    // MARK: - Paths

    private nonisolated static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "fish"]
    /// Words that may stand in front of the real command.
    private nonisolated static let prefixes: Set<String> =
        ["sudo", "env", "command", "exec", "nohup", "time", "then", "do", "else", "{", "!"]
    private nonisolated static let optionsWithValue: Set<String> = ["-u", "-g", "-p", "-h"]

    /// The targets of every recursive `rm` in a command, in order, without
    /// repeats. `~` stands for the home folder. A relative path in a folder the
    /// command picks as it runs comes back as "…/name".
    nonisolated static func paths(in command: String, cwd: String,
                                  home: String = NSHomeDirectory()) -> [String] {
        var found: [String] = []
        scan(command, base: cwd.isEmpty ? nil : cwd, home: home, depth: 0, into: &found)
        return found
    }

    private nonisolated static func scan(_ command: String, base start: String?, home: String,
                                         depth: Int, into found: inout [String]) {
        var base = start
        var outer: [String?] = []
        var words: [Word] = []

        func run() {
            defer { words = [] }
            guard let at = commandIndex(words) else { return }
            let name = (words[at].text as NSString).lastPathComponent
            let args = Array(words[(at + 1)...])
            if name == "cd" || name == "pushd" {
                let to = args.first { !$0.text.hasPrefix("-") || $0.text == "-" }
                if let to { base = to.text == "-" ? nil : absolute(to, base: base, home: home) }
                else { base = home }
            } else if name == "rm" {
                for path in targets(args, base: base, home: home) where !found.contains(path) { found.append(path) }
            } else if shells.contains(name), depth < 2,
                      let c = args.firstIndex(where: { $0.text.hasPrefix("-") && !$0.text.hasPrefix("--") && $0.text.hasSuffix("c") }),
                      c + 1 < args.count {
                scan(args[c + 1].text, base: base, home: home, depth: depth + 1, into: &found)
            }
        }

        for token in tokens(command) {
            switch token {
            case .word(let w): words.append(w)
            case .end: run()
            case .open: run(); outer.append(base)
            case .close: run(); if let b = outer.popLast() { base = b }
            }
        }
        run()
    }

    /// Where the real command starts, past `sudo -u me`, `FOO=1` and the like.
    private nonisolated static func commandIndex(_ words: [Word]) -> Int? {
        var i = 0
        var afterPrefix = false
        while i < words.count {
            let t = words[i].text
            if prefixes.contains(t) { afterPrefix = true; i += 1 }
            else if afterPrefix, t.hasPrefix("-") { i += optionsWithValue.contains(t) ? 2 : 1 }
            else if t.range(of: #"^[A-Za-z_]\w*="#, options: .regularExpression) != nil { i += 1 }
            else { return i }
        }
        return nil
    }

    private nonisolated static func targets(_ args: [Word], base: String?, home: String) -> [String] {
        var recursive = false
        var optionsEnded = false
        var operands: [Word] = []
        for a in args {
            if !optionsEnded, a.text == "--" { optionsEnded = true }
            else if !optionsEnded, a.text.hasPrefix("-"), a.text.count > 1 {
                if a.text == "--recursive" { recursive = true }
                else if !a.text.hasPrefix("--"), a.text.contains(where: { $0 == "r" || $0 == "R" }) { recursive = true }
            } else { operands.append(a) }
        }
        guard recursive else { return [] }
        return operands.compactMap { w in
            guard !w.text.isEmpty else { return nil }
            if let full = absolute(w, base: base, home: home) { return short(full, home: home) }
            return w.dynamic ? w.text : "…/" + w.text
        }
    }

    /// The word as an absolute path, or nil when only the shell could say.
    private nonisolated static func absolute(_ w: Word, base: String?, home: String) -> String? {
        var t = w.text
        var dynamic = w.dynamic
        for v in ["${HOME}", "$HOME"] where dynamic && (t == v || t.hasPrefix(v + "/")) {
            t = home + t.dropFirst(v.count)
            dynamic = t.contains("$") || t.contains("`")
        }
        if dynamic { return nil }
        if w.tilde {
            guard t == "~" || t.hasPrefix("~/") else { return nil }   // ~someone
            t = home + t.dropFirst()
        }
        if t.hasPrefix("/") { return normalized(t) }
        guard let base else { return nil }
        return normalized(base + "/" + t)
    }

    /// `.` and `..` resolved by name alone, no disk access.
    private nonisolated static func normalized(_ path: String) -> String {
        var parts: [Substring] = []
        for p in path.split(separator: "/") {
            if p == "." { continue }
            if p == ".." { _ = parts.popLast() } else { parts.append(p) }
        }
        return "/" + parts.joined(separator: "/")
    }

    // MARK: - Card lines

    nonisolated static let maxLines = 3

    /// "Deletes ~/app/build", at most three, then how many were left out.
    /// Redacted like everything else on a card.
    nonisolated static func lines(for tool: String, input: [String: Any], cwd: String,
                                  home: String = NSHomeDirectory()) -> [String] {
        guard tool == "Bash", let command = input["command"] as? String else { return [] }
        let all = paths(in: command, cwd: cwd, home: home)
        var out = all.prefix(maxLines).map { path -> String in
            switch path {
            case "/": return L("Deletes / (the whole disk)", comment: "Danger banner line: rm on the root folder")
            case "~": return L("Deletes ~ (your whole home folder)", comment: "Danger banner line: rm on the home folder")
            default: return String(format: L("Deletes %@", comment: "Danger banner line. %@ is the full path a recursive rm would delete"),
                                   SecretRedactor.redact(path))
            }
        }
        if all.count > maxLines {
            out.append(String(format: L("and %d more", comment: "Danger banner line: further paths a recursive rm would delete"), all.count - maxLines))
        }
        return out
    }

    private nonisolated static func short(_ path: String, home: String) -> String {
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}
