# Settings

Open Settings with ⌘, or the gear button in the toolbar. It has nine sections; each is described here
with every setting in it. Settings are yours alone: an AI assistant can read some of them, never change
them.

## General

![Settings ▸ General](../images/en/14-settings/settings-general.png)

| Setting | What it does |
|---|---|
| **Language** | **System** follows your Mac; or choose **English** or **Français**. Verbinal shows **Restart required**: click **Restart Now** to apply it. |
| **Downloads** ▸ **Download folder** | Where Verbinal saves what you download: an observation and its files, cutouts, figures, exports. **Downloads** until you **Change…** it; **Show in Finder** shows it; **Use Downloads** goes back. When the folder you chose is not there (a drive not connected), downloads go to Downloads, and this says so. |

## Portal

![Settings ▸ Portal](../images/en/14-settings/settings-portal.png)

The defaults the launch form starts with (see [Portal: sessions](06-portal-sessions.md)). Sign in to
change them; they are kept for your account on this Mac.

| Setting | What it does |
|---|---|
| **Defaults** ▸ **Session Type** | The type the form opens on, from the types CANFAR offers (Notebook, Desktop and so on), or **No default**. |
| **Defaults** ▸ **Project** | The image project the form opens on, or **No default**. |
| **Defaults** ▸ **Container Image** | The image the form selects, or **No default**. |
| **Clear All Defaults** | Forgets the defaults above for this account. |
| **Resource Defaults** ▸ **Preset** | **None**, **Flexible** or **Fixed**. With **Fixed**, choose **Cores** and **RAM (GB)**, and **Use a GPU by default**, greyed while CANFAR offers no GPUs. The sizes offered come from CANFAR. |
| **Image Cache** | When the list of images was fetched (**Cached** …). **Refresh Now** fetches the image catalogue again; **Clear Cache** deletes it, and the next time Portal opens it is fetched again. |

## AI Agent

![Settings ▸ AI Agent](../images/en/14-settings/settings-agent.png)

How AI assistants reach Verbinal and what they may do. [Working with an AI assistant](12-ai-assistant.md)
explains each part.

| Setting | What it does |
|---|---|
| **MCP Server** ▸ **Allow external AI agents** | Off until you turn it on. On, it starts the local MCP server; the line below says **Listening**, with where. |
| **Connected Assistants** | Each assistant connected now, by its app: its session, its bridge and its calls. **Close** ends its session and its bridge, and its app shows the Verbinal server ended; **Close All**, with two or more. With none, the prompt to give an assistant so it sets itself up. |
| **What an assistant may do without asking** | For each kind of change, **Allowed** or **Ask me**. **What every assistant is told** is **Always asks**. |
| **What removes, replaces or stops** | The same, for the kinds that remove or stop something. **Restore Defaults** puts every kind back. |
| **Autonomy** ▸ **Follow agent activity** | The window goes where an assistant's change shows. On. |
| **Autonomy** ▸ **Show activity snackbar** | A banner at the top of the window while an assistant works. On. |
| **Autonomy** ▸ **Play a sound when an agent starts and stops** | Off. |
| **Diagnostics** | How many bridges are connected — each `Verbinal mcp` an assistant's app started — and how many assistants began a session through one, as Connected Assistants lists them; and how many tools are registered. When another copy of Verbinal is running, it says so, and since when: an assistant may reach that one instead. Quit it. |
| **Activity History** | A short summary of each change and view an assistant made; **Clear** empties it. |
| **Recent Activity** | The last five calls: what each was and how it ended, never its arguments. |
| **Sessions** ▸ **End an idle session after** | How long an allowed session lasts without a call: **15 minutes**, **1 hour** (the default), **4 hours**, **12 hours** or **1 day**. A session continues when Verbinal restarts. |
| **Session Instructions** | What every new session's approval window starts with, up to 250 words; **Reset** restores Verbinal's own. |
| **Session Logs** ▸ **Show Session Logs…** | Every assistant session, what happened and why; **End Session** ends an allowed one. |

The kinds and **Autonomy** show while **Allow external AI agents** is on, and **Connected Assistants** and the sections from **Diagnostics** to **Recent Activity** while the server runs.

## Image Discovery

![Settings ▸ Image Discovery](../images/en/14-settings/settings-imageDiscovery.png)

What [Image Discovery](08-image-discovery.md) needs to look inside private images.

