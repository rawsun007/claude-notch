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
}
