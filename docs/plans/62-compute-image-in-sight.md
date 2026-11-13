# Plan 62 — The compute image in sight, and its runner

Branch `1_4_3`. Asked by the person on 2026-11-13: "we need to be sure what kind of image is running in
the compute, it should be visible", then "you change it".

## What happened

On 2026-11-13 at 01:05 an assistant's fit (plan 59, authorship check) started a compute session. Settings ▸ AI
Compute had named `images.canfar.net/astroai/openscience:latest` since at least 2026-11-12 03:43. Until
then the warm session ran `private-test/verbinal-execution:0.0.2`, and each run's answer said the session
differed from Settings. That session ended on 2026-11-12, about 19:19. The next run started a new session
on the image Settings named: openscience.

openscience has no Verbinal runner, the watcher that takes code from `~/.verbinal/exec/inbox`. Its log
showed openscience's own server starting on :4796. The runner's heartbeat, `~/.verbinal/exec/status.json`,
was still the last verbinal-execution session's (`heartbeat_at` 2026-11-12T19:19:13Z). So the request
waited in the inbox, and the run waited too, for its timeout plus five minutes. All that time the
Analyses chip said "CANFAR checking…" and the Remote Compute status said "Running · 4 cores · 8 GB".
Neither named the image. Nothing said no runner was there.

## What changed

- **`ComputeRunner`** (RemoteCompute/Models): whether Verbinal's runner answers on the live session,
  read from its heartbeat file.
  - `answering(version)`: a fresh heartbeat (within 120 s), written since the session started, `ready`,
    for this person.
  - `starting`: the session is pending, or has been up less than 3 minutes without answering.
  - `silent`: up 3 minutes or more, and no runner answers.
  - `unknown`: no live session, or the heartbeat could not be read.

  It also gives one sentence that names the image, as a person reads it (`openscience:latest`).
- **`ComputeSnapshot.runner`, `liveImage` and `runnerSaid`**: the snapshot reads the heartbeat with the
  session. The screen, the chip, Settings, Get Ready and `get_compute_state` all say the same thing.
- **Not sent to a session with no runner.**
  - `RemoteComputeService` refuses to send to a live session whose runner is silent
    (`RemoteComputeError.noRunner`). Nothing is left in the inbox.
  - `CanfarEngine.availability` blocks analyses with `AnalysisBlock.noRunner(image:)` (kit), named by
    the image. A refusal that arrives while a run is being sent becomes the same block, so it is never
    kept as a failed run.
- **In sight:**
  - Remote Compute status: "Running · openscience:latest · 4 cores · 8 GB · up 5 min". An orange
    banner on a silent runner has **Settings** and **Stop**.
  - Spec Viewer's CANFAR chip names the image: the live session's, else the chosen one. A silent runner
    shows **no runner** in orange. The chip reads again while a session starts or a run waits, and when
    anyone starts or stops a session.
  - Settings ▸ AI Compute and Get Ready: one line with the image and its runner (`ComputeRunnerLine`).
  - `get_compute_state`: `runner` (starting, answering or silent) and `runnerSaid`.
- **Manual**: chapter 10 (the status, the runner) and chapter 17 (the chip), in English and French.

## Tests

- `ComputeRunnerTests`:
  - the live case of 2026-11-13, with its real heartbeat file;
  - a fresh runner, a new session within its grace, an old session's heartbeat, a stopped heartbeat,
    a runner not ready or another person's, and no session.
- `RemoteComputeServiceTests`:
  - the snapshot and `get_compute_state` say the runner;
  - nothing is sent to a session with no runner, while one within its grace still gets the code;
  - the status line names the image.
- `CanfarEngineTests`: a session with no runner blocks an analysis, by its image.

Results on 2026-11-13:
- the app suite: 2663 tests, 0 failures, 1 skipped (`ProbeScriptRunTests`, which needs a working
  `/usr/bin/python3` in the sandboxed test host);
- the kit: 534 tests, 1 skipped (the opt-in real-products test);
- the iOS build succeeds;
- no warnings, and the string catalogue is unchanged by the builds.

Seen on screen 2026-11-13, build of 19:01:
- `get_compute_state` gives `runner: silent` and `runnerSaid` naming openscience:latest.
- Remote Compute's status says "Running · openscience:latest · 4 cores · 8 GB · up 56 min", with the
  orange banner and its **Settings** and **Stop**.
- Spec Viewer's chip says "CANFAR openscience:latest no runner".
- Every CANFAR analysis is blocked with the sentence.
- The runs list marks the assistant's failed fit with the robot (plan 59's authorship).

Remark for the person: the block's sentence repeats under each of the five analyses, where once, over
the list, would say it.

## Left

- The person's to choose: the image. Settings ▸ AI Compute still names openscience. Recent next to the
  image goes back to `verbinal-execution:0.0.2`. Then the openscience session (`qqehpg7s`) is stopped;
  stopping is destructive, so the person approves it.
- A run already waiting when its runner turns out silent still waits for its timeout. The chip and the
  screen now say why. Ending that wait early is a possible next step.
- My fit's request is still in the inbox. It runs once, as a plain fit, on the next session with a runner.
