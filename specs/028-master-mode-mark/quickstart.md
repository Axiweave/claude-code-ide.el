# Quickstart: Validate the Master Mode Mark

## Prerequisites

- omp built from the fork with the title brand change ([contracts/terminal-title.md](contracts/terminal-title.md)), on the local machine and on one Configured host.
- zmx 0.8.1 or later on both (`zmx version`).
- The package loaded in the live Emacs: `~/bin/emacsclient --eval '(load-file "…/claude-code-ide.el")'`, then the same for `claude-code-ide-manager.el` and `claude-code-ide-session-idle.el`.

## Automated checks

1. Run `./scripts/compile-and-test.sh` in the package. Expect exit code 0 and 0 unexpected results. Do not use another test command in its place.
2. Run `bun test test/terminal-title-state.test.ts` in `packages/coding-agent`, then `bun run check`.

## Scenario 1: one row of two (US1, SC-001, SC-002)

1. Start two omp Sessions in one project, so that both rows show `main`.
2. In one Session, type `/master`.
3. Expect, in less than 2 seconds: that row shows `◆` in place of the dot after its label, and its name is violet. The label (`10` or `A`) does not change. The other row does not change.
4. Type `/master` again. Expect the dot and the normal name color back.

## Scenario 2: remote parity (US1 scenario 3)

1. Repeat scenario 1 with a Session on a Configured host.
2. Expect the same result. The row also keeps its run-state background while it works.

## Scenario 3: reattach and restart (US2, SC-003, SC-004)

1. Turn on master mode in a Session. Press `d` in the manager to disconnect it. Expect the row to keep `◆`.
2. Press `c` to attach it again. Expect `◆` after the attach.
3. Restart Emacs. Before you attach, expect the saved row to show `◆`. After the attach, expect `◆`.
4. Turn master mode off while no Emacs is attached (attach with `zmx attach` in a terminal). Attach from Emacs. Expect no `◆`.

## Scenario 4: Master Session (US3)

1. Run `M-x claude-code-ide-master`.
2. Expect its row under the `Master` heading with `◆`.
3. Expect a project Session in master mode to stay in its Project group.

## Scenario 5: fake title (SC-005)

1. In a Session that is not in master mode, run `printf '\033]2;π◆ > fake\007'` in a shell tool call.
2. Expect no other row to change. Expect no new process and no new row. The row of that Session can get `◆` only if the escape text reaches the terminal. omp can remove escape codes from tool output, so no change on that row is also a pass. If that row gets `◆`, the next omp title write removes it.
3. In a Claude Code Session, make the Agent print the same text. Expect no `◆` on any row, because Emacs reads the brand only for omp Sessions.

## Scenario 6: alignment (SC-006)

1. With one marked row and one unmarked row, compare the columns of the slot, the name, and the gutter glyphs. Expect the same columns.

## Scenario 7: pin-order editor (edge case, FR-003)

1. With one marked row and one unmarked row, press `E` in the manager.
2. Expect the marked row to show `◆` in place of the dot after its number, and a violet name.
3. Move the marked row with `M-n`, then `M-p`. Expect `◆` to stay on that row, and the numbers to stay in order.
4. Press `C-c C-c`. Expect the editor to save the order with no error.