| Setting | What it does |
|---|---|
| **Registry** ▸ **Registry host** | The container registry your credentials are for. By default, CANFAR's (`images.canfar.net`); Docker Hub, Quay or GHCR work too, with the host that matches the image's name. **Save**. |
| **Credentials** ▸ **Username** | Your registry user name, usually your CADC username. **Save**. |
| **Credentials** ▸ **Secret** | Your registry secret: for CANFAR's registry, the **CLI secret** of your Harbor user profile, not your CADC password. **Save Secret** keeps it in the macOS Keychain; it is never shown again, only replaced or removed (**Remove Secret**). |
| **Test Connection** | Checks the credentials with the registry. **Connection rejected** most often means a CADC password was used instead of the Harbor CLI secret. |
| **Inspector Image** | The image that runs the probe jobs. Leave it empty for Verbinal's own. |
| **Image Discovery Cache** | How many images have been looked into. **Clear** forgets them all; probes still running carry on. |
| **Reset to Defaults** | Clears the registry host, username, secret and inspector image; what is cached stays. |

## AI Compute

![Settings ▸ AI Compute](../images/en/14-settings/settings-aiCompute.png)

The session [Remote Compute](10-remote-compute.md) runs code in.

| Setting | What it does |
|---|---|
| **AI Remote Compute** ▸ **Compute image** | The container image Remote Compute launches as a contributed session, for example `images.canfar.net/<project>/verbinal-execution:<version>`. It must be registered in CANFAR's registry for the contributed session type. Empty, Remote Compute is off. **Save**. |
| **Compute Resources** ▸ **Cores**, **RAM (GB)** | The size of that session. The smallest starts fastest; the sizes offered come from CANFAR. |
| **Registry** and **Credentials** | As in Image Discovery: the registry the compute image is pulled from, and your username and secret for it. |
| **Reset to Defaults** | Clears the compute image, the registry host, the username and the secret. |
| **Analyses** | Whether the compute image is ready for Remote Analysis's CANFAR analyses, and **Packages**: each one it needs, and the known answers it computed. **Get Ready for Analyses…** opens, in Remote Analysis, the images suggested and what each lacks; **Verify Now** checks the image on your compute session, starting it when it is stopped (about 1–2 minutes). |
| **Analyses** ▸ **Verbinal's analysis code** | The version in your CANFAR storage, and its folder. **Show in Storage** (Settings closes), **Show Code…** (read-only, in Remote Analysis), **Remove…** (the next analysis puts it back), **Remove Older Versions…** and **Check Again**. |

## Storage

What Verbinal keeps in your VOSpace storage, and how it stays the same on every device you use. A
manifest in your storage, `.verbinal/manifest.json`, says which kinds of Verbinal's data you keep there
and where; every Verbinal you sign in to reads it. Verbinal syncs them right after you sign in, quietly,
and never deletes anything. Sign in to see this section. Only CANFAR accounts have storage: with an
account that has none, this section says so, and your work stays on this Mac.

