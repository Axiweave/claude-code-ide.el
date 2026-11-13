# Contract: Master-Mode Brand in the omp Terminal Title (omp → Emacs)

## Wire format

omp writes the title with OSC 2, as today. Only the brand changes.

| Run state | Not in master mode | In master mode |
|---|---|---|
| idle | `π > label` | `π◆ > label` |
| working | `π ⠋ label` (spinner frame, or `:`) | `π◆ ⠋ label` |
| attention | `π ! label` | `π◆ ! label` |
| done | `π ✓ label` | `π◆ ✓ label` |
| failed | `π ✗ label` | `π◆ ✗ label` |
| run state off | `π: label` | `π◆: label` |
| no label | `π >` | `π◆ >` |

- `◆` is U+25C6 BLACK DIAMOND.
- An extension title override and the native-rendering title (`omp`) carry no brand. They are no report.

## omp obligations

1. `buildTerminalTitleWithState` takes a `master` flag and writes `π◆` when it is true.
2. `setTerminalTitleMaster(enabled: boolean)` stores the flag in `terminalTitleRuntime` and writes the title once when the flag changes.
3. `interactive-mode.ts` calls `setTerminalTitleMaster` at each change of `masterModeEnabled`: restore from the session file, `#enterMasterMode`, `#exitMasterMode`, and the reset path.
4. omp adds no packet and no zmx label for this feature.

## Emacs obligations

1. `claude-code-ide--record-ghostel-title` applies the table in [data-model.md](../data-model.md) to the Session of the current buffer, only when that Session's `cli-type` is `omp`. It sets the slot to `on` or `off`, and leaves it unchanged for a title with no brand. Only when the slot changes, it refreshes the manager and saves the manager state.
2. `claude-code-ide-session-idle--title-agent-state` reads the run state from both brands: `\`π◆? \(.\)`.
3. `claude-code-ide-manager--title-prefix-regexp` strips `π◆` from the title line, the same as `π`.

## Replay

zmx 0.8.1 writes the stored title to each client that attaches (`serializeTerminalState`). So the first title after an attach is the current brand. omp needs no attach hook.
