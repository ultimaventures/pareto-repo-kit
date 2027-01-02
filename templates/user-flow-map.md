# User-flow map — <product name>

<!-- repo-kit: user-flow-map template — replace the examples
     below with this product's real journey, then delete this
     comment. Until you do, the gate report names this file as
     an unfilled template (advisory only; it never blocks a
     push). -->

The end-to-end journey a person actually walks: download,
install, OS prompts, first open, screens, questions,
branches, errors, timeouts, remediation, exit. Governed by
repo-kit's user-flow map standard (below); built and kept
current by hand or by an agent — no tool extracts a journey
from code, because half of it (installer, OS security
prompts, remediation) is not in the code at all.

**Decision count: happy path N ◆, worst path M ◆**
(count the ◆ decision nodes a person must answer on each
path; this header is required — it is the budget hook a
reviewer checks creep against).

## Where this file lives

- `docs/user-flow-map.md` for an end-user product (the map
  is part of what users and reviewers read).
- `dev-resources/user-flow-map.md` for an internal tool
  (beside the codebase map).

`repo-kit init` seeds this template into `dev-resources/`
only when it detects UI markers (Qt `.ui`/`.qml`, React/HTML
sources); move it to `docs/` if this is an end-user product.
The gate report checks whichever location exists.

## The standard

Node kinds — every node is exactly one of:

| Kind | Meaning |
|---|---|
| `entry` | Where the journey starts (download, install, first open). Entry nodes cover download → install → first-open, not just in-app. |
| `screen` | A place the person is, making no forced choice. |
| `question` | The product asks; the person must answer. Counts as a ◆ decision. |
| `branch` | The product decides (a condition the person did not pick). |
| `error` | Something failed and the person is told. |
| `timeout` | Waiting gave up (network, device, another person). |
| `remediation` | The concrete next step that recovers from an error/timeout. |
| `exit` | The journey ends (done, quit, uninstalled). |
| `notice` | A non-decision modal/banner. Creep hides here — map every one. |
| `external` | Outside the product's control: OS security prompt (Gatekeeper, SmartScreen), installer, store page. Explicitly marked, because code cannot prove these. |
| `restart-boundary` | The seam where the app/process must restart; state on each side is named. |

Rules:

1. **Decision-count header is required** (above): happy-path
   and worst-path counts, with ◆ marking each decision node
   in the diagrams and the node table. A change that adds a
   ◆ updates the header in the same commit.
2. **Evidence is a file + symbol/string anchor, never a line
   number** (line numbers rot): `src/wizard.cpp :: showWelcome`
   or `src/wizard.cpp :: "Choose your microphone"`. The
   freshness check greps the anchor in that file at the push
   tip. External nodes carry `external: <what>` instead —
   there is no file to grep, and the map says so.
3. **Every `error` (and `timeout`) node has a remediation
   edge or an explicit `GAP:` marker.** A `GAP:` requires an
   owner (`GAP: owner=<name>`, optionally `sprint=<id>` for
   scheduling) or an explicit won't-fix
   (`GAP: wont-fix — <reason>`). A bare GAP is an unowned
   finding.
4. **Split diagrams by journey phase, ~15 nodes each.** One
   Mermaid flowchart per phase (install, first run, main
   task, failure/recovery, …); phases connect through named
   entry/exit nodes.
5. **`question` and `error` nodes carry the exact headline
   and button copy** the person sees, in quotes in the node
   table. Paraphrase hides decision load; exact copy is
   reviewable.
6. **Manual-remedy flag:** when remediation tells the person
   to go do something by hand elsewhere (open Settings,
   edit a config file, restart manually), flag the node
   `manual-remedy` in the Flags column. It is a smell with a
   name, so it can be counted and burned down.
7. **No orphan screens:** every screen is reachable from an
   entry node, and every question lists its answers as edge
   labels in the diagram.
8. Map changes ride the PR that changes the flow. The gate
   report's freshness check is advisory only — it names stale
   anchors, unremediated errors, missing headers/diagrams,
   and unowned GAPs; it never blocks a push.

## Phase 1 — install and first open (example: replace me)

```mermaid
flowchart TD
  download[entry: download page] --> installer[external: OS installer]
  installer --> gatekeeper{external: OS security prompt}
  gatekeeper -->|open anyway ◆| firstOpen[entry: first open]
  gatekeeper -->|cancel| exitInstall[exit: not installed]
  firstOpen --> welcome{question ◆: welcome}
  welcome -->|Start| main[screen: main window]
  welcome -->|Quit| exitApp[exit: quit]
```

## Phase 2 — main task and failure (example: replace me)

```mermaid
flowchart TD
  main[screen: main window] --> working[screen: working]
  working --> failed[error: save failed]
  failed --> retry[remediation: retry button]
  retry --> working
  working --> done[exit: done]
```

## Node table

One row per node. Evidence is `path :: anchor` or
`external: <what>`. Question/error rows quote the exact
headline/button copy. Flags: `◆` decision, `manual-remedy`,
or `—`.

| ID | Kind | Label / exact copy | Evidence | Remediation / next | Flags |
|---|---|---|---|---|---|
| download | entry | Download page | external: product website | installer | — |
| gatekeeper | external | "App cannot be opened" / "Open Anyway" | external: macOS Gatekeeper | firstOpen | ◆ |
| welcome | question | "Welcome" / "Start" / "Quit" | src/main.cpp :: showWelcome | main | ◆ |
| failed | error | "Save failed" / "Retry" | src/save.cpp :: "Save failed" | retry | — |
| retry | remediation | Retry the save in place | src/save.cpp :: retrySave | working | — |
| legacy-import | error | "Import format not supported" / "OK" | src/import.cpp :: importLegacy | GAP: owner=unassigned sprint=next | — |