| Setting | What it does |
|---|---|
| **Conflicts** | Shown only when something waits for you to choose. Each names the item, why, and each field with this Mac's value and the other device's. When two devices changed the same thing differently: **Keep This Mac's** sends this Mac's version to your storage and to every device; **Keep the Other's** keeps the one in your storage, which every device already has. When one device removed what another changed: **OK** keeps it, with its change; **Remove It** removes it on every device. A sync that finds one says so on the activity bar: **1 to choose in Settings ▸ Storage**. |
| **Your Work in VOSpace** | One switch for each part of your work, each off until you turn it on: **Research** (your observations' details, notes, tags and quality, not their files), **Marks on images** and **Sky bookmarks** (those of files from Research or your storage), **Workflows**, **Saved queries**, **Recent searches** (the last 100), **Guides for assistants** (your guides, your tool descriptions and your default session instructions), **Remote Compute history**, **Batch job history**, **Your added images**, **Recent launches**, **Portal launch defaults**, and **Results: downloads, cutouts, search exports and figures**: each result Verbinal keeps on this Mac goes to `Verbinal-Results` in your storage too, in the background, and waits there to go while your storage cannot be reached. What you turn on is kept in your storage, in `.verbinal`, and is the same on every device you sign in on. A choice made here is made for every device; turned off, the files stay in your storage. Each part says when it is waiting for its first sync, syncing, or why it could not sync. Nothing moves while your `.verbinal` folder can be read by anyone: this says so until you make it private in [Storage](09-storage.md#files-that-should-not-be-public). Sign-ins, what assistants may do, session logs and the files on this Mac never leave it. |
| **Verbinal's Data in Your Storage** | What Verbinal keeps there anyway: **Image package lists**, **Remote Compute runs**, **Batch job scripts**, **Exports**. For each, its folder, how many items and how big, and what the last sync brought to this Mac; **Not kept in your storage** when the manifest does not declare it. **Show in Storage** closes Settings and opens its folder in Storage, which says **Opening …** until the folder is listed. |
| **Sync Now**, **Pause**, **Resume** | **Sync Now** syncs at once. Beside it, when the last sync was, or, while one runs, which part and how far: **Syncing… Image package lists, 120 of 288**. **Pause** stops the sync where it is, keeping what it brought: nothing syncs, even after Verbinal quits, until you click **Resume**, and it then goes on from where it stopped. The activity bar has the same. When your CANFAR storage is slow or out of service for a moment, each request is asked again twice, a few seconds apart. A sync that still fails is on the activity bar, with why and when Verbinal tries again — after 1, 2, 4 … up to 30 minutes, and at once when the network comes back — and **Retry**. A sync that waits longer than 10 seconds is on the bar too: **Waiting for your CANFAR storage…**. |

When two devices changed the same thing before they synced, Verbinal compares the item's history, never
the clocks of your devices: each copy in your storage says which revision it is, which one it was made
from, and which device wrote it.

- Changes to different fields of the same item, such as a note's text on one Mac and its tags on
  another, are both kept.
- When both changed the same field differently, the version in your storage stays, and this Mac's waits
  for you under **Conflicts**.
- When one device removed an item and another changed it, the change is kept, and **Conflicts** tells
  you, with **Remove It** if you still want it gone.

## MCP Clients

![Settings ▸ MCP Clients](../images/en/14-settings/settings-mcpClients.png)

How each assistant program reaches Verbinal.

| Setting | What it does |
|---|---|
| **Status** | Whether the server is listening; it is turned on and off in AI Agent. **Re-check** reads it again. |
| **AI Guide** ▸ **Show AI Guide on the launchpad** | Shows or hides the AI Guide tile on Home. Your guides stay in force either way. |
| **Diagnostics** | Checks each link between an assistant and Verbinal when you open the tab, each with a fix where there is one. |
| **MCP Server Self-Test** | **Run MCP Server Check** checks that the server answers. The final proof is restarting your client and seeing Verbinal's tools. |
| **Claude Desktop Configuration** | **Configure Claude Desktop** adds Verbinal to Claude Desktop's configuration in one click. **Grant Access…**, **Update Config**, **Copy Snippet**, **Reveal Config** and **Open Claude** do it by hand. Restart Claude Desktop afterwards. |
| **Claude Code** | Whether Claude Code is installed. **Copy Command** copies the `claude mcp add` command for this Mac; **Copy JSON Snippet** copies the entry to paste into `~/.claude.json`; **Reveal Config** shows that file in the Finder. |
| **Other Assistants** | For OpenAI Codex, Cursor, Gemini CLI, Windsurf and VS Code (GitHub Copilot): each one's settings for Verbinal, and its file, with **Copy**. **Copy Prompt** copies a prompt for any other assistant: pasted in its chat, it adds Verbinal to its own settings, then asks you to start a session. |

## Endpoints

![Settings ▸ Endpoints](../images/en/14-settings/settings-endpoints.png)

The addresses of the CADC and CANFAR services Verbinal talks to. You rarely need to change them.

| Setting | What it does |
|---|---|
| **IVOA Registry** ▸ **IVOA registry (reg)** | Where Verbinal looks up the other services. It asks when Verbinal opens, before signing you in, then every 6 hours, when Verbinal comes back to the front, and when a service stops answering; **Refresh Now** asks now, and the line below says how many services it found, and when. |
| **Authentication** | **Login (CADC AC)** and **Account (Science Platform AC)**: signing in, and your platform account. |
| **Science Platform** | **Science Platform (Skaha)**, which runs sessions and jobs, and **Storage (VOSpace nodes)**. |
| **Archive & Data** | **Archive (TAP / DataLink)**, for search, metadata and downloads, and **External web (browser)**. |
| **Reset All to Defaults** | Removes every address you typed. |
| **Test Connections** | Asks each service whether it is available, and how fast it answers. |
| **Catalogues (VizieR and Sesame)** | The mirrors a catalogue search asks, in turn: CDS first, then CfA and IDIA, and NAOJ, off until it answers. Switch one off, move it up or down, **Add Mirror…** for one of your own (its `https://…/viz-bin` address), or **Restore Defaults**. Each says how it has been answering; **Check Now** asks each for Vega in the Bright Star Catalogue. |

Each address shows where its value comes from: **Default**, **Resolved** (from the registry), or the one
you typed, which always wins; **Clear override** removes yours. An address applies at once: when the
registry moves a service, or you type an address, Verbinal's next request goes there, with no restart.

A catalogue search goes to the first mirror that answers, mirrors that answered lately first, and moves on
after 15 seconds when one does not. CDS is asked through TAP; the others through VizieR's own interface.
The answer says which one gave it. When CADC's name resolver cannot place a name, Sesame at the mirrors is
asked, and the result says so.

## About

![Settings ▸ About](../images/en/14-settings/settings-about.png)

Verbinal's version, and **Features…**, which opens **What Verbinal Can Do**.
