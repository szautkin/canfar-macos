# Privacy Policy — Verbinal

**Effective date:** 27 November 2026 (Verbinal 1.4.3)
**App name:** Verbinal — a companion for the Canadian Astronomy Data Centre (CADC) and CANFAR
**Publisher:** Serhii Zautkin

The full and current page, in English and French, is in the user manual:
[Privacy and your data](https://docs.verbinal.com/en/15-privacy/) ·
[Confidentialité et vos données](https://docs.verbinal.com/fr/15-privacy/).

## Summary

Verbinal has no server of its own. It collects nothing about you, sends nothing to its developer, and has
no analytics, tracking, advertising or crash-reporting service. Your data stays on your Mac, or goes over
HTTPS to the services listed below, only when you (or an AI assistant you allowed) use them.

## 1. Data the developer collects

**None.**

## 2. Data kept on your Mac

- Your CADC session, username and, with **Remember me**, your password: the macOS Keychain.
- Registry secrets (Image Discovery, AI Compute): the macOS Keychain.
- Your Research observations, notes, tags and ratings; saved queries and recent searches; FITS
  bookmarks; marks; workflows; the batch job history; assistant session logs (10 days, 10 MB at most) and
  the sessions you allowed; caches; Remote Analysis projects you keep on this Mac: Verbinal's own folder,
  inside its sandbox (`~/Library/Containers/com.codebg.Verbinal`).
- Your settings: Verbinal's preferences.
- Files you download, figures and exports: your download folder, or the one you choose.
- Your Research observations' names, collections and instruments: the Mac's Spotlight index.

## 3. Data that leaves your Mac, and to whom

- **CADC and CANFAR services** (operated by the Canadian Astronomy Data Centre and the Digital Research
  Alliance of Canada): sign-in and your account, the science platform (sessions, batch jobs,
  images, platform load), your VOSpace storage, the archive (search, metadata, previews, downloads and
  cutouts), the name resolver, and the registry that lists the services. What Verbinal keeps in your
  CANFAR storage is yours alone: Research when you keep it there, Remote Analysis's projects and runs
  (`Verbinal-Analysis/`), and the analysis code the runs use (`.verbinal/analysis`).
- **CANFAR's image registry** (`images.canfar.net`, or the registry you set): to test your registry
  credentials and to search for images.
- **VizieR and Sesame at the catalogue mirrors** (CDS, CfA, IDIA, NAOJ, or a mirror you add): a catalogue
  search, when an AI assistant asks for one; a target's name, when CADC's name resolver cannot place it.
- **Other archives** (for example sdss.org, MAST): the request for a file that a collection CADC lists
  keeps at its own archive, when you download it.

Links such as **View on CADC** or **Report an Issue** open in your browser, which is outside Verbinal.

## 4. AI assistants

Verbinal contains no AI model and no AI service, and sends nothing to one. Its MCP server is off until
you turn on **Allow external AI agents** (Settings ▸ AI Agent); only programs on this Mac can reach it,
and each assistant's session waits for you to allow it. An assistant you allow reads what its tools
return — your observations, notes, sessions, files and pictures of Verbinal's windows, as you let it.
Your assistant is its own program, which you install and connect: what it sends to its own service is
between you and that service. An assistant never reads your password. Turning the setting off, or **Close** in Connected Assistants, ends
an assistant's access at once.

## 5. Your choices and removing your data

- **Sign Out** removes your saved session and password from the Keychain.
- Research's **Remove File…** and **Delete**, and each list's **Clear**, remove what they name.
- Settings clears the caches, removes registry secrets and deletes session logs.
- To remove everything, quit Verbinal, move it to the Trash, and delete
  `~/Library/Containers/com.codebg.Verbinal`. Your files in CANFAR storage stay until you delete them.

## 6. Changes to this policy

A change is published in the user manual and in this repository, and the effective date above is updated.

## 7. Contact

- support@verbinal.com
- GitHub: open an issue in the repository
