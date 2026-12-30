# ClaudeNotch for Windows: changelog

Windows releases are tagged `windows-v<version>` on the
[releases page](https://github.com/rawsun007/claude-notch/releases). The
version line is shared with the Linux edition; the Mac app has its own.

## 0.47.2: Open IDE brings your window back

### Fixed

- **Open IDE brings back a minimized window.** The button, on the
  notice and done cards, only asked Windows to switch, so a minimized window
  stayed in the taskbar. It is now restored first, then brought to the front.
- **A closed window has a fallback.** If the window you were in is gone, the
  button takes you to the last other window you used.
- **The card stays when Windows refuses to switch.** It used to go away as
  if it had worked. The button now says "Focus failed", and its tooltip tells
  you to open the window from the taskbar.

Reported in [#14](https://github.com/rawsun007/claude-notch/issues/14), fixed
by [Divyanshudevtalla](https://github.com/Divyanshudevtalla) in
[#15](https://github.com/rawsun007/claude-notch/pull/15).

## 0.47.1: see what a delete would remove, and lighter cost reads

### Added

- **The red card for a recursive delete names the full path.** `rm -rf build`
  does not say which build, so ClaudeNotch works it out from the session's
  folder and any `cd` earlier in the command. Where only the shell can know,
  such as a variable, the card shows the text as written.
- **Settings says when hooks are switched off in Claude Code.** The
  `disableAllHooks` setting stops every card without an error. Reinstall
  hooks turns them back on and leaves your other settings alone;
  `--status` reports it and `--enable-hooks` fixes it from a terminal.
- **What came with a prompt.** A session's row shows how many images and
  documents its current prompt carried. Needs Claude Code 2.1.348 or later.
  Only the counts are kept.

### Changed

- **Built-in MCP tools that run commands, write or delete get the red card.**
  Clicks, keystrokes and reads work as before.
- **A session's model and context window show from the first tool call**, even
  without the status line. Needs Claude Code 2.1.345 or later.

### Fixed

- **Cost reads only the new lines of a transcript.** With a daily spending
  cap on, ClaudeNotch read every recent transcript again once a minute. It
  now remembers its place in each one.
- **Long sessions are counted in full.** Only the last 64 MB of a transcript
  was read, so the cost of a very long session came out too low.
- **The finished card no longer shows the previous turn's reply** when a turn
  ended without any text.

## 0.45.7: the notch stays off your browser tabs

### Fixed

- **Tabs under the notch can be clicked.** With a browser maximized, the
  notch sat on the tab strip and hid the middle tabs, and reaching for
  one opened the card over them. While a window is under it, the notch
  now shrinks to a thin line that clicks pass straight through.
- **Passing over the notch no longer opens it over a window.** Rest the
  pointer against the top edge of the screen for a moment to open it.
  Clicking or dragging a tab never does. Over the desktop it opens on
  hover as before.

Both are switches on the Notch page of Settings, on by default.

## 0.45.6: every auto-approved command shows

### Fixed

- **Commands allowed by an Always Allow rule show in the notch.** With
  Auto-Approve on, a rule such as "Always allow Bash" answered every
  command silently, so none of them showed. They now get the same
  Auto-allowed card. With Auto-Approve off, rule matches stay silent.
- **"Claude is waiting for your input" clears on your next prompt** in
  that session, like the done card, so it no longer hides the command
  cards behind it.

## 0.45.5: see what auto mode blocks

### Added

- **An Auto-denied card.** When Claude Code's auto mode blocks a command,
  the notch says so: an orange card with the command and the reason it
  was blocked, for eight seconds, with the deny sound. Before, a session
  that kept being blocked looked like a session thinking. Restart Claude
  Code sessions that were already open so they pick up the new hook.

## 0.45.4: a paw for Pet Mode

### Fixed

- **The Pet page in Settings shows a paw print.** It showed a slice of
  pizza: Windows' icon font has no paw, and the symbol it used is its
  pizza. The paw is now drawn by the app, as on the Mac.

## 0.45.3: every command shows in the notch

### Fixed

- **Auto-allowed commands show again after a finished turn.** The "Claude
  is done" card stayed up into the next turn and hid every "Auto-allowed"
  card behind it, so a whole turn of commands ran with only the old card
  on screen. Sending that session a new prompt now clears its done card.

## 0.45.2: the Mac's sounds, built in

### Changed

- **The Mac's sounds come with the app.** Funk, Glass, Pop, Tink,
  Submarine and the rest are in the installer, so every install sounds like
  the Mac from the first card, with nothing to download. The download, its
  switch in the first-run window and its button in Settings are gone.

## 0.45.1: a first-run window, the macOS sounds, no Windows toasts

### Added

- **A first-run window**: Connect Claude Code, Launch at login,
  Auto-approve everything, Destructive commands too, and Use the macOS
  sounds, each with a switch that starts on, then Start using ClaudeNotch.
  It shows once; every switch is in Settings later.
- **The real macOS sounds**: the first-run window, or Settings > Sounds >
  Download, fetches Apple's own Funk, Glass, Pop, Tink and the rest onto
  your PC, and the notch plays those instead of its own.

### Changed

- **No Windows toasts unless you turn them on.** The start-up tip, the
  update notice and error messages show as cards in the notch instead.

## 0.45.0: the first Windows release

ClaudeNotch puts the Mac app's notch at the top centre of your Windows
screen: Claude Code's permission prompts, questions and status, without
switching back to the terminal.

### Approve and answer from the notch

- **Permission cards** for every tool call, with the command or the diff:
  Allow, Deny, Always Allow (this exact command, or every call of the
  tool), and Allow All when several are waiting. Enter allows, Esc denies.
- **Destructive commands** (`Remove-Item -Recurse`, `rd /s`, `iwr | iex`,
  `git push --force` and more, for PowerShell, cmd and Bash) get a red
  card and need Windows Hello or a press-and-hold to allow.
- **Deny with a reason**: tell Claude what to do instead.
- **Questions** (AskUserQuestion), several at once, with your own answer;
  put one away and it waits in a small tab beside the notch.
- **Auto-Approve**, with a scope, a choice for destructive commands, and
  "for 15 minutes / 30 minutes / an hour".
- **"Allowed 3 times"** next to Always Allow for commands you keep approving.
- **Too late to answer here**: a card Claude Code stopped waiting for says
  so instead of vanishing.
- **Ask before switching to a pricier model** (opt in).

### See what Claude is doing

- The open notch: model, effort, branch, context and cost meter, the
  running command with its clock, the task list's progress, permission mode
  and edited files; every session when you run several.
- **Claude's last reply** in full, with headings, lists and code, and Copy.
- **History drawer** (Ctrl+Alt+H): past sessions with Resume, spend per
  project, and every card you answered, with search and filters.
- **Plan limits** at 80 % and 95 %, budgets with a hard stop, and cards when
  a session finishes, fails, changes model, or shares a folder with another.

### Talk to Claude

- **Send to Claude** (Ctrl+Alt+N): type a message into the terminal you
  were in, or start Claude in a project with it.
- **Reply** to a finished session from its card.
- **Drop a folder or file on the notch** to start Claude there.
- Start Claude in Folder, Resume Last Session and Copy Today's Standup in
  the tray.

### A Windows app

- Per-user installer: no administrator rights, no UAC prompt.
- Start menu (ClaudeNotch and ClaudeNotch Settings), tray menu, a jump list,
  `claudenotch://` links, and launch at login.
- **Ctrl+Alt+,** opens Settings from anywhere; all shortcuts can be changed.
- Settings like the Mac's: usage and cost charts, history, sounds, skills,
  budgets, rules, privacy.
- Pet Mode, the Mac's sounds, hidden from screen capture by default,
  follows you to the display you use, checks for updates, keeps local crash
  reports.

### Requirements

- Windows 10 (1809 or later) or Windows 11, x64. Windows on Arm runs it
  under emulation.
- Claude Code (the CLI, or the VS Code extension).

### Known limits

- **The installer is not code-signed yet**, so Windows SmartScreen may warn
  when you open it. Signing is coming in a later release.
- Not yet on winget.
- English only. No Codex CLI support yet. No copy of the notch on other
  displays (it moves to the one you use instead).
