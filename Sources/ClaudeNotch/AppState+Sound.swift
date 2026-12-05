import Foundation
import AppKit

// Alert sounds: the global mute, the per-tool categories, and the per-event
// overrides that let one noise be retuned or silenced without touching the rest.

extension AppState {
    func playSound(_ name: String) {
        guard !soundMuted else { return }
        guard name != SoundPreferences.silent, !name.isEmpty else { return }
        NSSound(named: NSSound.Name(name))?.play()
    }

    /// Play whatever this event is currently set to. Events with no default of
    /// their own (the permission and question prompts) fall through to the alert
    /// sound, or to the per-tool sound when that is on, which is what they did
    /// before they were listed separately.
    func play(_ event: SoundEvent, toolName: String? = nil) {
        // Only the events that borrow the alert sound care about which tool
        // asked; the rest resolve to a sound of their own.
        if event.defaultSound == nil, soundPrefs.perEvent[event.rawValue] == nil {
            playAlert(toolName: toolName)
            return
        }
        playSound(soundPrefs.sound(for: event, alertSound: alertSound))
    }

    func playAlert(toolName: String? = nil) {
        let name: String
        if perToolSounds, let t = toolName {
            name = soundForTool(t)
        } else {
            name = alertSound
        }
        playSound(name)
    }

    /// What this event plays right now. The settings picker shows this.
    func sound(for event: SoundEvent) -> String {
        soundPrefs.sound(for: event, alertSound: alertSound)
    }

    func setSound(_ event: SoundEvent, _ sound: String) {
        updateSoundPrefs { $0.set(event, sound) }
    }

    /// The user-set (or default) chime for a tool when "Per-tool sounds" is on.
    func soundForTool(_ tool: String) -> String {
        soundPrefs.sound(for: ToolSoundCategory.category(for: tool))
    }

    func setToolSound(_ category: ToolSoundCategory, _ sound: String) {
        updateSoundPrefs { $0.set(category, sound) }
    }

    /// The current sound for a category (override or default).
    func toolSound(_ category: ToolSoundCategory) -> String {
        soundPrefs.sound(for: category)
    }

    func setRingUntilAnswered(_ on: Bool) {
        ringUntilAnswered = on
        schedulePersist()
        updateRingTimer()
    }

    func setRingInterval(_ seconds: TimeInterval) {
        ringInterval = RingUntilAnswered.clamp(seconds)
        schedulePersist()
    }

    // MARK: - Ring until answered

    /// The cards that block Claude on you: permission cards (including the
    /// hold-to-confirm and Touch ID ones a dangerous command gets even under
    /// Auto-Approve) and questions. A question you minimized is left out, since
    /// putting it away is saying "not now". Notifications block nothing.
    private var ringCandidates: [(waiting: RingUntilAnswered.Waiting, sound: () -> Void)] {
        let perms = permissionQueue.filter { $0.kind == .toolUse }.map { req in
            (RingUntilAnswered.Waiting(id: req.id, receivedAt: req.receivedAt, expired: req.hasExpired),
             { [weak self] in self?.play(.permission, toolName: req.toolName) } as () -> Void)
        }
        let questions = questionQueue.filter { !collapsedQuestionIDs.contains($0.id) }.map { q in
            (RingUntilAnswered.Waiting(id: q.id, receivedAt: q.receivedAt, expired: q.hasExpired),
             { [weak self] in self?.play(.question) } as () -> Void)
        }
        return perms + questions
    }

    /// Start the tick when there is something to ring for, stop it when there
    /// is not. Called from recompute(), so every path that adds or resolves a
    /// card is covered, and from the setting itself.
    func updateRingTimer() {
        let live = ringUntilAnswered && !soundMuted
            && ringCandidates.contains { !$0.waiting.expired }
        if live, ringTimer == nil {
            ringTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.ringTick() }
            }
        } else if !live, ringTimer != nil {
            ringTimer?.invalidate()
            ringTimer = nil
            lastRingAt = nil
        }
    }

    private func ringTick() {
        let candidates = ringCandidates
        // Cards go stale on their own, with no event to recompute on, so the
        // tick also notices when nothing it could ring for is left.
        guard ringUntilAnswered, !soundMuted,
              candidates.contains(where: { !$0.waiting.expired }) else {
            updateRingTimer()
            return
        }
        let now = Date()
        guard let pick = RingUntilAnswered.due(candidates.map(\.waiting), now: now,
                                               lastRing: lastRingAt, interval: ringInterval),
              let ring = candidates.first(where: { $0.waiting == pick }) else { return }
        lastRingAt = now
        ring.sound()
    }

    func playChime() {
        play(.completed)
    }
}
