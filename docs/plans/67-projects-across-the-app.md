# Plan 67 — Projects: proper management, Spec Viewer first, ready for the rest of the app

The person, 2026-11-13:

- "I think we need improve notion of a project and its management through the app not only in this
  Spec Viewer; let's review the app project meaning and suggest its improvment".
- On the first draft: "project as a name works, but let's consider this way, we develop proper project
  management and only consider Spec Viewer artefacts but we make it that way that later we can
  introduce projects into other apps; location of the project json file can be in the
  verbinal-analysis but artefacts just linked to that project with their own location... we do not
  move assets we reference them... but we need to make good project management add/edit/delete, add
  files to, remove from the project (does not mean deletion, deletion artefacts should be explicit;...
  Projects as a tile on the landing page.... later but keep this in mind".

Status: the second draft, after the person's direction. D1–D6 were decided on 2026-11-13 (section 9);
phase 1 has started.

## 1. What the person decided

- **The name is "Project".**
- **Scope now: Spec Viewer's artefacts only.** The model, the store and the page are made so other
  screens (FITS, Cube, Research, Remote Compute) join later without changing the file or its
  meaning.
- **`project.json` stays** in `Verbinal-Analysis/<folder>/` in storage, and in `Spec Projects/<folder>/`
  on this Mac.
- **Artefacts are referenced where they are.** Nothing is moved or copied into a project.
- **Management:**
  - create, edit and delete projects;
  - add files to a project, and remove them from it;
  - removing is never deleting;
  - deleting an artefact is explicit, and its own act.
- **Projects get a tile on the landing page later.** The page built now is the one that tile will show.

## 2. What is wrong now, in Spec Viewer's projects

Read from the code (`SpecViewerModel+Projects`, `SpecProjectStore`) and seen live on 2026-11-13.

1. **Membership is whatever the viewer has open.** `projectSnapshot` writes the sources from the
   viewer's open list.
   - Closing a spectrum takes it out of the project, silently.
   - There is no "add without showing", and no "remove" that says what it does.
2. **No editing.** The name is the folder's. There is no purpose or notes, and no rename.
3. **No deleting.** Only "Remove the Copy on This Mac" exists. A project in storage can be deleted only
   by hand, in Storage, folder and runs together, with nothing said.
4. **A run makes projects by itself.** With none open, it makes one named after the target, numbered
   when taken (plan 55 D18): `16293-2422_2`, today.
5. **Exports are not linked.** A table or figure exported while a project is open is not part of it.
6. **A moved or deleted file cannot be found again.** It shows "Not on this Mac", with no way to
   point the project at where the file is now.
7. **Nothing knows which projects use a file.** Deleting it elsewhere breaks them without a word.
8. **Two Macs:** a project deleted on one comes back at the other's next save of unsent edits.
9. **A newer file format would be written over** by an older Verbinal that cannot read it.
10. **Assistants:** six `*_spec_project` tools, but none to read a project, edit it, delete it, or
    remove from it.

## 3. The model

### 3.1 Two kinds of thing, kept apart

- **The project's own.** Its file, `project.json`, and what it makes: its analysis runs, in
  `runs/<id>/` beside it, with their records, inputs and products. Deleting the project deletes these,
  and only these, each named first.
- **What it refers to.** Spectra, images, photometry tables, exports: artefacts with their own
  location, in Research, the person's storage, or anywhere on this Mac. The project never moves,
  copies or deletes them. Marks stay with each file (`MarkStore`), as now.

### 3.2 The file, format 2 (VerbinalKit, so iOS and other screens read it)

```text
format: 2
id:        a UUID, never changes
title:     what the person calls it — editable
notes:     its purpose, in the person's words — editable
created, modified, revision
items:     the references (3.3), one shape for every app
apps:
  spec:    Spec Viewer's own: the view (units, z, line lists, the one selected) and its runs table
  …        a later app's section; one this Verbinal does not know is kept as it is
```

**Older and newer files:**
- An older file (format 1: `sources`, `view`, `runs` at the top) is read, and written as format 2
  at its next save. Spec Viewer is not released yet, so only development builds wrote format 1.
- A file of a newer format than this Verbinal knows is shown **read-only, never written over**
  (problem 9).
- Sections and keys this Verbinal does not know are written back as they were.

### 3.3 An item: one reference, with what is needed to find it again

- `id`, `app` ("spec"), `kind` (spectrum, image, photometry, export; later, a run's product
  opened as a source, plan 66 piece 0), `name`.
- `identity`: the one every device shares when there is one (`caom:<record>/<file>`, `vos:<path>`),
  else this Mac's path.
- **Where it was found:** a Research record, a storage path, and per Mac (by the store's device id)
  a path on that Mac. That way, "Locate…" on one Mac does not break another.
- `size`, and its SHA-256 when known: runs work it out already. They find a moved file again, and say
  when a file changed.
- `addedAt`, `addedBy`: the person, or an assistant, shown with the robot (feedback "assistant is the
  author").
- **The app's own details:** for "spec", the spectrum chosen of a file's several, and the facts said
  of it with who said each (as now).

### 3.4 An item's state, when the project opens

Each is looked for where it was:
- **here** (opens);
- **in storage only** (Get It, through Research's or Storage's own download);
- **in Research, not on this Mac**;
- **missing** (Locate…: choose the file; a file of the same checksum or size is offered first);
- **changed** (its checksum differs: said; a run on it is not reused, as now).

### 3.5 Which projects use a file

The store keeps an index, identity → projects, from the project files it has read; it is refreshed
with the list. It serves:
1. before deleting a file: "also in Betelgeuse 2012";
2. a run with no project open: the project that holds this spectrum (D3);
3. later, Research's line: "In projects: …".

## 4. What the person can do (Spec Viewer now; the tile later shows the same page)

### Projects

- **New Project…:**
  - a title, with the open spectrum's target offered;
  - notes;
  - where: storage first, as now;
  - "Start with the spectra open": on when any are.
- **Open Project…:** each project's title, its place (cloud or laptop), how many items, when it last
  changed; a search field; the last opened first.
- **Project Info…:** the project page (section 5). Title and notes are edited there.
- **Close Project.**
- **Copy to CANFAR Storage… / Remove the Copy on This Mac…:** as now.
- **Delete Project…** (two steps; for assistants, of the destructive kind):
  - **What goes:** its file and its runs, with their products and sizes, in storage and on this Mac.
  - **What stays:** the files it refers to, the exports linked to it, every mark.
  - The button names what goes: "Delete Project and 7 Runs".
  - Not offline: deleting asks storage, never queues.

### Items

- **Add.**
  - Opening a file in Spec Viewer while a project is open adds it. The bar says "Added to
    16293-2422", with Undo.
  - Add Files… on the page: from this Mac, Storage, Research.
- **Remove from Project** (D2: named so, never a bare ×).
  - On a source's menu, in the sources list, and on the page.
  - Never deletes the file. Undo.
- **Delete…** (D2: its own action, never next to Remove without its words):
  - **First:** which other projects use it.
  - **Then:** through the file's owner's own flow:
    - Research's, with its rules: never the last copy without asking;
    - Storage's, which asks;
    - a file only on this Mac goes to the Trash, after asking.
  - It leaves this project too.
- **Locate…:** for a missing item.
- **Show in Finder / in Storage / in Research.**

### Runs (the project's own)

- **Delete Run…** is explicit, as now.
- **A run's product opened as a source** (plan 66 piece 0) is an item that points into the run's
  folder. Deleting the run says so.

### Exports

- An export made while a project is open is linked as an item, where it was saved: the download
  folder, and `Verbinal-Results/spectra` or `figures` when sent.
- Remove from Project and Delete File… work as for any item.

### Analyses need an open project (replaces plan 55 D18; D3 as decided)

- **The person:** Run is enabled only while a project is open. Without one, the form says so and
  offers:
  - New Project…, its title offered from the target;
  - Open Project…, the projects that hold this spectrum first.
- **An assistant:** with no project open, the analysis tools refuse. The refusal names those projects,
  and `create_project` / `open_project`.
- No project is ever made by a run.

## 4b. Spec Viewer is project-first: the layout (the person, 2026-11-13)

"when we create/open a project we should open the main Spec View layout but empty and in the source add
ability to open a source, add /remove to the project".

- **Making or opening a project opens the main layout:** the sources list, the plot and the side pane.
  A new project's is empty, not the full-window start screen shown today.
- **The sources list is the project.** Its header holds the project's title, its place (cloud or
  laptop) and its menu. Under it, **Add Source ▾**:
  - From This Mac…
  - From Research…
  - From Storage…

  A file dropped on the list is added too.
- **A source's menu:**
  - Show;
  - **Remove from Project** (the reference only, with Undo);
  - **Delete…** (the file, through its owner's flow, saying which projects use it; D2);
  - Show in Finder / Research / Storage.
- **A member not on this Mac stays in the list,** marked by its state (3.4): "Not on this Mac" with
  Get It, or "Missing" with Locate….
- **The side pane gets a third tab, Project,** beside Source and Analyses. It shows the title and
  notes, editable; where the project is kept; its items; its runs; Delete Project…. It is the project
  page of section 5. The landing tile later shows the same view.

```text
┌ Sources ─────────────────┐┌ Plot ───────────────────────────┐┌ Source | Analyses | Project ┐
│ 📁 16293-2422  ☁    ⋯    ││                                  ││ Title   16293-2422 CO 2–1    │
│ ＋ Add Source ▾          ││   No source yet.                 ││ Notes   …                    │
│ ──────────────────────── ││   Add a spectrum, an image or a  ││ Kept in Verbinal-Analysis/   │
│ ▸ 16293-2422 · CO 2–1    ││   photometry table to it.        ││         16293-2422  ☁        │
│ ⚠ b.csv · Missing        ││   [Add Source ▾]                 ││ 2 sources · 3 runs           │
│     [Locate…]            ││                                  ││ [Delete Project…]            │
└──────────────────────────┘└──────────────────────────────────┘└──────────────────────────────┘
```

- **With no project,** the start screen offers:
  - **New Project…**;
  - **Open Project**: the recent ones first, each with its place;
  - **Open a Spectrum Without a Project**: a quick look; analyses need a project (D3).

  In the quick look, a source's menu has **Add to Project ▸** (a project, or New Project with
  This…).
- **Opening a project replaces what is shown.** Quick-look spectra are closed; their files stay where
  they are.

**Decided (the person, 2026-11-13):**

1. **A new project starts empty.** When it is made with spectra open, the person is asked to confirm
   adding them: "Add the 2 spectra open to “16293-2422”?" — Add / Start Empty. Nothing goes in
   unasked.
2. **The quick look without a project stays,** for viewing. Analyses need a project (D3).
3. **Adding while a project is open asks.** Research's or Search's "Open in Spec Viewer", or
   Storage's "Open", asks: "Add b.fits to “16293-2422”?" — Add / Cancel. Nothing goes in unasked.
   - An assistant's `open_spectrum` adds as its call says, and the bar says so: the person approved
     its session, and its calls are its own.

## 5. The project page (a Projects module; Spec Viewer's Project tab now, the tile's page later)

- **Header:**
  - title and notes, editable in place;
  - where it is kept (`Verbinal-Analysis/16293-2422`, cloud and/or laptop);
  - created and changed, and by whom.
- **Sections:** Spectra and images, Runs, Exports. Each row gives the name, the kind, where it is
  (the laptop and cloud badges Research uses), its state, who added it and when, and its actions
  (section 4).
- **Footer:** Copy to Storage…, Remove the Copy on This Mac…, Delete Project… (red).
- **Built as its own module,** `Verbinal/Projects/` (feedback "separate modules"):
  - the store, generalized from `SpecProjectStore`: places, revisions, merge, offline, the index;
  - the page;
  - the tools.

  Spec Viewer gives its section through a `ProjectSectionProvider`: its items, how to open one, its
  runs, how to delete its own. FITS, Cube and Research add providers later, and the tile hosts the
  same page.

## 6. Two Macs (plan 45, kept and finished)

- **Merged three ways,** field by field and item by item, against the base this Mac last read:
  - an item added on one Mac and not removed on the other is kept;
  - an item removed on one and untouched on the other is removed;
  - the title and notes merge like any field.
- **Deleted on another device:** when storage no longer has a project this Mac has, saving does not
  bring it back (problem 8). The person is asked: keep this Mac's copy as a new project, or let it go.

## 7. Assistants

- **Tools:**
  - `list_projects`, `get_project` (its items with their places and states, its runs);
  - `create_project`, `open_project`, `close_project`, `update_project` (title, notes);
  - `add_to_project` (by key, identity or path, without opening), `remove_from_project` (the
    reference only);
  - `delete_project` (destructive: it waits unless the person allows that kind);
  - `copy_project_to_storage`, `remove_project_from_mac`.
- **Every change carries who made it.**
- **The six `*_spec_project` tools are renamed** (D4).

## 8. Phases

1. **Format 2 and the store.** The kit's file, the Projects module's store; Spec Viewer moved onto
   it, with membership explicit (no longer the viewer's open list). Tests:
   - a format 1 file read;
   - a round trip keeping unknown sections;
   - a newer format left read-only;
   - item merge (added or removed on either side);
   - the deleted-elsewhere guard;
   - the index.
2. **Management in Spec Viewer:**
   - New, Open, Info, Delete;
   - Remove from Project with Undo;
   - Delete File… through the owners;
   - Locate…;
   - exports linked;
   - the run that asks (D3).

   Tests:
   - deleting a project never touches the files it refers to (temporary files);
   - removing keeps the file;
   - Delete File… asks, and names the other projects.
3. **The project page,** a sheet in Spec Viewer.
4. **Tools, the manual (chapter 17's Projects rewritten), French, the guide, parity.**

Each phase is its own commit, as before: tests first, shown failing with their piece undone; French;
the manual; seen on screen; tools at parity.

**Later:**
- the Projects tile on the landing page;
- other screens' sections: FITS tabs, the cube, Research observations, Remote Compute runs, batch
  jobs, workflows with their own progress;
- exporting a project as a bundle;
- sharing it (an ACL on its folder).

## 9. Decisions (the person, 2026-11-13)

- **D1 — The folder after a title change: it stays as made.** "keep". The page shows the folder.
- **D2 — Two explicit actions, "Remove from Project" and "Delete".** No × that could mean either. Each
  says what it does:
  - Remove from Project: the reference only, with Undo.
  - Delete: the file itself, through its owner's flow, after saying which projects use it.
- **D3 — Analyses need a project. Run is enabled only once a project is open,** made or opened by the
  person. "I think we need to enable Run button only after user create a Project".
  - **The form:** with no project open, Run is disabled and says "Create or open a project to keep
    this run in", with New Project… and Open Project… beside it.
  - **Assistants:** the analysis tools refuse with no project open. The refusal names the projects
    that hold the spectrum, and `create_project` / `open_project`.
  - Plan 55 D18, the run that makes a project by itself, is withdrawn.
- **D4 — Generic tool names:** `list_projects` … The six `*_spec_project` tools go. "agree".
- **D5 — Phases 1–2 come before plan 66's P2 and resampling.** "ok".
- **D6 — Unique titles, enforced.** "force uniquness, timestamp?"
  - **Titles:** unique among the person's projects, whatever the case. A taken title is refused when
    the project is made or renamed, and the sheet offers one with the date
    ("16293-2422 2026-11-13").
  - **Folders:** from the title when that name is free in both places, else the title and a
    timestamp (`16293-2422_20261113-175012`), never a number.
    - A number is unsafe: two Macs can both make `_2` at once, but not in the same second with the
      same title.
  - **Identity:** the project's `id` (a UUID) is what it is; the title and the folder only name it.

## Appendix — the rest of the app, for when other screens join

| Area | What it keeps | Where | Grouped by now |
|---|---|---|---|
| Research | records, files, notes, tags, cutouts | `.verbinal/research`; the download folder; `Verbinal-Results/research` | one list; tags |
| Search | saved and recent queries | `.verbinal/queries`, `.verbinal/recent-searches` | global |
| FITS / Cube | tabs (not kept), bookmarks | `.verbinal/bookmarks` | global |
| Marks | by file identity | `.verbinal/marks` | the file (stays so) |
| Remote Compute / Batch Jobs | runs, jobs | `.verbinal/exec`, `compute-history`, `jobs` | time |
| Workflows | checklists, progress in the workflow itself | `.verbinal/workflows` | global |
| Exports | figures, tables, bundles | the download folder; `Verbinal-Results/<area>`, `Verbinal-Exports` | area |

Each joins as a provider and an `apps.<id>` section, with its items referenced where they are.
Workflows' progress moves into the project that follows them. The manual's "Verbinal's folders"
(chapter 9) should name `Verbinal-Analysis` and `Verbinal-Results` now. That is a gap of its own, to
fix with phase 4.

## Status

- **D3, built and tested (2026-11-13), uncommitted:**
  - **The form:** with no project open, Run is disabled. It says "Create or open a project to keep
    this run in.", with a New Project… button. Open Project stays in the project menu over the
    sources.
  - **The tools:** `analysisRequest` refuses after "can it find anything" and before "can it run
    now". It names the projects that hold the source (`SpecProjectStore.entries(holding:)`, the
    first piece of the 3.5 index).
  - **Withdrawn with plan 55 D18:** `projectForRun`, `runProjectName`, `Ran.madeProject`,
    `storageAnswer`, the "Kept in the new project" lines and their strings, and their tests.
  - **The manual:** a bullet in English and French.
  - **Tests:** a new test, shown failing with the gate undone. The Inspector and tool tests that
    check later conditions now open a project first (`AnalysisInspectorTests.openProject`). Kit
    565; app suite green but for one guardrail, fixed.
- **Phase 1, format 2 and D6, built and tested (2026-11-13), uncommitted:**
  - **The file:**
    - written as format 2: `id`, `title`, `notes`, `items` (each `app`, `kind`, `identity`, …), and
      `apps.spec` holding the view and runs;
    - a format 1 file is read as it was, with an id derived from its name and date, the same on
      every Mac;
    - what a newer Verbinal wrote is kept: the file's keys, other apps' items and sections, an item's
      new keys, Spec Viewer's section's new keys;
    - a newer format is refused on reading. A save never writes over storage's copy of a newer
      format, and says why ("saved by a newer Verbinal"), not that storage is unreachable.
  - **The merge:** items of every app, and runs, merge one by one by id.
  - **The viewer:** its snapshot keeps the project's id, title, notes and kept sections. Before, each
    save rebuilt the project.
  - **D6:**
    - **Titles:** one project's, the same as storage writes it in any case. A taken one is refused
      with one offered: "Name it “m57 2026-11-13”?".
    - **Folders:** a folder taken some other way gets a UTC timestamp, `M31_20261113-175012`. A
      sabotage check showed that without it the other project was written over.
    - **Kept as typed:** "NGC 6720 North", in folder `NGC_6720_North`. The bar shows the title, with
      where it is kept as help.
  - **Tests:** 5 new, each shown failing with its piece undone. Two tests that expected the title to
    become the folder's name were changed to the new rule (plan 67, D1/D6).
- **Seen live on the person's rebuild (2026-11-13 19:25):**
  - **No project open:** "No project" in the bar; Run disabled; "Create or open a project to keep
    this run in." under it, with New Project…. It is asked before the band.
  - **A title like an existing one** ("betelgeuse 090" against `Betelgeuse_090`) is refused, with
    one offered, and nothing is written.
  - **Found there and fixed** (tests updated to the rule):
    - The offered date was UTC: tomorrow's at 19:25 MST. It is now the person's own date; a
      folder's time stays UTC.
    - `create_spec_project` gave the folder's form as the title. It now passes the title as typed;
      the store makes the folder.
  - **Also seen:** `open_spectrum` added the JCMT spectrum to the open project "Betelgeuse_090",
    unasked. It was taken out at once. The confirmation (4b, decision 3) is phase 2.
  - **To look at:** once, `open_spec_project` answered "storage cannot be reached" while its own
    request was answered, and the next listing was right. Perhaps a listing cancelled by close and
    open counted as unreachable (`try?`). Not reproduced yet.
- **Next:**
  - Phase 2's layout (4b): the main layout on New and Open; Add Source ▾; Remove from Project and
    Delete… (D2); the confirmations (4b decisions 1 and 3); the Project tab.
  - The Open Project list showing titles.
