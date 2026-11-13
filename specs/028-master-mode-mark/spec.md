# Feature Specification: Master Mode Mark in the Session Manager

**Feature Branch**: `028-master-mode-mark`

**Created**: 2026-11-13

**Status**: Draft

**Input**: User description: "[Image: two manager rows, `10. main` and `A. main`] think a way to annotate a session is a master session? like different color? are you able to get which session is in master mode/master session?"

## Background

Two things in this package use the word "master":

- The **Master Session** (feature 025). The Intake starts it. Its zmx session carries the label `cci-role=master`. Emacs reads that label and shows the Session under a separate `Master` heading.
- **Master mode**. The user can turn it on and off in any Oh My Pi Session with `/master`. In master mode, the Session delegates work and does not wait for it. omp keeps this state inside the Session. Today omp does not tell Emacs about it. omp shows it only indirectly: each child that a Session in master mode spawns carries `cci-origin=master`.

Fact (2026-11-13, host `v12dev`): the two `v12-cloud` rows in the image are `cci-omp-v12-cloud-hYJCe4` and `cci-omp-v12-cloud-tDikCN`. Neither has a role or mode label. So Emacs cannot tell which of the two rows is in master mode. Both show the same name, `main`, in the same Project group.

This feature makes master mode visible in the Session manager. A row in master mode gets a mark and a color that the user can see at a glance. The Master Session gets the same mark.

## Clarifications

### Session 2026-11-13

- Q: Which form should the master mark take on a manager row? → A: A foreground color on the row name plus a one-character glyph before the name. The row background stays the state color.
- Q: Should a Session that a Session in master mode spawned (a worker) get its own mark? → A: No. Only Sessions in master mode and the Master Session get the mark.
- Q: After an Emacs restart, should a row that Emacs has not attached yet show the last known master mark? → A: Yes. Emacs saves the master-mode state with the row and shows the last known mark until Emacs attaches the Session.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - See which Session is in master mode (Priority: P1)

The user has several Sessions in one project, and some have the same name. The user turns on master mode in one Session. The manager row for that Session gets the master mark. The other rows do not change. When the user turns master mode off, the mark goes away.

**Why this priority**: This is the request. Without it, the user must open each Session to find the one that dispatches work.

**Independent Test**: Start two Sessions in one project. Turn on master mode in one of them. Confirm that only that row shows the mark. Turn master mode off. Confirm that the mark goes away.

**Acceptance Scenarios**:

1. **Given** two Sessions with the same name in one Project group, **When** the user turns on master mode in one of them, **Then** only that row shows the master mark.
2. **Given** a row with the master mark, **When** the user turns off master mode in that Session, **Then** the row shows no master mark.
3. **Given** a Session in master mode on a Configured remote host, **When** the user looks at the manager, **Then** the row shows the master mark the same as a local row.
4. **Given** a row with the master mark, **When** the Session is working, idle, done, waiting for input, or failed, **Then** the user can see both the state color and the master mark.

---

### User Story 2 - The mark survives a reattach (Priority: P2)

The user turns on master mode, then exits Emacs or disconnects the Session. Later the user attaches the Session again. The row shows the master mark again, because the Session is still in master mode.

**Why this priority**: A mark that is correct only until the next Emacs restart misleads the user. Master Sessions usually run for a long time.

**Independent Test**: Turn on master mode in a Session. Disconnect it in the manager. Attach it again. Confirm that the row shows the master mark. Repeat after an Emacs restart.

**Acceptance Scenarios**:

1. **Given** a Session in master mode, **When** Emacs attaches it after a restart or a disconnect, **Then** the row shows the master mark.
2. **Given** a Session that left master mode while no Emacs was attached, **When** Emacs attaches it, **Then** the row shows no master mark.

---

### User Story 3 - The Master Session shows the same mark (Priority: P3)

The Master Session that the Intake started is always a dispatcher. Its row shows the same master mark, in addition to its `Master` heading. The user learns one mark for "this Session dispatches work".

**Why this priority**: The `Master` heading already identifies the Master Session. The mark only makes the two kinds of dispatcher look the same.

**Independent Test**: Open the Master Session. Confirm that its row shows the master mark under the `Master` heading.

**Acceptance Scenarios**:

1. **Given** the Master Session runs, **When** the user looks at the manager, **Then** its row shows the master mark under the `Master` heading.
2. **Given** a project Session in master mode, **When** the user looks at the manager, **Then** the row stays in its Project group and does not move under the `Master` heading.

### Edge Cases

