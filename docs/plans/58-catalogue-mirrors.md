# Plan 58: Catalogue mirrors, so VizieR and Sesame answer from wherever they can

**Status: planned 2026-11-11; D1 to D6 accepted as recommended the same day (the person: "ok"), with CfA
and IDIA after CDS in the default order, the two mirrors that answered. A to E built the same day,
uncommitted; the live cases L1–L6 wait for the person's rebuild.**

**What was built:**
- **A, in the kit:** `Catalogues/CatalogueMirror.swift` holds `CatalogueMirror` with its defaults,
  `MirrorState` (from `RequestLedger.ServiceStats`), `MirrorOrder`, `merged(saved:)` and
  `LiveMirrors.shared`. CDS's ids keep their ledger names (`vizier-cds-unistra`).
- **B, the cone:**
  - Kit `VizierASU` builds the request and reads the TSV answer. Its fixtures are CfA's real answers.
    The separation is computed from the same position columns TAP's `DISTANCE` uses. An `#INFO Error=`
    line is VizieR's refusal, while a column's description that says "error" is not. An answer that is
    not VizieR's is the host's trouble.
  - App `VizierClient` replaces `TAPClient`'s fixed two-host loop. Each mirror gets 15 s while others
    remain. "No such catalogue" from a mirror other than CDS moves on. `servedBy` and `tried` are in
    `vizier_cone_search`'s answer.
- **C, names:** `TargetResolverService`, used by the Search box and `resolve_target`, asks Sesame at the
  mirrors when CADC's resolver cannot place a name, for all, SIMBAD or VizieR but not NED alone. The answer
  says "Sesame at CfA, by Simbad". Kit `Sesame` reads the answer, with CfA's real ones as fixtures.
- **D, Settings and tools:**
  - Settings ▸ Endpoints ▸ Catalogues (`CatalogueMirrorsSection`) has the switches, Up and Down, Add
    Mirror… (HTTPS only), Remove for one of the person's own, Restore Defaults, and Check Now (Vega in V/50,
    through the search's own path). Each row's state comes from the ledger.
  - `CatalogueMirrorStore` keeps the list on this Mac.
  - `get_endpoints` gives `catalogueMirrors`, and now reads the endpoints live: it had read them once,
    when the tool was made.
  - `get_service_health` probes the person's mirrors.
  - `set_catalogue_mirrors` proposes an order, switches or a new mirror, of a new kind, "Verbinal's
    settings", which asks by default. Its payload is the operations, applied to the list as it is then.
  - The manual (en, fr) is updated; troubleshooting no longer says addresses need a restart.
- **E, late answers:** kit `LateAnswers`, in `AIToolRouter`:
  - A read's answer that comes after the 45 s wait is kept for 10 minutes by tool and arguments.
  - A repeat while it is still running waits for it. Failures are not kept.
  - The message says what is true.

On 2026-11-11 CDS posted a notice, which the person pasted: access to VizieR and CDS's main servers in
Strasbourg is "degraded due to a cybersecurity incident within their network". VizieR, SIMBAD, Aladin's
surveys, X-Match and the Sesame name resolver at cds.unistra.fr are degraded or offline. The notice lists
working mirrors: IDIA (South Africa), CfA Harvard (USA), NAOJ (Japan) and China-VO.

The person asked: "I think we need to implement mirrors? and have them in the configs?", then "plan about
mirrors please".

The person then amended the session rule: "mirror recommendations are ok", along with following DataLink's
links off CADC. Verbinal's built-in session instructions now say both (`SessionApprovals.builtInInstructions`).

## What happened

- **Every VizieR call failed.** Plan 55 needed spectral types for the F and K star templates, from Skiff's
  B/mk catalogue and the Bright Star Catalogue (V/50). Four `vizier_cone_search` calls got no answer
  (session log 245 to 276).
  - `tapvizier.cds.unistra.fr` timed out after 1 min 16 s.
  - `tapvizier.u-strasbg.fr` was still waiting 54 s later, when the call's 130 s ran out.
- **Verbinal's two VizieR hosts are one place.** `TAPClient.vizierEndpoints` lists only CDS's TAPVizieR,
  under its two DNS zones. An outage at CDS takes out both.
- **The other mirrors were left out because they have no TAP** (QA M8, 2026-09-28):
  - CfA's VizieR has no TAP.
  - China-VO answers only plain HTTP, which Apple's App Transport Security refuses. Its HTTPS timed out.
  - ESAC's TAPVizieR no longer resolves.
  - The mirrors do serve VizieR's own query interface (ASU, under `/viz-bin/`). Step 0 confirms that
    before anything ships.
