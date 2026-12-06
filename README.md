# thurbox-info-panel

Session, git, agent, account quota and system readouts beside the terminal in
[Thurbox](https://github.com/Thurbeen/thurbox). Linux, macOS and native Windows
use the same Lua pane and platform shell worker.

![The info panel beside the session tree in thurbox 3.38, Doom theme: framed cards for the selected session, its agent's context, cost and tokens, one quota line per window and the machine's CPU and memory, all within 38 columns; the selection steps through three sessions and F2 hides the panel and shows it again](https://github.com/Thurbeen/thurbox-info-panel/releases/download/v0.4.0/demo.gif)

The recording is thurbox and Fleet 3.38.0 with a throwaway HOME, Fleet's fake
runtime and mock quota answers, so no agent runs and no credential is read.
There is also an [MP4](https://github.com/Thurbeen/thurbox-info-panel/releases/download/v0.4.0/demo.mp4)
and a [capture beside the modeline](https://github.com/Thurbeen/thurbox-info-panel/releases/download/v0.4.0/modeline.gif).
Reproduce them with `demo/record.sh` (`NAME=modeline MODELINE=<modeline checkout>
demo/record.sh` for the second).

## What it shows

The panel is a stack of framed cards, in the visual language of the other
thurbox look mods
([status-cards](https://github.com/Thurbeen/thurbox-status-cards),
[modeline](https://github.com/Thurbeen/thurbox-modeline),
[mission-control](https://github.com/Thurbeen/thurbox-mission-control)). At
the default 38 columns everything fits in 28 rows without scrolling (recorded
by `demo/record.sh` with mock agent numbers):

```text
╭ ◐ rate-limit ─────────── working ╮
│ sh · this machine                │
│ opus-4 v2.1.3                    │
│ api-server                       │
│ +4 −1  1 file  1 untracked       │
│ cpu 41%  mem 412.0 MB            │
│ fleet attach: the runtime serving│
│ place local offers no live view  │
│ of Task/rate-limit               │
╰──────────────────────────────────╯
╭ ctx ─────╮╭ cost ────╮╭ tokens ──╮
│ 72%      ││ $0.42    ││ 12k↓ 3k↑ │
│ ▰▰▰▱ 200k││ 12m      ││ +41 −12  │
╰──────────╯╰──────────╯╰──────────╯
╭ QUOTA ──────────── low codex 25% ╮
│ claude  session  ▰▰▰▰▰▰▱  80% 2h │
│         wk       ▰▰▰▰▱▱▱  60% 4d │
│         Opus wk  ▰▰▰▰▰▰▱  90% 5d │
│ codex   session  ▰▰▰▰▰▰▱  80% 2h │
│         wk       ▰▰▱▱▱▱▱  25% 4d │
│ copilot prem int ▰▰▰▰▰▱▱  70% 24d│
│ antigr… Gem 5h   ▰▰▰▰▰▰▱  80% 2h │
│         Gem wkly ▰▰▱▱▱▱▱  35% 4d │
╰──────────────────────────────────╯
╭ cpu ───────────╮╭ mem ───────────╮
│ 23%            ││ 43%            │
│ ▰▰▰▱▱▱▱▱▱▱▱▱▱▱▱││ ▰▰▱▱ 13.5/31.3G│
╰────────────────╯╰────────────────╯
```

- The session card's title is the session tree's state glyph and name in the
  state's colour, with the state on the right. Inside: agent and place, model
  and version, parent, host, repositories, base branch, diff, the session's own
  CPU and memory, then what the session is doing or waiting on.
- The agent's context, cost and tokens are three tiles under it; the machine's
  CPU and memory are two tiles at the bottom.
- Each quota window is one line: provider, window, gauge, what is left and the
  time to reset. The card's border names the lowest window at 40% or less.
  Each remote host has its own card titled `⇅ <host>`, with its state on the
  border.
- Gauges turn to the warning colour at 70% and to the danger colour at 90%,
  like the modeline's; quota gauges colour what is left instead.
- The border carries the panel's key (`F2 hide`) at the bottom left, and how
  many rows are above (`▲ 3`) and below (`▼ 4`) when the column is too short.
- Wider columns show longer labels and whole reset times (`1d 5h`). Below
  about 34 columns each provider sits on its own line above its windows.

### Beside the modeline

With the [modeline](https://github.com/Thurbeen/thurbox-modeline) installed,
the panel stops repeating what the modeline row already shows:

| Moved to the modeline | Stays in the panel |
| --- | --- |
| the primary repository and branch | further repositories and the base branch |
| `+`/`−` lines, files changed, ahead and behind | untracked files and a dirty tree with no diff |
| the agent's model and cost (the cost tile shows time instead) | the agent's version, time, tokens and context with its size |
| the machine CPU and memory tiles | the session's own CPU and memory |

The place's full name (`this machine (mux)`), activity, signal and every quota
block stay too: the modeline shows none of them. Remove the modeline and the
panel shows everything again.

On a narrow terminal the modeline drops whole facts, machine load and cost
first. The panel does not know what the modeline dropped, so those facts are
then on neither. Widen the terminal, or remove the modeline, to see them.

## Install

Requires Thurbox **3.38.0 or later**. Install the pane:

```sh
thurbox-cli mod install git+https://github.com/Thurbeen/thurbox-info-panel
```

This clones the repository into your interface directory. Add its column in
`layout.lua`, inside the `columns` block before the `center` entry:

```lua
if panels.shown("info") and filled(ctx, "info") then
  columns[#columns + 1] = { slot = "info", pct = 15, min = 28, max = 44 }
end
```

Run `thurbox-cli mod check`, then press **F2** or click **info**. It follows
`store.selected`; it is a readout and does not take keyboard focus.

Remove it with `thurbox-cli mod remove info_panel` and delete the layout entry.

## Keys and commands

The panel claims one global key, **F2**, the same one it always had; it adds
none. It has no pane keys because it never takes focus. Every action is in the
command palette: **^P**, thurbox's **Commands**, or **ctrl+space** with the
command-palette mod, whose keys view lists F2 too:

| Action | Palette entry | Key |
| --- | --- | --- |
| `info.toggle` | show or hide the info panel | F2 |
| `info.quota.refresh` | refresh account quotas on all hosts | |
| `info.scroll.down` | scroll the info panel down a page | |
| `info.scroll.up` | scroll the info panel up a page | |

Bind the scroll actions in `ui.json` bindings if you want keys for them.

When the column is too short for everything, the whole panel scrolls: the wheel
over it moves one row per report, and the palette's **scroll the info panel
down a page** and **up a page** do the same without a mouse (bind them to keys
in `ui.json` bindings if you like; the panel takes no keys of its own). A card cut by
the top edge draws its rows without its frame. The border
counts the rows above (`▲ 3`, top right) and below (`▼ 4`, bottom right), as
thurbox's own lists do; the position is kept to what fits after a resize or a
refresh. Theme roles follow the selected light or dark palette.

### Account quotas

The panel reads each provider's quota itself, with `curl` and the credentials
the provider's own tools already saved. Nothing else needs installing. To refresh
once a minute, add the companion extension:

```sh
thurbox-cli extension install git+https://github.com/Thurbeen/thurbox-info-panel
```

The extension registers one cron automation, once a minute. Its Node.js script
asks each running local interface to refresh; no resident process or quota cache
is created. Without the extension, F2 and the command palette's **refresh
account quotas on all hosts** still refresh the panel.

**Grant run once:** `Ctrl+,` → `]` (Interface) → select the info-panel file →
`t`. Until you grant it, the panel says **trust run in Interface settings** and
executes nothing. After granting, press F2 twice or use the refresh command.
A pending fetch shows **loading**.

| Provider | Credential, first found wins | Endpoint |
| --- | --- | --- |
| Claude | `CLAUDE_CODE_OAUTH_TOKEN`, `${CLAUDE_CONFIG_DIR:-~/.claude}/.credentials.json`, the macOS Keychain item | `api.anthropic.com/api/oauth/usage` |
| Codex | `${CODEX_HOME:-~/.codex}/auth.json` | `chatgpt.com/backend-api/wham/usage`, then `codex/usage` |
| Copilot | `~/.config/github-copilot/apps.json`, then the `github.com` token in gh's `hosts.yml` (gh keeps it there only when its keyring is off) | `api.github.com/copilot_internal/user` |
| Antigravity | the running language server's port and CSRF token | its `RetrieveUserQuotaSummary`, on 127.0.0.1 |
| OpenCode Go | the `opencode-go`, then `opencode` entry of `${XDG_DATA_HOME:-~/.local/share}/opencode/auth.json` | `opencode.ai/zen/go/v1/usage` |
| MiniMax | `MINIMAX_API_KEY`, Pi's `minimax` entry, `${MMX_CONFIG_DIR:-~/.mmx}/config.json` | `api.minimax.io/v1/token_plan/remains` (`api.minimaxi.com` for region `cn`); `/account/query_balance` for an `sk-api-` key |
| MiMo | `MIMO_API_KEY`, Pi's `xiaomi` and `xiaomi-token-plan-*` entries | none: MiMo has no quota API, so the row says **no quota API** |
| DeepSeek | `DEEPSEEK_API_KEY`, Pi's `deepseek` entry | `api.deepseek.com/user/balance` |
| OpenRouter | `OPENROUTER_API_KEY`, Pi's `openrouter` entry | `openrouter.ai/api/v1/key` |
| ElevenLabs | `ELEVENLABS_API_KEY` | `api.elevenlabs.io/v1/user/subscription`, with `xi-api-key` |
| Command Code | Pi's `commandcode` entry, `COMMAND_CODE_API_KEY`, `COMMANDCODE_API_KEY`, `~/.commandcode/auth.json`, `~/.omp/agent/auth.json` | `api.commandcode.ai/alpha/whoami`, then `alpha/billing/credits` for its org |
| Cursor | `cursorAuth/accessToken` in the editor's `state.vscdb` (`${CURSOR_STATE_DB}`, else `~/.config/Cursor/User/globalStorage/`), read with `sqlite3 -readonly`; then `${CURSOR_CLI_CONFIG:-~/.config/cursor/auth.json}` on Linux, also after a 401 | `api2.cursor.sh` `DashboardService/GetCurrentPeriodUsage`, then `GetSandUsageStatus` for Grok Bot |
| Kimi | Pi's `kimi-coding` entry, then Kimi Code's `${KIMI_CODE_HOME:-~/.kimi-code}/credentials/<slot>.json`, its slot and region from `config.toml`; the second also after a 401 | `api.kimi.com/coding/v1/usages` (`api.kimi.ai` for the international region) |
| Devin | `WINDSURF_API_KEY`, then `windsurf_api_key` in `${XDG_DATA_HOME:-~/.local/share}/devin/credentials.toml`, also after a 401 | `server.codeium.com` `SeatManagementService/GetUserStatus`, the key in the body |
| Alibaba | the `bl` CLI's own login | `bl usage token-plan --output json` |
| Higgsfield | the `higgsfield` CLI's own login | `higgsfield account status --json` and `account transactions --json --size 100` |
| Muse | `providers.meta.access_token` in `${XDG_CONFIG_HOME:-~/.config}/muse/auth.json`, then `META_API_KEY` | `api.meta.ai/muse-code/key`, at most once per 300 seconds |

Pi's store is `${PI_CODING_AGENT_DIR:-~/.pi/agent}/auth.json`. A key that starts
with `!` or holds `$` is a command or a variable for Pi to expand, so the panel
skips it. A balance with no window (DeepSeek, a MiniMax balance key, Command
Code's credits, an OpenRouter key with no spend cap) shows beside the provider's
name, as in `deepseek  12.34 USD left`.

Alibaba and Higgsfield have no credential the panel can see: their CLI is the
account, so without `bl` or `higgsfield` on `PATH` the provider is left out.
Higgsfield's credits show as a percentage only when the transaction page holds
one subscription grant and the balance matches it minus the spending since;
otherwise the row shows the balance, as in `higgsfield  150.5 credits`.

Muse's endpoint mints a model API key with every answer. The probe rebuilds the
answer from its usage numbers alone, so the key never leaves the script, and
keeps that rebuilt answer in `${XDG_CACHE_HOME:-~/.cache}/thurbox-info-panel/muse`
for 300 seconds. A refresh inside that time replays it without a request.

Thurbox runs the panel's program with `sh -c`. The program is one POSIX sh
script, `lib/probe.lua`: it finds each credential, calls the provider, and
prints one framed answer per provider, asking every provider at once. Lua reads
the frames. A token goes to
curl only on its standard input (`curl -K -`), never as an argument, and never
reaches the panel. The script never refreshes a credential: an expired one reads
**auth needed** until the provider's own tool renews it.

```text
Thurbox heartbeat (once/minute)
  → refresh.mjs → local UI action
  → trusted pane action → run(probe script) in the background
  → @@<provider> <status> frames → Lua mapping → pure render
```

No polling, process launch or network access happens in `render`. Requests have a
60-second TTL and a 30-second timeout. Frames are decoded only when their contents
or result state change, or the snapshot crosses a minute boundary. The kernel
caches the pure render between changes.

Every window a provider reports gets its own line in the QUOTA card, here at
50 columns (`tests/snapshots/quota-50.txt`):

```text
╭ QUOTA ─────────────────────────────── 3m ago ╮
│ claude      session  ▰▰▰▰▰▰▰▰▰▱▱  80% 3h     │
│             wk       ▰▰▰▰▰▰▰▱▱▱▱  60% 1d 5h  │
│             Opus wk  ▰▰▰▰▰▰▰▰▰▰▱  90% 5d 21h │
│ codex       session  ▰▰▰▰▱▱▱▱▱▱▱  33% <1m    │
│             wk       ▰▰▰▰▰▱▱▱▱▱▱  45%        │
│ copilot     auth needed                      │
│ antigravity Gem wkly ▰▰▰▰▰▰▰▰▱▱▱  75% 5d     │
╰──────────────────────────────────────────────╯
```

Session, week and model windows stay separate, at every width and in the
provider's order; nothing is summed. The labels of the windows with the least
left are drawn in the bold accent. Labels are shortened (`wk`, `wkly`, `5h`,
`prem int`, `Gem`) to keep one line per window, and gauges start, and numbers
end, in one column across the card.

Times are compact countdowns and ages: the two largest units, floored, with no
seconds (`<1m`, `45m`, `5h`, `23h 59m`, `1d 5h`, `10d`, and from a hundred days
only `144d`; `now` once due). A reset the provider gives only as text is shown as
given, on a line under its window. The reading's age appears on the card's
border only once a refresh is overdue (over 90 seconds old). At 38 columns a
countdown shows its largest unit (`1d`); wider columns show both.

Below about 34 columns the provider takes its own line above its windows, and
the gauge is dropped where fewer than three cells would remain. Gauge colours
use the active theme's good, warning and danger roles: remaining above 40%,
above 15% through 40%, and 15% or less.

A provider with no credential on the machine is left out, as is Antigravity when
its language server is not running. Otherwise its name line says what went wrong:

| State | Meaning |
| --- | --- |
| **auth needed** | the provider answered 401 or 403, MiniMax its login error, or the Higgsfield CLI asked to sign in |
| **rate limited**, **refused N** | MiniMax answered with another error code |
| **curl not found**, **sqlite3 not found** | the machine has no `curl`, or no `sqlite3` beside a Cursor editor store |
| **exit N**, **timed out** | `bl` or `higgsfield` failed with exit code N, or gave no answer within 8 seconds; a sign-in error reads **auth needed** |
| **read deferred** | another probe holds Muse's read lock or has a request in flight, or its cache cannot be written |
| **unreachable** | no connection within 4 seconds, or no full answer in time (8 seconds; 5 per Codex, Cursor, Kimi, Devin and Muse call; 8 seconds for all Antigravity ports) |
| **http 500** | any other HTTP status |
| **no quota in: a, b** | the answer held none of the expected fields; these are its keys |
| **unreadable reply** | the answer was not JSON |
| **stale** | the reading is older than five minutes |

A failed run says why after **unavailable**: it did not finish, timed out, had
its output truncated, or exited non-zero (with the first line of its error,
cleaned of terminal escapes and cut to 120 characters). Account emails are never
read or shown. On Windows the panel shows **not read on Windows yet**.

### Remote host quotas

Every other machine your sessions can run on gets its own block below the local
one, titled **⇅ <host>**; scroll the panel to reach the later ones.
The machines come from two places, one block per machine:

- each `mux/<name>` Fleet place (`mux/devbox` is reached as `ssh devbox`),
  except `local` and a place that makes a new machine per session;
- each Fleet in Thurbox's `[fleets]` settings reached over ssh
  (`transport = { ssh = "me@devbox" }`), whose destination wins over
  a place for the same machine.

Thurbox runs a mod's program on this machine only, so the panel reaches a
remote machine with a local `ssh -o BatchMode=yes -o ConnectTimeout=10 <host>`,
which reads your `~/.ssh/config` and never prompts. It sends the same probe
script as above to `sh -s` there, so each machine's own credentials are read
there, and the remote machine needs only `sh` and `curl`. A host
name holding anything but letters, digits, `.`, `_`, `-` and one `@` is never
put in a command; its block says **host name cannot be reached by ssh**.

```text
refresh action → run_forget(retired host keys)
  → run("quota",            machine = "local")  probe script
  → run("quota.host:<name>", machine = "local")  ssh <host> sh -s, one per host
  → cached answers (60-second TTL each) → pure render
```

Each refresh asks this machine and every host at once, each with its own
30-second timeout. Remote quota needs ssh, so on Windows each host block says so
instead, and a Windows host under Thurbox before Fleet says **not read on Windows
yet**.

Readings are never pooled: each
host's block shows only that host's report. Its title line ends in the host's
state, so a long list reads at a glance:

| State | Meaning |
| --- | --- |
| **ok** | a fresh report; its gauges follow |
| **checking** | the first answer is still on its way |
| **offline** | ssh could not connect (exit 255) or no answer within the timeout |
| **auth needed** | reachable, but every provider answered 401 or 403 |
| **stale · 3h old** | the host's report is older than five minutes |
| **error** | the probe failed or printed something unreadable |

A host that is not ok takes one line under its title, saying why, and holds up
none of the others. A host that answered once keeps its last gauges when it
drops off, as **offline · 12m old**. When a host leaves Fleet or `[fleets]`, the
next refresh forgets its answer and any queued request.
A command already running on a host is not cancelled; Thurbox's own timeout and
concurrency limits bound it.

On Thurbox before Fleet, which publishes no Fleets, each host in its `hosts.toml`
is read through Thurbox's own SSH/WSL transport (`machine = "host:<name>"`)
instead, with the same probe script.

Remote hosts need **Thurbox 2.66.0 or later**, which adds
`machine = "local"`, `machine = "host:<name>"` and `run_forget`
([#1547](https://github.com/Thurbeen/thurbox/pull/1547)). Older Thurbox keeps the previous behaviour: local accounts are read
in the selected session when it is local, otherwise in the first local one,
**needs a local session** is shown when there is none, and each host block says
**host quota API unavailable**.

Remove the scheduler with `thurbox-cli extension uninstall info-panel-refresh`;
remove the pane with `thurbox-cli mod remove info_panel` and remove the layout
entry. Mod updates use `thurbox-cli mod update`.

## Other readouts

| Section | Source |
| --- | --- |
| Session header, agent, parent, host, place, activity and signal | selected session snapshot |
| `repo`, `base`, `diff` and `sync` | session directories and git snapshot |
| The session's own `cpu` and `mem` | `metrics.sessions[id]` |
| Agent `ctx`, `cost`, `time`, `tokens` and lines tiles | optional agent statusline metrics |
| Machine `cpu` and `mem` tiles | `metrics.system` |
| Enabled automations and schedules | `thurbox.automations` |

The place names the place the session runs on in the wording of Thurbox's
place picker: **this machine (herdr)** for a runtime's local place, **a mux
place** for another one. It reads `session.place`, published since Thurbox
**3.26.0**; on an older Thurbox it is omitted. Until the session's Fleet
has listed its places, the card shows the place's own name, such as `herdr/local`.

Absent metrics are omitted. Process CPU can exceed one core, so it is a plain
percentage rather than a capped gauge. The old agent/host-specific usage section
is replaced by the account quota card. All widths are measured with Thurbox's
injected `text` API, including wrapping and truncation.

## Development

```sh
bash scripts/check.sh
```

The gate bootstraps an isolated release interface under `.cache/`, runs StyLua,
Selene and rumdl, renders fixtures at wide/compact widths, sweeps the preview
scenarios and drives a real TUI with tmux. It needs Python 3, Node.js, Lua 5.4 or later,
Thurbox and those tools on PATH. Tests never grant a capability or change the
live interface. JSON fixtures cover several providers, two accounts, individual
session/weekly/model windows,
unavailable, untrusted and stale readings; render tests cover 28, 44 and 80 columns and forbid worker
requests from drawing. `tests/snapshots/` pins the QUOTA card at 50 and 30 columns
(`lua tests/snapshot.lua .cache/check/ui --update` rewrites them), and
`tests/format.lua` pins the duration format at its boundaries.
`tests/look.lua` checks the cards and tiles, one line per quota window, that
everything fits a 38x61 column, the border hint and what steps aside for the
modeline; `tests/look.py` checks the same in a real TUI, with the palette's
action list.
Native Windows CI installs and checks the same mod.
A separate CI job installs, inspects and uninstalls the companion extension on
Thurbox 2.51.7, its own floor (`python3 tests/extension-smoke.py`); Thurbox 3
has no extensions.

`demo/record.sh` records the demo from the working tree into `.demo/`, which
git ignores. Media is never committed: it goes up as release assets.

With `INFO_PANEL_CORE_BIN` naming a directory holding a `thurbox` and
`thurbox-cli` of 2.66.0 or later, the gate also runs
`tests/remote-smoke.py`: a disposable HOME, profile and tmux socket, five
`hosts.toml` hosts with `share_sessions = false` behind a fake `ssh` and a fake
curl, and no sessions. It grants run through the TUI's own settings and
checks that local and remote readings stay distinct, that a slow host times out
without holding up the others, that offline, missing and unreadable hosts say so,
and that the 60-second TTL sends one command per host. Text and ANSI frames go to
`.cache/remote-smoke/`.

`thurbox.yml` is the release sandbox contract. Host scripts use
`dev/selene.toml`. For a plain-text preview:

```sh
lua dev/preview.lua .cache/check/ui 28 full
```

CI runs on pull requests. Renovate maintains pinned actions
with a seven-day release age. Versioned releases follow conventional commit
subjects (`feat:`, `fix:`, `docs:`); the release tag and `mod.toml` version must
agree. This change does not publish a release.

## Manual test

Install the PR revision in a disposable interface, place the column as above,
and run `thurbox-cli mod check`. Open Thurbox, press F2 and grant run in the
Interface tab. Use the refresh palette command: each provider you are logged in
to should show a gauge, percentage and reset countdown for every
window at 38 and 44 columns, with binding labels highlighted, or an honest
status word. At 28 columns each provider should sit above its windows, and every
window should still be listed. Install
the companion extension and leave the interface idle
across a minute boundary; its quota answer should refresh without switching
sessions. Hide Info with F2 and show it again. Resize the column to 28 and 44
columns and select a light and a dark theme in Settings: labels, bars and borders
should remain within the column. Run the disposable environment with a HOME
holding no credentials and refresh: the block should say **no configured
providers**. The GIF above
shows the mock-data visual path; live provider access requires your own grant.

For remote hosts, run Thurbox 2.66.0 or later (see
[Remote host quotas](#remote-host-quotas)) with one or more `hosts.toml` hosts
where you are logged in to a provider, and use the refresh palette command with no session
open: each host should get its own **⇅ <host>** card with
its own readings, beside the local block. An unreachable host should say
**offline** and why, while the others still show gauges. With four or more
hosts, scroll down: the fourth host's block is there too. Remove a host from
`hosts.toml` and restart Thurbox: its block disappears. On a Thurbox release
before 2.66.0, each host block says **host quota API unavailable** and
the local block behaves as before.

For scrolling, shrink the terminal or the column until the border shows
`▼`, scroll the wheel over the panel to the last card (the **cpu**/**mem**
tiles or **AUTOMATIONS**) and back to the first, then use **scroll the info panel down a
page** from the palette. Make the terminal tall again: the counts go away.

For the modeline hand-off, install the modeline: the cpu and mem tiles, the
cost tile, the model, the primary repository and the `+`/`−` numbers leave the
panel. Remove it and they
come back.

## License

MIT — see [LICENSE](LICENSE). The JSON decoder is adapted from
[thurbox-auto-continue](https://github.com/Thurbeen/thurbox-auto-continue) (MIT).
