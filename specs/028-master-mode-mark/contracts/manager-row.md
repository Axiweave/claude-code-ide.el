# Contract: Master Mark on a Manager Row

## Sidebar layout

| Row | Unmarked | Marked |
|---|---|---|
| slot 1–10 | `▌? 10. main` | `▌? 10◆ main` |
| letter slot | `▌?  A. main` | `▌?  A◆ main` |
| no slot | `▌?  -  main` | `▌?  ◆  main` |

- The glyph `◆` takes the separator cell after the row label: the `.`, or the `-` of a row with no label. FR-007 defines the label as the slot number or letter, so the label and its hotkey do not change. Every other cell stays where it is (SC-006).
- The row is marked when the item's `master` or `master-mode` is non-nil.
- The focused view, the grouped view, and the flat view use `claude-code-ide-manager--insert-item`, so all of them show the mark there.

## Pin-order editor layout

The pin-order editor does not use `claude-code-ide-manager--insert-item`. It writes its own rows in `claude-code-ide-manager--render-pin-order-editor`, and its renumber, row-key, and validate functions read the row text with ` *[0-9]+\\.`.

| Row | Buffer text | Shown |
|---|---|---|
| unmarked | `    3. main` | `    3. main` |
| marked | `    3. main` | `    3◆ main` |

- The buffer text stays the same for a marked row. The `.` cell has the text property `display "◆"` and the face `claude-code-ide-manager-master-face`. The name has the same face.
- `claude-code-ide-manager--pin-order-capture` records the session keys of marked items in a new buffer-local list. The render function reads that list.
- `claude-code-ide-manager--pin-order-renumber` replaces only the digits, so the `.` keeps its `display` and `face` when a row moves. `transpose-regions` moves the properties with the row.
- Renumber, row-key, and validate accept a marked row the same as an unmarked row.

## Faces

- `claude-code-ide-manager-master-face`: `:foreground "#c792ea"` only, in the group `claude-code-ide-manager`. The user changes it with `customize-face` (FR-005).
- In the sidebar, the glyph and the row name get this face through `add-face-text-property` after the row face is set. The row background stays the state or current-row color (FR-004).
- A host prefix such as `[v12dev]` keeps `claude-code-ide-manager-host-face`. Only the text after it gets the master color.

## Unchanged

- Row order, row labels, and hotkeys (FR-007).
- Grouping: only `master` puts a row under the `Master` heading (FR-006).
- The help echo text.
