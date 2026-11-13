---

description: "Task list for the master mode mark in the Session manager"
---

# Tasks: Master Mode Mark in the Session Manager

**Input**: Design documents from `specs/028-master-mode-mark/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/, quickstart.md

**Tests**: Constitution principle II requires ERT tests for new package logic. Each test states an invariant and covers generated cases: every run state, every brand, every slot kind, and every gutter glyph. A test must not copy the implementation. Build the expected value from a different path, for example from the unmarked output.

**Paths**:
- `OMP/` means `~/agents/oh-my-pi/packages/coding-agent/`.
- The package paths are relative to this repository.

**Rules**: Work on the current branch of each repository. Do not commit. Do not touch the user's own files (`TODOs.org`, `lisp/init-ai.el`, `pkg-claude-code-ide.el`, `specs/025-master-session/contracts/emacs-master.md`). Never pipe `./scripts/compile-and-test.sh` into `head`, because that skips its `.elc` cleanup.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: The task can run in parallel. It touches other files and has no open dependency.
- **[Story]**: The user story (US1–US3) of the task.

---

## Phase 1: Setup

- [X] T001 In scripts/compile-and-test.sh, in the test call (`emacs -batch $LOAD_PATH -l ert -l claude-code-ide-tests.el -f ert-run-tests-batch-and-exit`, ~line 156), add `--eval '(setq native-comp-enable-subr-trampolines nil)'` before `-l ert`. Do not change anything else in the script. Reason: on this Mac, native-comp fails to link subr trampolines (`ld: library 'System' not found`), and each advised primitive then fails with `native-ice`. That is an environment fault, not a package fault (plan.md, Constitution Check II).
- [X] T002 Record the baselines before any feature change. Package: run `./scripts/compile-and-test.sh`. It must exit 0 with 1088 tests, 0 unexpected, 15 skipped, and leave no `*.elc` file. omp: run `bun test test/terminal-title-state.test.ts` and `bun run check` in OMP/. If a baseline fails, stop and report it. Depends on T001.
  - Result: package exit 0, 1088 tests, 0 unexpected, 15 skipped, no `*.elc`. omp 26/26 pass, `bun run check` pass.

---

## Phase 2: Foundational (blocks every story)

**Purpose**: omp writes the brand, and Emacs reads it. Contract: [contracts/terminal-title.md](contracts/terminal-title.md).

- [X] T003 [P] In OMP/src/utils/title-generator.ts:
  - Add the last parameter `master = false` to `buildTerminalTitleWithState`. When it is true, use the brand `π◆` in place of `DEFAULT_TERMINAL_TITLE` in all three return forms: disabled (`π◆: label`, or `π◆` with no label), with label (`π◆ SEP label`), and without label (`π◆ SEP`).
  - Add `master: boolean` (initial `false`) to `terminalTitleRuntime`, with a doc comment.
  - Pass `terminalTitleRuntime.master` from both callers: `emitTerminalTitle` (~968) and the Windows fallback in the title sink (~653).
  - Export `setTerminalTitleMaster(enabled: boolean): void`. It returns when the value is unchanged. Otherwise it stores the value and calls `emitTerminalTitle()` once.
  - Leave `buildNativeTerminalTitle` and the extension override unchanged (research D1, known limit).
- [X] T004 [P] In OMP/test/terminal-title-state.test.ts, add a `describe("master brand")` block. For every state in `idle`, `working`, `attention`, `done`, `failed`, for `enabled` true and false, for a label and no label, and for frames 0–3, check this invariant: `buildTerminalTitleWithState(..., true)` equals the unmarked title with its leading `π` replaced by `π◆`. Also check that the unmarked title never contains `◆`. Add a test that `setTerminalTitleMaster` writes one title for a change and no title for a repeat. Reuse the title sink spy of this file, if it has one.
  - Result: the `beforeEach` of the sink block also resets `setTerminalTitleMaster(false)`, because `interactive-mode-master.test.ts` leaves the module flag on when both files run in one process.
- [X] T005 In OMP/src/modes/interactive-mode.ts, call `setTerminalTitleMaster` at each change of `masterModeEnabled`: `true` after the restore from the session file (~4021), `true` in `#enterMasterMode` (~4081), `false` in `#exitMasterMode` (~4093), and `false` on the reset path (~7131). Import it from `../utils/title-generator`. Depends on T003.
  - Result: one call, `setTerminalTitleMaster(this.masterModeEnabled)`, inside `#updateMasterModeStatus`. All four paths set the flag and then call that method, so one call covers them (analysis item S1).
