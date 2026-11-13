# Implementation Plan: Master Mode Mark in the Session Manager

**Branch**: `028-master-mode-mark` | **Date**: 2026-11-13 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/028-master-mode-mark/spec.md`

## Summary

omp reports master mode in the terminal title that it already writes. In master mode the brand is `π◆` instead of `π`. The title reaches Emacs for local and remote Sessions, and zmx replays it to each client that attaches, so a reattach gets the current state with no new channel (research D1).

Emacs reads the brand in the title observer that already runs for every Session, only for omp Sessions. It stores the result in a new Session slot `master-mode` (`on`, `off`, or nil for "no report yet"). It copies the slot to the manager item and saves it with the row. A Session with no report keeps the saved value of its row (D2, D6). A row is marked when the Session is the Master Session or is in master mode. The mark is the glyph `◆` in the separator cell after the row label, and a violet foreground on the name that merges with the state background (D4, D5). The pin-order editor shows the same mark through a `display` property, so its row text does not change (D8). The two existing title readers learn the new brand, so the run state and the title line stay correct (D3).

## Technical Context

**Language/Version**: Emacs Lisp for Emacs 28.1+ (package). TypeScript on Bun (omp `packages/coding-agent`).

**Primary Dependencies**: Ghostel (title callback `ghostel--set-title`, optional, as today). zmx 0.8.1 title replay. Nothing new.

**Storage**: One Session struct slot with three values, one boolean manager item field, one buffer-local list in the pin-order editor, and one additive key `:master-mode` in the saved manager state. `claude-code-ide-manager--state-version` stays 4.

**Testing**:

- Package: ERT through `./scripts/compile-and-test.sh`. Tests cover the brand parse table (including no-report titles and non-omp Sessions), the run-state parse with both brands, the title-line strip, the row layout for slot, letter, and no-slot rows with and without the mark, face merging with each row face, the pin-order editor with a marked row (render, renumber, move, validate), the save and load of `:master-mode`, a reattach with no report, and the refresh only on change.
- Gate on this Mac: the test step of `./scripts/compile-and-test.sh` fails with `native-ice` errors (`ld: library 'System' not found`) when native-comp builds subr trampolines. The full suite passes with `native-comp-enable-subr-trampolines` set to nil (1088 tests, 0 unexpected, 2026-11-13). Task T001 adds that setting to the test call of the script, so the real gate can pass.
- omp: `bun test` for `buildTerminalTitleWithState` over every run state × master flag, and for `setTerminalTitleMaster` writing once on change. Then `bun run check`.

**Target Platform**: macOS and Linux hosts for omp. Emacs on macOS.

**Project Type**: Changes in two repositories: the omp fork (title) and this package (read, store, show).

**Performance Goals**: SC-002: the row changes in less than 2 seconds. A title write reaches Emacs in one terminal round trip. The manager refreshes only when the value changes, not on each spinner frame.

**Constraints**:

- No new connection to a remote host (FR-012).
- No column moves (FR-007, SC-006).
- No red (FR-004).

**Scale/Scope**: Tens of rows in one manager. One extra comparison for each title write.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Principle | Status | Note |
|---|---|---|
| I. Shared core, thin adapters | Pass | The brand parse sits in the shared title observer. It reads an omp title format, the same as the existing run-state parse. No agent list or CLI path changes. |
| II. Batch-verifiable gate | Pass after T001 | Every new branch has an ERT test with no display. Tests call `claude-code-ide--record-ghostel-title` with a bound `ghostel-title` and render the manager into a buffer, as the existing manager tests do. Today the gate script fails on this Mac for a reason outside this feature (native-comp trampolines). T001 fixes the script, and T021 requires the script itself to exit 0. No substitute gate is accepted. |
| III. Optional dependencies | Pass | No new package. The title observer stays behind `with-eval-after-load 'ghostel`. |
| IV. Ghostel-only terminal | Pass | The report arrives through the Ghostel title callback. |
| V. Simplicity | Pass | No new channel, command, or option. One face, one slot, one field. No old code becomes dead. |
| VI. Local/remote parity | Pass | The title path is the same for local and remote Sessions. zmx replays the title on both. No required difference. |

Post-design re-check: Pass. The contracts add no dependency and no remote request. Principle II depends on T001.

## Project Structure

### Documentation (this feature)

```text
specs/028-master-mode-mark/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── terminal-title.md
│   └── manager-row.md
└── tasks.md             # /speckit.tasks
```

### Source Code

```text
claude-code-ide.el/                       # this repo
├── scripts/compile-and-test.sh           # test call sets native-comp-enable-subr-trampolines to nil (T001)
├── claude-code-ide.el                    # + struct slot master-mode; brand parse in claude-code-ide--record-ghostel-title
├── claude-code-ide-session-idle.el       # run-state regexp accepts π◆
├── claude-code-ide-manager.el            # + item field master-mode, save/load, master face, slot glyph, name color, pin-order editor mark; title strip accepts π◆
├── claude-code-ide-tests.el              # + parse, layout, face, save/load, refresh tests
└── docs/zmx.org                          # + one paragraph on the mark

~/agents/oh-my-pi/packages/coding-agent/  # omp fork
├── src/utils/title-generator.ts          # + master flag in buildTerminalTitleWithState, setTerminalTitleMaster
├── src/modes/interactive-mode.ts         # call setTerminalTitleMaster at the four master-mode changes
└── test/terminal-title-state.test.ts     # + brand × run-state table
```

**Structure Decision**: Change the existing files only. The omp change is in the Axiweave fork, and its upstream divergence list gets one line.

## Complexity Tracking

No violations.
