# Data Model: Master Mode Mark

## Master-mode report (omp → Emacs)

The brand at the start of the omp terminal title. The brand is the master-mode report of the spec. See [contracts/terminal-title.md](contracts/terminal-title.md).

Emacs reads the brand only for a Session whose `cli-type` is `omp`.

| Title starts with | Meaning | Session slot |
|---|---|---|
| `π◆` | The Session is in master mode. | `on` |
| `π` without `◆` | The Session is not in master mode. | `off` |
| anything else | No report. | unchanged |

zmx stores the last title and replays it to each client that attaches.

## Session struct (`claude-code-ide.el`)

| Slot | Type | Set by | Notes |
|---|---|---|---|
| `master` (exists, feature 025) | boolean | the `cci-role=master` label at attach | The Master Session. |
| `master-mode` (new) | `on`, `off`, or nil | `claude-code-ide--record-ghostel-title` | nil means "no report yet". A new Session, and a Session that Emacs makes at a reattach, starts with nil. Only an omp title with a brand sets it. |

## Manager item (`claude-code-ide-manager.el`)

| Field | Type | Source | Saved as |
|---|---|---|---|
| `master` (exists) | boolean | Session `master` | `:master` |
| `master-mode` (new) | boolean | See the rule below | `:master-mode` |

`claude-code-ide-manager--make-item` sets `master-mode` from the Session slot:

| Session slot | Item field |
|---|---|
| `on` | t |
| `off` | nil |
| nil | the `master-mode` of the saved item for the row (`existing`), or nil when there is none |

- **Marked row**: `(or master master-mode)`.
- **Saved state**: Emacs writes `:master-mode` only through `claude-code-ide-manager--serialize-item`. `claude-code-ide-manager--deserialize-item` reads it with `(and (plist-get data :master-mode) t)`. `claude-code-ide-manager--state-version` stays 4, because the new key is additive and a missing key reads as nil (FR-014).
- **Pin-order editor**: `claude-code-ide-manager--pin-order-capture` records the session keys of marked items in a new buffer-local list. The editor reads only that list (research D8).

## State transitions of the item field `master-mode`

```mermaid
stateDiagram-v2
    [*] --> Off: new row, or saved row with no key
    Off --> On: omp title "π◆…"
    On --> Off: omp title "π…" without ◆
    On --> On: title with no brand, non-omp Session, disconnect, reattach, Emacs restart
    Off --> Off: title with no brand, non-omp Session, disconnect, reattach, Emacs restart
```

A reattach makes a new Session with the slot nil, so the item keeps its saved value. zmx then replays the stored title. If that title has a brand, it is an ordinary report and moves the row to the current state.

## Validation rules

- Only the title of a Session buffer changes that Session (FR-013). Emacs finds the Session with `claude-code-ide--session-for-buffer`.
- Only an omp Session reads the brand. A title in another Agent's buffer never changes the slot.
- Only a change of the slot refreshes the manager and saves the manager state. This stops a refresh on every spinner frame. The save makes sure that an Emacs restart reads the new value, also when no disconnect happened before the restart (FR-015).
- The mark does not change grouping. A row with `master-mode` stays in its Project group (FR-006). Only `master` selects the `Master` heading.