- [X] T006 [P] In claude-code-ide.el (research D2, data-model.md):
  - Add the slot `master-mode` after `master` in the `claude-code-ide-session` struct (~359). Its values are `on`, `off`, and nil. nil means "no report yet". Say this in the slot documentation.
  - Add `claude-code-ide--title-master-mode (title)`. It returns `on` for a string that starts with `π◆`, `off` for a string that starts with `π` without `◆`, and nil for every other value, nil included.
  - In `claude-code-ide--record-ghostel-title` (~831), after the title is stored, and only when `(eq (claude-code-ide-session-cli-type session) 'omp)`, read the brand. For `on` or `off`, set the slot. When the slot changes, call `claude-code-ide-manager-refresh-all`, then `claude-code-ide-manager--save-state`, so that the saved row gets the new value (FR-015). `--save-state` skips the disk write when the state did not change. For nil, change nothing.
  - Result: the change sets the `master-mode` field of each manager item of the Session, then saves, then refreshes. `refresh-all` rebuilds items only for an open sidebar, so the save alone wrote the old value when no sidebar was open (found by the T016 save-on-change test, research D2 updated).
- [X] T007 [P] In claude-code-ide-session-idle.el, change the regexp in `claude-code-ide-session-idle--title-agent-state` (~630) to `"\\`π◆? \\(.\\)\\(?: \\|\\'\\)"`. Update the docstring to name both brands.
- [X] T008 [P] In claude-code-ide-manager.el, change `claude-code-ide-manager--title-prefix-regexp` (~2770) so that it strips `π◆` as one glyph token, the same as `π`. Update its docstring.
- [X] T009 Add ERT tests in claude-code-ide-tests.el for T006–T008:
  - Brand table: for titles built from every separator (`>`, `!`, `✓`, `✗`, `:`, a braille frame) × with and without a label × both brands, `claude-code-ide--title-master-mode` gives `on` exactly for `π◆` and `off` exactly for `π`. `nil`, `""`, `"omp"`, `"Another title"`, and `"◆ π > x"` give nil.
  - Observer: in a buffer of an omp Session, with `claude-code-ide-manager-refresh-all` counted, the title sequence `π > a`, `π◆ > a`, `π◆ ⠋ a`, `Another title`, `π > a` leaves the slot `off`, `on`, `on`, `on`, `off`. The refresh count is 3 (nil→`off`, `off`→`on`, `on`→`off`). Use the pattern of the test at ~21424.
  - Other Agents: in a buffer of a Session whose `cli-type` is not `omp` (for example `claude`), the title `π◆ > a` leaves the slot nil and makes no refresh.
  - Only its own Session (FR-013): with two omp Sessions A and B, both with the slot `off`, the title `π◆ > a` in the buffer of A sets A to `on` and leaves B `off`.
  - Run state: for every separator, `claude-code-ide-session-idle--title-agent-state` gives the same state for `π◆ SEP x` as for `π SEP x`.
  - Title line: `claude-code-ide-manager--item-title` gives the same text for `π◆ > label` as for `π > label`.
  - Result: 8 tests pass. The title-line test skips the disabled `π: label` form, because the plain brand also keeps its `π:` text there. Mutants killed: regexp without `π◆` (2), no refresh, no slot write.

**Checkpoint**: An omp Session's `master-mode` slot follows its title. Other Agents never get a value. Run state and title line are unchanged for both brands.

---

## Phase 3: User Story 1 - See which Session is in master mode (Priority: P1) 🎯 MVP

**Goal**: The row of a Session in master mode shows `◆` in the separator cell after the row label, and a violet name. This applies in the sidebar and in the pin-order editor. Contract: [contracts/manager-row.md](contracts/manager-row.md).

**Independent Test**: quickstart.md scenarios 1, 2, 6, and 7.

- [X] T010 [US1] In claude-code-ide-manager.el:
  - Add the field `master-mode` after `master` in `claude-code-ide-manager-item` (~480).
  - In `claude-code-ide-manager--make-item` (~2014), set `:master-mode` from the Session slot per data-model.md: `on` gives t, `off` gives nil, and nil gives `(and existing (claude-code-ide-manager-item-master-mode existing))`. `existing` already includes the legacy match (~2034).
  - Add `(declare-function claude-code-ide-session-master-mode "claude-code-ide" (session))` beside the other Session accessors (~45).
- [X] T011 [US1] In claude-code-ide-manager.el:
  - Add `(defface claude-code-ide-manager-master-face '((t :foreground "#c792ea")) …)` in the group `claude-code-ide-manager`, next to the other faces (~446). The docstring says that it marks Sessions that dispatch work and that it sets only the foreground.
  - Add `claude-code-ide-manager--item-marked-p (item)`. In this task it returns the item's `master-mode`.
  - In `claude-code-ide-manager--insert-item` (~3170), for a marked item write the slot as `%2d◆`, `%2s◆`, or ` ◆ ` instead of `%2d.`, `%2s.`, or ` - `.
  - After the row face is applied (~3231), call `add-face-text-property` with `claude-code-ide-manager-master-face` on the `◆` cell and on the name. When the name starts with a `[host]` prefix, start after the prefix.
- [X] T012 [US1] In claude-code-ide-manager.el, show the mark in the pin-order editor (research D8, contracts/manager-row.md "Pin-order editor layout"):
  - Add `(defvar-local claude-code-ide-manager--pin-order-marked nil …)` beside the other pin-order buffer-local variables (~1380). It holds the session keys of marked rows.
  - In `claude-code-ide-manager--pin-order-capture` (~2804), set it to the session keys of the ITEMS for which `claude-code-ide-manager--item-marked-p` is non-nil.
  - In `claude-code-ide-manager--render-pin-order-editor` (~2839), for a row whose key is in that list, give the `.` of the inserted number the properties `display "◆"` and `face claude-code-ide-manager-master-face`. Give the name the same face. Do not change the inserted text.
  - In `claude-code-ide-manager--pin-order-renumber` (~2885), replace only the digits, not the `.`, so that the `.` keeps its properties. Keep the result text equal to `claude-code-ide-manager--pin-order-number`.
  - Do not change `claude-code-ide-manager--pin-order-row-key` or `claude-code-ide-manager--validate-pin-order-editor`.
- [X] T013 [US1] Add ERT tests in claude-code-ide-tests.el for T010–T011. Render rows with the existing manager-render helpers, for slots 1, 10, 11 (`A`), and nil, and for gutter markers none, `?`, bell, and pin:
  - Alignment (SC-006): for each case, the marked and the unmarked row have the same `current-column` at the name start and the same string width up to it. Only the separator cell differs, and it is `◆`.
  - Labels (FR-007): the slot number or letter, and its hotkey, are the same for the marked and the unmarked row.
  - Faces (FR-004): for each row face (current, attention, done, idle, working, none), the merged face at the name start has the foreground of `claude-code-ide-manager-master-face`. Its background is the background of that row face (`face-attribute` on each face in the `face` property list).
  - Host prefix: in a flat view with a remote row, the `[host]` text keeps `claude-code-ide-manager-host-face` and has no master foreground.
  - Unmarked rows have no `◆` and no master face.
- [X] T014 [US1] Add ERT tests in claude-code-ide-tests.el for T012. Use the existing pin-order editor tests as the pattern, in flat and grouped views, with one marked row and one unmarked row:
  - Text: `buffer-substring-no-properties` of the editor is the same as for the same rows with no mark.
  - Mark: the `.` of the marked row has `display "◆"`. The `.` of the unmarked row has no `display`.
  - Move: after `claude-code-ide-manager-pin-order-move-down` and `-move-up` (which renumber), each `.` with `display "◆"` still belongs to the marked row's session key, and the numbers are 1..N.
  - Validate: `claude-code-ide-manager--validate-pin-order-editor` returns the same session keys as for the same rows with no mark.
  - Result (T013–T014): 7 tests pass. Mutants killed: wider glyph, append face order, host prefix colored, renumber over the dot, display on the wrong cell.

**Checkpoint**: US1 works for live Sessions, in the sidebar and in the pin-order editor.

---

## Phase 4: User Story 2 - The mark survives a reattach (Priority: P2)

**Goal**: A saved or disconnected row keeps the last known state. Only a new report changes it.

**Independent Test**: quickstart.md scenario 3.

- [X] T015 [US2] In claude-code-ide-manager.el, write `:master-mode` in `claude-code-ide-manager--serialize-item` (~1611). Read it with `(and (plist-get data :master-mode) t)` in `claude-code-ide-manager--deserialize-item` (~1632). Do not change `claude-code-ide-manager--state-version`. A disconnected row and a row that Emacs has not attached since a restart are saved items with no live Session, so they show the read value with no other change.
- [X] T016 [US2] Add ERT tests in claude-code-ide-tests.el:
  - Round trip: for `master-mode` t and nil, deserialize after serialize gives the same value. A saved plist without the key gives nil (FR-014).
  - Disconnected row: a row with saved `master-mode` t and no live Session renders `◆`.
  - Reattach with no report (FR-015): a saved item with `master-mode` t, then a live Session for the same key with the slot nil. `claude-code-ide-manager--make-item` gives t. After the title `Another title`, the row still renders `◆`.
  - Reattach with a report: after the title `π > x`, the row renders `.`. After `π◆ > x`, it renders `◆` (scenario 3 step 4).
  - Save on change (FR-015): in a buffer of a live omp Session, record `(claude-code-ide-manager--serialize-state)` each time `claude-code-ide-manager--save-state` runs (for example with `:before` advice). After the title `π◆ > x`, the last record has `:master-mode t` for that row. After `π > x`, it has `:master-mode nil`. A repeat of the same title adds no record.
  - Result: 4 tests pass (round trip, missing key, restart and reattach for each saved mark × report, save on change). Mutants killed: no write, no read, no fallback, wrong `off`, no item update, wrong item value, no save.

**Checkpoint**: US1 and US2 work together.

---

## Phase 5: User Story 3 - The Master Session shows the same mark (Priority: P3)

**Goal**: The Master Session row shows `◆` under its `Master` heading. A project Session in master mode stays in its Project group.

**Independent Test**: quickstart.md scenario 4.

- [X] T017 [US3] In claude-code-ide-manager.el, make `claude-code-ide-manager--item-marked-p` return `(or (claude-code-ide-manager-item-master item) (claude-code-ide-manager-item-master-mode item))`. Do not change `claude-code-ide-manager--group-key`. Only `master` selects the `Master` heading (FR-006).
- [X] T018 [US3] Add ERT tests in claude-code-ide-tests.el: in the grouped view, a `master` item renders `◆` under the `Master` heading. A `master-mode` item with the same directory as another item renders `◆` inside its Project group and not under `Master`. A worker with `cci-origin=master` and `master-mode` nil renders no `◆` (FR-008).
  - Result: 1 test passes. The mutant without `master` in the predicate fails it.

**Checkpoint**: All stories work.

---

## Phase 6: Polish & Cross-Cutting Concerns

- [X] T019 [P] In docs/zmx.org, add one paragraph after the Master Session text. It names the `π◆` brand, the `◆` mark in the separator cell, the violet name, `claude-code-ide-manager-master-face`, the omp-only rule, and the limit for extension and native titles. In README.org, add one clause to the manager feature list.
- [X] T020 [P] In ~/agents/oh-my-pi/UPSTREAM_DIVERGENCES.md, add one line: the terminal title uses the brand `π◆` in master mode, for claude-code-ide.el.
- [X] T021 Run all gates. `./scripts/compile-and-test.sh` MUST exit 0 with 0 unexpected results. No other package gate counts (constitution principle II). Then run `bun test test/terminal-title-state.test.ts` and `bun run check` in OMP/. Then confirm that no `*.elc` file is left.
  - Result: package exit 0, 1106 tests, 1091 as expected, 0 unexpected, 15 skipped, no `*.elc`. omp 28/28 pass, `bun run check` exit 0.
- [X] T022 Validate live with quickstart.md scenarios 1–7. Load the changed Elisp files with `~/bin/emacsclient --eval '(load-file …)'`. Start omp from the fork build. Record the result of each scenario in this file under the task. For scenario 2, use `v12dev`, and confirm that the omp build there includes T003–T005.
  - Live load: load `claude-code-ide-manager.el` before `claude-code-ide.el`. The other order expands the new item `setf` before the struct exists. Records made before the load have the old shape, so copy them to the new shape.
  - Scenario 1: pass. Two local `main` rows (`C`, `D`, grouped view). `/master` gave `C◆ main` with the master face about 0.1 s after Enter. `D. main` did not change. `/master` again gave `C. main`.
  - Scenario 2: not run. The omp checkout on `v12dev` does not include T003–T005 (`setTerminalTitleMaster` not found). A remote launch also needs a launcher that exists there. The Emacs observer has no host check, and the unit tests cover it.
  - Scenario 3: pass. Disconnect kept `C◆ main [disconnected]`. The state file on disk had `:master-mode t`. A fresh batch Emacs read that file and rendered `1◆`. Reattach kept `◆`, with the current-row background. `/master` sent by `zmx send` while detached, then a reattach, gave `C. main`.
  - Scenario 4: not run live. No Master Session ran, and a new one needs an Intake launch. T018 covers it with a real grouped render.
  - Scenario 5: not run live. T009 "other Agents" covers the omp-only rule.
  - Scenario 6: pass. `C◆ main` and `D. main` have the same width and the same name column.
  - Scenario 7: pass. The editor showed `13◆ main` (display) with a violet name. Move down and up kept `◆` on that row, with numbers 13 and 14 in order. Validation read 17 rows with no error. Apply was not run, because it clears the pins of the real manager.

---

## Dependencies & Execution Order

```mermaid
flowchart LR
    T001 --> T002
    T002 --> T003 & T004 & T006 & T007 & T008
    T003 --> T005
    T006 & T007 & T008 --> T009
    T009 --> T010 --> T011 --> T012 --> T013 --> T014
    T014 --> T015 --> T016
    T014 --> T017 --> T018
    T005 & T016 & T018 --> T019 & T020 --> T021 --> T022
```

- Phase 1 fixes the gate first, so every later check uses the real gate.
- Phase 2 blocks all stories. The omp tasks (T003–T005) and the Emacs tasks (T006–T009) are independent of each other.
- US2 and US3 both need US1 (T011 adds the marked-row rendering and the predicate, and T010 adds the reattach rule). After US1, US2 and US3 can run in parallel.
- T010–T018 all edit claude-code-ide-manager.el or claude-code-ide-tests.el, so they run in order inside each story.

## Parallel Example

```text
After T002, in parallel:
  T003 OMP/src/utils/title-generator.ts
  T004 OMP/test/terminal-title-state.test.ts
  T006 claude-code-ide.el
  T007 claude-code-ide-session-idle.el
  T008 claude-code-ide-manager.el (title regexp only)

After T014, in parallel:
  US2 (T015–T016)   and   US3 (T017–T018)  # different functions; merge the test file edits in order

Polish, in parallel:
  T019 docs/zmx.org, README.org
  T020 ~/agents/oh-my-pi/UPSTREAM_DIVERGENCES.md
```

## Implementation Strategy

1. **MVP**: Phase 1, Phase 2, and US1 (T001–T014). This answers the request: the user can see which of two `main` rows is in master mode, for local and remote Sessions, in the sidebar and in the pin-order editor.
2. **Increment 2**: US2 (T015–T016). The mark survives a restart and a reattach with no report.
3. **Increment 3**: US3 (T017–T018). The Master Session gets the same mark.
4. **Finish**: T019–T022. Docs, gates, and live proof.

## Phase 7: Convergence

- [X] T023 Deploy the omp change (T003–T005) to the omp checkout on `v12dev`, then run quickstart scenario 2 there, and record the time from Enter to the row change per US1/AC3 and SC-002 (partial)
  - Result: `git apply` of the local diff on `v12dev` (same commit 2bd1639875, clean tree). Title tests there: 28 pass. Two remote omp Sessions in `/tmp/cci-028-live`. `/master` on: the title became `π◆ > cci-028-live`, and the row `C◆ main` got the master face about 0.24 s after Enter. `/master` off: the mark left about 0.22 s after Enter. The other row did not change. After the check, the diff was reverted on `v12dev` (0 dirty files).
- [X] T024 Run quickstart scenario 4 live: start the Master Session with `M-x claude-code-ide-master`, then confirm its row shows `◆` under `Master` and a project Session in master mode stays in its Project group per US3/AC1 and US3/AC2 (partial)
  - Result: `claude-code-ide-master` started `claude-dispatch-20261113-015323-1TX63g` through the Intake. Its row rendered as `1◆ dispatch` under the `Master` heading, with `claude-code-ide-manager-master-face` on the glyph. A throwaway omp Session in `/tmp/cci-028-proj` turned `/master` on: its row became `D◆ main` and stayed under the `cci-028-proj` heading. The throwaway Session and directory were removed. The Master Session stays running.
- [X] T025 Run quickstart scenario 5 live: print `\033]2;π◆ > fake\007` from a tool call in an omp Session that is not in master mode and in a Claude Code Session, then confirm no other row changes and no process or row starts per SC-005 (partial)
  - Result: omp `!printf '\033]2;π◆ > fake\007'` ran in remote Session D. omp kept the escape out of the terminal, and no row changed. A direct `zmx print` of the title into D marked only D (`on`), and the next real omp title write (`/master` twice) made it `off`. In a local Claude Code Session, the same `zmx print` set the title to `π◆ > fake` but left `master-mode` nil and marked no row. For all steps, the Session, row, and process counts did not change.
- [X] T026 Run quickstart scenario 7 step 4 in a manager scope whose pins you can lose (for example an `emacs -Q` instance with this package and two omp Sessions): apply the pin-order editor with `C-c C-c` on a marked row and confirm that it saves with no error per FR-007 (partial)
  - Result: an `emacs -Q` daemon with `user-emacs-directory` in `/tmp` and two local omp Sessions. After `/master` on Session 1, the editor showed the `◆` display on row 1 only. A move down took the mark to row 2. Apply returned with no error and the message "The manager saved the Session order and cleared all pins." The sidebar showed `2◆`. The saved row kept `:master-mode t` and the new order key.