- **Every call waits out the dead host again.** Failover starts at the first host each time, so each call
  spends its time on Strasbourg before trying the next.
- **"Ask again shortly for its answer" is not true for a read.** When a call passes the 45 s answer wait,
  the router keeps working on it (`AIToolRouter`, `CarriedOn`) but keeps only whether it failed. Asking
  again starts a new request and waits from zero, and the first request's answer is thrown away.
- **What else depends on CDS:**
  - `resolve_target` and the Search box ask CADC's own resolver. That service consults SIMBAD, NED and
    VizieR itself, so it degrades with CDS but is CADC's to run. It answered HTTP 425 for HD names on
    2026-11-10.
  - Plan 55's photometry and SED recipes (Gaia DR3, 2MASS, AllWISE, GALEX, Pan-STARRS, SDSS) would use
    the same VizieR client.
  - Pictures come from CADC's previews, so Aladin's surveys are not used.

## Principles

1. **One catalogue, many addresses.** A mirror serves the same VizieR. Whichever one answers, the rows are
   the same, and L2 checks that rather than assuming it.
2. **The person's list.** The mirrors, their order, which ones are on, and any the person adds all live in
   Settings ▸ Endpoints. Defaults ship with the app.
3. **A dead mirror is skipped, not waited for.** Each mirror has a state built from the requests Verbinal
   already records (`RequestLedger`, `RequestService`), not from a second set of books. A failing mirror
   is tried last until it answers again.
4. **Same arguments, same answer shape, whatever the protocol.** Verbinal uses TAP where a mirror offers it
   and VizieR's ASU cone where it does not. The separation `sep_arcsec` and nearest-first order are
   identical either way.
5. **Every answer says who served it** (`servedBy`, plus `tried` after a failover). The catalogue's
   citation stays the catalogue's.
6. **HTTPS only.** A mirror reachable only over plain HTTP is not offered.
7. **Outside calls go through Verbinal's clients**, so the recipes on CANFAR get catalogue data from the app,
   not from the session's own network.

## A. The mirrors (VerbinalKit)

- **A1. `CatalogueMirror`** (`shared/VerbinalKit/Sources/VerbinalKit/Catalogues/`): `id`, `name`, `place`,
  `tap` (a TAP base URL or nil), `asu` (a `/viz-bin` base URL or nil), `sesame` (or nil), `enabled`,
  `builtIn`. Codable, so Settings stores the person's list.
- **A2. Candidate defaults.** These come from the person's notice and from what VizieR's mirrors are known
  to be. Step 0 checks each one, and a mirror that does not answer is left out.

  | id | Where | TAP | ASU (`viz-bin`) | Sesame |
  |---|---|---|---|---|
  | `cds` | CDS, Strasbourg | `https://tapvizier.cds.unistra.fr/TAPVizieR/tap` | `https://vizier.cds.unistra.fr/viz-bin` | `https://cds.unistra.fr/cgi-bin/nph-sesame` |
  | `cds-u-strasbg` | CDS, its second DNS zone | `https://tapvizier.u-strasbg.fr/TAPVizieR/tap` | `https://vizier.u-strasbg.fr/viz-bin` | — |
  | `cfa` | CfA Harvard, USA | — | `https://vizier.cfa.harvard.edu/viz-bin` | `https://vizier.cfa.harvard.edu/viz-bin/nph-sesame` |
  | `idia` | IDIA, South Africa | — | `https://vizier.idia.ac.za/viz-bin` | `https://vizier.idia.ac.za/viz-bin/nph-sesame` |
  | `naoj` | NAOJ, Japan | — | `https://vizier.nao.ac.jp/viz-bin` | — |
  | `china-vo` | China-VO | — | only if its HTTPS answers | — |

- **A3. `MirrorHealth`**, a state machine for each mirror:
  - `unknown` becomes `answering(at)` on any answer.
  - `answering` becomes `failing(since, count)` on a failure of the host: a transport error, a 5xx or a
    timeout.
  - `failing` becomes `answering` on any answer. A query refused for being wrong (4xx) changes nothing.
  - Fed by the request ledger's outcomes for the mirror's host, which the health check already registers.
- **A4. `MirrorOrder.order(_:health:)`**, a pure function: the person's order, with answering mirrors
  before unknown ones and unknown before failing. Among failing mirrors, the one that failed longest ago
  comes first.

## B. Asking a mirror (app)