- A Session that is not Oh My Pi: it never shows the master mark.
- An Oh My Pi Session that runs without zmx: it shows the mark the same as a zmx Session when omp can report master mode to Emacs.
- An older omp that does not report master mode: the row shows no mark, and nothing fails.
- Terminal output that imitates the master-mode report, for example a printed file: it can change only the mark of the row of that same Session. It cannot change another row, start a process, or attach a Session.
- The user turns master mode on and off fast, several times: the row shows the last state.
- A disconnected row: it shows the last known state until Emacs attaches the Session again. The user cannot change the mode of a disconnected Session.
- A row inside the focused view or the pin-order editor: it shows the same mark as in the normal view.
- A child that a Session in master mode spawned: it does not get the master mark, because the child itself is not in master mode.

## Requirements *(mandatory)*

### Functional Requirements

#### Mark

- **FR-001**: The manager MUST show a master mark on the row of each Oh My Pi Session that is in master mode.
- **FR-002**: The manager MUST show the same master mark on the row of the Master Session.
- **FR-003**: The master mark MUST have two parts: a one-character glyph before the row name, and a foreground color on the row name. The mark MUST NOT change the row background, because the background shows the Session state. The glyph keeps the mark visible without color, for example in a terminal Emacs or for a user who cannot see the color.
- **FR-004**: The master mark MUST stay visible together with every state color (working, idle, done, needs input, failed) and together with the current-row highlight. It MUST NOT use red, because red is for rows that need the user.
- **FR-005**: The user MUST be able to change the color of the master mark through the normal face settings.
- **FR-006**: A row in master mode MUST stay in its Project group. Only the Master Session shows under the `Master` heading.
- **FR-007**: The master mark MUST NOT change the row order, the row labels, the row hotkeys, or the column alignment of the manager. A row label is the slot number or letter that selects the row (for example `10` or `A`). The one-cell separator after the label (`.`, or `-` for a row with no label) is not part of the label, and the glyph of the master mark can take its cell.
- **FR-008**: A Session that a Session in master mode or the Master Session spawned MUST NOT get the master mark or any other worker mark, unless that Session is in master mode itself.

#### State

- **FR-010**: omp MUST report to Emacs when a Session enters or leaves master mode.
- **FR-011**: omp MUST report the current master-mode state again when Emacs attaches the Session, so that a reattach shows the correct mark.
- **FR-012**: The report MUST reach Emacs the same way for local and remote Sessions. Emacs MUST NOT open a new connection to a remote host to learn the state.
- **FR-013**: Emacs MUST accept a master-mode report only from the Session that the report is about. A report MUST change only the mark of that Session's row.
- **FR-014**: A row of a Session that never sent a master-mode report MUST show no master mark.
- **FR-015**: Emacs MUST save the last known master-mode state with each saved row. A disconnected row, and a row that Emacs has not attached since a restart, MUST show that last known state until Emacs attaches the Session and gets a new report.

### Key Entities

- **Master mode**: An on/off state of one Oh My Pi Session. The user changes it with `/master`. In master mode the Session delegates work and does not wait for it.
- **Master Session**: The one Session that the Intake started as a Launch of the master kind (feature 025). It is always a dispatcher.
- **Master mark**: The glyph and the name color that the manager shows on the row of a Session in master mode and on the row of the Master Session.
- **Master-mode report**: The message from omp to Emacs that gives the current master-mode state of one Session.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: With two rows that have the same name, the user finds the row in master mode in less than 2 seconds, without opening a Session.
- **SC-002**: After the user enters or leaves master mode, the row changes in less than 2 seconds, for a local Session and for a Session on a Configured remote host.
- **SC-003**: In 10 reattaches of a Session in master mode, after Emacs restarts and after disconnects, the row shows the master mark 10 times.
- **SC-004**: In 10 reattaches of a Session not in master mode, the row shows the master mark 0 times.
- **SC-005**: Printed text that imitates a master-mode report changes the mark of 0 rows other than the row of the Session that printed it, and starts 0 processes.
- **SC-006**: With the master mark on, the row names, labels, and state marks stay in the same columns as in rows without the mark.

## Assumptions

- The mark goes only in the manager. A mark in the mode line or the terminal buffer is out of scope. A later feature can add it.
- The Master Session (feature 025) needs no omp change. Emacs already knows it from its `cci-role` label.
- omp and the package change together. The omp change is in the Axiweave omp fork.
- A Session that a Session in master mode spawned carries `cci-origin=master` already. This feature does not mark it, because the child is not a dispatcher.
- The default color is one that the manager does not use yet: not green (working), amber (idle), blue (done), or red (needs input or failed).
- Only Oh My Pi has master mode. Other Agents never show the mark, except the Master Session, which is always Oh My Pi.
