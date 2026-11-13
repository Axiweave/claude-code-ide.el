# Research: Master Mode Mark in the Session Manager

Facts below come from the files and commands named in each item. `[Inference]` marks a conclusion that no command showed directly.

## Facts

| Topic | Evidence | Result |
|---|---|---|
| Master mode state in omp | `packages/coding-agent/src/modes/interactive-mode.ts` sets `masterModeEnabled` in four places: restore from the session file (~4021), `#enterMasterMode` (~4081), `#exitMasterMode` (~4093), and reset (~7131). | omp knows the state at each change and after a restore. It reports the state to no outside reader. |
| Labels today | `zmx list` on `v12dev` (2026-11-13): the two `v12-cloud` main Sessions `cci-omp-v12-cloud-hYJCe4` and `cci-omp-v12-cloud-tDikCN` have no `cci-role`, `cci-origin`, or mode label. | Emacs has no data to mark either row. |
| omp title format | `src/utils/title-generator.ts` `buildTerminalTitleWithState`: `π SEP label`, where SEP is `>` idle, a spinner frame or `:` working, `!` attention. `setTerminalTitleIdeState` adds `✓` and `✗`. A disabled run state writes `π: label`. | The title already carries one state for Emacs. |
| Emacs reads the title | `claude-code-ide.el` `claude-code-ide--record-ghostel-title` runs after `ghostel--set-title` and stores the title on the Session. `claude-code-ide-session-idle.el` `claude-code-ide-session-idle--title-agent-state` reads `\`π \(.\)`. | The title reaches Emacs for local and remote Sessions with no extra connection. |
| zmx replays the title | `~/agents/zmx/src/util.zig:869-875` writes `ESC ] 2 ; <title> BEL` in `serializeTerminalState`. The test `serializeTerminalState replays the title` covers it. `zmx version` is `0.8.1` locally and `0.8.1-cci014-backpressure` on `v12dev`. | A client that attaches gets the current title. |
| Title strip for display | `claude-code-ide-manager.el` `claude-code-ide-manager--title-prefix-regexp` strips single status glyphs `[>*π✳✻⠀-⣿]` that a space follows. | A two-character brand `π◆` is not stripped today. |
| Row layout | `claude-code-ide-manager--insert-item`: one current-marker cell, a two-cell gutter (`claude-code-ide-manager--marker-gutter-width`), align to column 3, the slot as `%2d.` or `%2s.`, one space, then the name. The bell and pin glyphs are two cells wide. | The gutter has no free cell. A glyph inserted before the name moves the name of that row only. |
| Row face | `claude-code-ide-manager--row-face` sets the background for current, attention, done, idle, and working rows with `add-text-properties`. | A name color must merge with the row face, not replace it. |
| Saved rows | `claude-code-ide-manager--serialize-item` writes `:master`, and `--deserialize-item` reads it with `plist-get` (~1630, ~1669). | A new plist key needs no change of `claude-code-ide-manager--state-version`. A saved state without the key reads as nil. |

## Decisions

### D1. omp reports master mode in the terminal title

- **Decision**: In master mode omp writes the brand `π◆` instead of `π`: `π◆ > label`, `π◆ ⠋ label`, `π◆ ! label`, and `π◆: label` when the run state is off. omp rewrites the title at each of the four places that change `masterModeEnabled`.
- **Rationale**: The title already reaches Emacs for local and remote Sessions (FR-012). zmx replays it to each new client, so a reattach and an Emacs restart get the current state with no new omp code (FR-011). A title belongs to one terminal, so it can change only the row of that Session (FR-013).
- **Alternatives**:
  - A zmx label `cci-mode=master`. Emacs reads labels only when it lists zmx. Emacs never lists a remote host on refresh, so a remote change would not show until the next attach (fails FR-012 and SC-002).
  - A terminal packet, like the spawn announcement. zmx does not replay it, so a reattach shows nothing until the next change (fails FR-011). It also needs a new `ghostel-eval-cmds` entry.
  - The MCP `session_state_changed` notification. Only local Sessions with IDE integration have it (fails FR-012).
- **Known limit**: An extension title override and the native-rendering title (`omp`) carry no brand. Then Emacs gets no report and keeps the last known state (FR-015). The run state has the same limit today.

### D2. Emacs reads the brand in the title observer