- **B1. `VizierClient`**, a module of its own, takes VizieR out of `TAPClient`. It offers
  `cone(catalogue:ra:dec:radius:columns:maxRec:)`, returning headers, rows, `servedBy` and `tried`.
  `TAPClient` keeps CADC's TAP.
- **B2. TAP path:** as now, ADQL with `DISTANCE` and `ORDER BY sep_arcsec`, `MAXREC`, no `TOP`.
- **B3. ASU path:**
  - The request is `GET {asu}/asu-tsv?-source=CAT&-c=RA DEC&-c.rs=R&-out=COLUMNS&-out.max=N`.
  - The position columns are always asked for. Verbinal computes the separation from them, with the same
    great-circle formula as TAP's `DISTANCE`, and sorts nearest first.
  - The TSV's comment, units and dash rows are dropped by a tested parser.
  - A missing column gets the same message as on the TAP path.
- **B4. Failover:**
  - A failure of the host moves on to the next mirror. A refused query stops, as now (but see D5).
  - Each attempt gets a short wait while other mirrors remain (D2), and the last one gets the full timeout.
  - The health state then orders the next call, so it starts where an answer came from.
- **B5. Answers say `servedBy`**, and `tried` when more than one mirror was asked. The exhausted-mirrors
  error names each mirror and why it failed.

## C. Sesame, for names CADC's resolver cannot find (D4)

- **C1.** `resolve_target` asks CADC's resolver first, unchanged. When that fails (no answer, 425, 5xx) or
  finds nothing, Sesame at the mirrors is asked in the same order (its XML form), and the answer says which
  mirror gave it.
- **C2.** The Search box takes the same path, so the person and an assistant get the same answer.

## D. Settings and tools (parity)

- **D1. Settings ▸ Endpoints ▸ Catalogues (VizieR and Sesame):**
  - The mirrors in order, each row showing its name, place, what it offers (TAP, cone, names), a switch,
    and its state: "Answering", "Not answering since 14:02", "Not checked yet".
  - Drag to reorder.
  - Add Mirror… takes a name and a base URL. It is checked before it is saved: HTTPS, and it answers a
    known cone.
  - Restore Defaults.
  - Every string in French too.
- **D2. Check Now includes the mirrors**, with the person's list. Today it leaves VizieR out
  (`EndpointsSettingsTab`), and `get_service_health` probes a fixed list.
- **D3. Tools:**
  - `get_endpoints` lists the mirrors with their order, switch and state.
  - `get_service_health` probes the person's list.
  - `vizier_cone_search` answers with `servedBy` and `tried`.
  - Changing the list is D3's question.
- **D4. The manual's Endpoints page**, in English and French.

## E. A late answer is kept for the repeat (router)

- **E1.** When a read passes the 45 s answer wait and its answer lands later, the router keeps that answer
  for 10 minutes, keyed by the tool and its arguments.
  - The same call within that time gets the answer at once.
  - A repeat while the first is still running waits on that one rather than starting another.
- **E2.** The message says what is true: "ask again with the same arguments within 10 minutes for its
  answer". For a write, it says which read shows the outcome.

## Steps

0. **Check the candidates through the app.**
   - Build A and B3, with the defaults behind the check.
   - Run `get_service_health` and one cone (Skiff B/mk at HD 160922) on each mirror.
   - Keep only the mirrors that answer over HTTPS.
1. A in the kit, with tests: order, health transitions, Codable.
2. B, with tests: TSV fixtures, separation against TAP's for the same rows, failover and ordering over a
   stubbed transport.
3. E in the router, with a slow-read test.
4. D: Settings, tools, strings, manual.
5. C, if the person says yes to D4.
6. The live cases.

## Decisions (accepted 2026-11-11)

**Step 0, from the person's CANFAR session (2026-11-11), during CDS's incident:**
- **CfA:** answered in 0.5 s over HTTPS, the ASU cone and Sesame alike.
- **IDIA:** answered in 3 s.
- **NAOJ:** "no route to host".
- **China-VO:** "network unreachable".
- **CDS's ASU:** 404.

The app checks again from the Mac before NAOJ or China-VO is listed.

| | Question | Decided |
|---|---|---|
| D1 | Default order | CDS, CfA, IDIA (the person: CfA and IDIA after CDS). Health reorders them as they answer. NAOJ is listed, off, until it answers from the Mac. |
| D2 | Wait for each mirror while others remain | 15 s, then the next. The last gets the full 120 s. |
| D3 | May an assistant change the list? | It may propose a change, which waits for the person ("Change settings"). |
| D4 | Ask Sesame at the mirrors when CADC's resolver fails | Yes, and say so in the answer. |
| D5 | A mirror that does not hold a catalogue (large ones such as Gaia DR3 may not be everywhere) | "No such catalogue" from a mirror other than CDS moves on to the next. From CDS it stops. |
| D6 | Which release | 1.4.3, with plan 55: its F and K templates and its photometry wait on VizieR. |

