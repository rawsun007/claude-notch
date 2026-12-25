/// Lets one run per key happen at a time. Asking again while one is running
/// does not start a second: it makes the first go round once more, so the
/// latest request is still answered with what is true after it was made.
struct InFlightGate {
    private var running: [String: Bool] = [:]   // key: asked again meanwhile

    /// True when the caller should start the run.
    mutating func begin(_ key: String) -> Bool {
        if running[key] != nil { running[key] = true; return false }
        running[key] = false
        return true
    }

    /// True when the caller should go round again.
    mutating func finish(_ key: String) -> Bool {
        if running[key] == true { running[key] = false; return true }
        running[key] = nil
        return false
    }
}