- **Decision**: `claude-code-ide--record-ghostel-title` reads the brand only when the Session's `cli-type` is `omp`. A title that starts with `π◆` sets the Session's `master-mode` slot to `on`. A title that starts with `π` without `◆` sets it to `off`. Any other title is no report and changes nothing. A new Session starts with nil, which means "no report yet". When the value changes, Emacs sets the `master-mode` field of each manager item of that Session, saves the manager state, and then refreshes the manager. `claude-code-ide-manager-refresh-all` rebuilds items only for an open sidebar, and it does not save. Without the direct item update and the save, an Emacs restart would read the old value (FR-015). The rename command uses the same pattern.
- **Rationale**: This observer already runs for every Session title, with MCP or without it. The title only describes its own buffer, so no caller check is needed beyond `claude-code-ide--session-for-buffer`. The `omp` check keeps other Agents from the mark, as the edge case requires. Text that another Agent prints cannot mark its row. The Master Session is always omp, so the check does not hide it. Three values separate "not in master mode" from "no report yet" (D6).
- **Alternatives**: Read it in `claude-code-ide-session-idle--title-advice`. That advice skips local Sessions with MCP, so a local Session would never get the mark.

### D3. Existing title readers accept the new brand

- **Decision**: `claude-code-ide-session-idle--title-agent-state` matches `\`π◆? \(.\)`. `claude-code-ide-manager--title-prefix-regexp` strips `π◆` as one glyph token.
- **Rationale**: Without this change, a remote Session in master mode loses its run state, and the title line shows `π◆`.

### D4. The glyph replaces the dot after the slot

- **Decision**: A marked row shows `10◆ main` where an unmarked row shows `10. main`. A row with no slot shows ` ◆ ` instead of ` - `. The glyph is `◆` (U+25C6) with the face `claude-code-ide-manager-master-face`. The same face colors the row name.
- **Rationale**: The glyph sits right before the name, as the clarification asks. It uses the cell of the dot, so no column moves (SC-006). FR-007 defines the row label as the slot number or letter, so the label and its hotkey do not change. It is outside the gutter, so a bell or pin glyph does not hide it.
- **Alternatives**:
  - Insert `◆ ` before the name. The name of a marked row moves two columns (fails SC-006).
  - Use the second gutter cell. The bell and pin glyphs already fill both cells.
  - Widen the gutter for all rows. Every row loses one column of name width for a mark that few rows show.

### D5. The name color merges with the row face

- **Decision**: `claude-code-ide-manager-master-face` sets only `:foreground`, with the default `#c792ea` (violet). Emacs adds it to the name with `add-face-text-property` after the row face is set.
- **Rationale**: The merged face keeps the background of the row state (FR-004). Violet is not one of the state colors: green, amber, blue, or red. The user can change it with `customize-face` (FR-005).

### D6. The mark is a property of the row, and Emacs saves it

- **Decision**: The Session struct gets the slot `master-mode` (`on`, `off`, or nil, see D2). The manager item gets the boolean field `master-mode`. `claude-code-ide-manager--make-item` sets the field to t for `on` and nil for `off`. For nil it copies the field of the saved item for that row (`existing`, which already includes the legacy match). Emacs saves the field as `:master-mode` and reads it back. The mark shows when `master` or `master-mode` is non-nil.
- **Rationale**: This follows the pattern of the `master` field from feature 025. A disconnected row and a row that Emacs has not attached since a restart show the last known state (FR-015). A reattach makes a new Session with no report. If Emacs copied nil to the item, the saved mark would go away before the first report arrives. If the title never has a brand (D1 known limit), the mark would be lost for good. Only an `on` or `off` report changes the saved state, so FR-015 holds in both cases.
- **Alternatives**: Copy the saved value into the new Session slot at attach. That needs a second write path at each attach site. `make-item` already has the saved item.

### D7. Workers get no mark

- **Decision**: Emacs does not read `cci-origin` for the mark.
- **Rationale**: Clarification Q2. A worker gets the mark only when its own title has the brand.

### D8. The pin-order editor shows the mark without changing its row text

- **Decision**: The editor keeps its row text `%5d. name`. For a marked row, the `.` cell gets the text property `display "◆"` and the face `claude-code-ide-manager-master-face`, and the name gets the same face. `claude-code-ide-manager--pin-order-capture` records the session keys of marked items in a new buffer-local list. `claude-code-ide-manager--render-pin-order-editor` reads that list. `claude-code-ide-manager--pin-order-renumber` replaces only the digits, so the dot keeps its properties when a row moves.
- **Rationale**: The editor does not use `claude-code-ide-manager--insert-item` (manager.el:2839). Its renumber, row-key, and validate functions read the buffer text with ` *[0-9]+\\.`. A display property changes what the user sees, but not the text that these functions read. So the editor shows the same `3◆ main` as the sidebar (edge case, FR-003), and its parse rules do not change. `transpose-regions` moves text properties with the row.
- **Alternatives**:
  - Insert `◆` in the text. Renumber, row-key, and validate would refuse the row as malformed.
  - Color the name only. The mark would lose its glyph, so FR-003 would fail in the editor.