## Review, 2026-11-11 (the person: "review tools mcp description… 100% covered, all translations… guidance for datalink")

- **Parity of the Catalogues view, now complete.** Three gaps were closed:
  - Remove (a mirror the person added) and Restore Defaults had no tool: `set_catalogue_mirrors` now takes
    `remove` (the app's own are refused, with "disable" said) and `restoreDefaults`.
  - Check Now's real cone had no tool: `check_catalogue_mirrors` runs `VizierClient.check`, which the
    button runs too.
  - A mirror's state had no time: `get_endpoints` now gives `since`.
  - Every control now has its row in `docs/agent-ui-parity.md`.
- **French.** All 45 user-facing literals of the new and changed views were checked against the
  catalogue, and all have French. The shipped mirrors' names and places were data, shown in English: they
  now go through the catalogue ("Harvard, États-Unis", "Le Cap, Afrique du Sud", "CDS (seconde
  adresse)"). A mirror the person adds keeps the name they typed.
- **Descriptions:**
  - `resolve_target` now says Sesame answers when CADC's resolver cannot, and `service` says which did.
  - `get_service_health` said cone searches fail when CDS is down; it now says the next mirror is asked.
  - `vizier_cone_search` says values come as the serving mirror writes them, decimal from TAP and the
    catalogue's own format from the others.
  - `search_observations` names the collections kept elsewhere, and the slow collection-only queries.
  - `download_observation` says DataLink's address may be the collection's own archive.
  - `find_spectrum_files` marks such a file `elsewhere`, not "unread", and says what to do.
  - `get_data_links` says never to build a `/data/pub` URL for such a file.
  - The overview (`describe_app`) is updated to match.
- **The person's guides:** amendments to `cds_vizier_queries` (mirrors, Sesame, collections kept
  elsewhere) and to `canfar_storage_and_network_facts` (where a file is, measured) were proposed. They
  wait in Pending, as every change to what assistants are told does.

## Live cases

**Live, 2026-11-11, after the person's rebuild, with CDS still down:**
- **L1 passed:**
  - `vizier_cone_search` (Vega, V/50) was served by "CfA (vizier.cfa.harvard.edu)", in 31 s. Both CDS
    addresses timed out at their 15 s and are named in `tried`.
  - That first answer had no rows, which never happened again: the same request gave Vega from the app
    twice and from CANFAR once. CfA's lines end in LF, not CRLF as first thought.
  - The parser now reads either line ending. An answer that names no table counts as unreadable and goes
    to the next mirror, rather than claiming nothing was found.
- **L4, half passed:** once CfA had answered, it was asked first: 0.2–0.4 s, `tried` empty.
- **L4, the other half failed and is fixed:** each CDS address had timed out once and read "Not asked
  lately", because the ledger marks a service failing only after three in a row. A mirror's state is now
  its last outcome. Seeing it on screen needs a rebuild.
- **Sesame passed:** `resolve_target("HD 160922", service: simbad)`. CADC's resolver answered HTTP 425 (its
  SIMBAD is at CDS), and Sesame at CfA placed the star in 0.4 s; the answer said "Sesame at CfA, by Simbad".
- **Seen on screen:** Settings ▸ Endpoints ▸ Catalogues, with the order, badges, switches, arrows, Add
  Mirror…, Check Now and states. Settings ▸ AI Agent shows "Verbinal's settings" set to Ask me, and the
  amended session instructions.
- **Also passed:** `get_endpoints.catalogueMirrors` lists all five in order. `get_data_links` on SDSS gives
  `atCADC: false` and a note naming dr14.sdss.org.
- **Left:** L2 (needs CDS back), L3 (reordering in Settings), L5 (a slow read asked again), L6 (French).

- **L1.** With CDS down, `vizier_cone_search` answers from another mirror within 45 s, and `servedBy` says
  which.
- **L2.** The same cone through TAP (CDS, once back) and ASU (CfA) gives the same rows and the same
  `sep_arcsec` to 0.001″.
- **L3.** Reordering, switching a mirror off and adding one in Settings are followed by the next call.
- **L4.** A failing mirror goes last for the next call and comes back when it answers.
- **L5.** A slow read asked again with the same arguments gets the first answer.
- **L6.** Everything above in French.
