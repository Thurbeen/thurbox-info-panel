# thurbox-info-panel

Session, git, agent, account quota and system readouts beside the terminal in
[Thurbox](https://github.com/Thurbeen/thurbox), drawn as framed cards that fit a
38-column column. Linux, macOS and native Windows use the same Lua pane and
platform shell worker.

![The info panel beside the session tree in thurbox 3.38, Doom theme: framed cards for the selected session, its agent's context, cost and tokens, one quota line per window and the machine's CPU and memory, all within 38 columns; the selection steps through three sessions and F2 hides the panel and shows it again](https://github.com/Thurbeen/thurbox-info-panel/releases/download/v0.4.0/demo.gif)

The recording is thurbox and Fleet 3.38.0 with a throwaway HOME, Fleet's fake
runtime and mock quota and agent numbers, so no agent runs and no credential is
read. The release also has an [MP4](https://github.com/Thurbeen/thurbox-info-panel/releases/download/v0.4.0/demo.mp4), a [still](https://github.com/Thurbeen/thurbox-info-panel/releases/download/v0.4.0/screenshot.png) and a
[capture beside the modeline](https://github.com/Thurbeen/thurbox-info-panel/releases/download/v0.4.0/modeline.gif). `demo/record.sh` makes them
(`NAME=modeline MODELINE=<modeline checkout> demo/record.sh` for the last).

## What it shows

The panel is a stack of cards in the visual language of the other thurbox look
mods ([status-cards](https://github.com/Thurbeen/thurbox-status-cards),
[modeline](https://github.com/Thurbeen/thurbox-modeline),
[mission-control](https://github.com/Thurbeen/thurbox-mission-control)). At 38
columns all of it fits in 28 rows:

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

From top to bottom:

- **Session card.** The title is the selected session's state glyph and name in
  the state's colour, as the session tree draws them, with the state on the
  right. Inside: agent and place, model and agent version, parent session,
  host, repositories with the branch, base branch, diff (`+`/`−` lines, files,
  untracked, ahead and behind), the session's own CPU and memory, and what the
  session is doing or waiting on.
- **Agent tiles**, when the agent reports statusline metrics: `ctx` (context
  used, a gauge and the window size), `cost` (cost and time) and `tokens` (in
  and out, and the lines the agent changed).
- **QUOTA card.** One line per window: provider, window, gauge, percentage left
  and time to reset. The border names the lowest window at 40% or less, as in
  `low codex 25%`. See [Account quotas](#account-quotas).
- **Host cards.** Each remote machine gets its own quota card, titled
  `⇅ <host>`, with its state on the border. See
  [Remote host quotas](#remote-host-quotas).
- **cpu and mem tiles** for the whole machine.
- **AUTOMATIONS card** with up to five enabled automations, their last outcome
  and schedule, when there are any.

Context, CPU and memory gauges turn to the warning colour at 70% and to the
danger colour at 90%, like the modeline's. Quota gauges colour what is left:
good above 40%, warning down to 15%, danger below. Absent metrics are left out.

Wider columns show longer labels and whole reset times (`1d 5h`). Below about 34
columns each provider sits on its own line above its windows. Every width is
measured with Thurbox's `text` API, wrapping and truncation included.

### Beside the modeline

With the [modeline](https://github.com/Thurbeen/thurbox-modeline) installed,
the panel leaves out what the modeline row already shows:

| Steps aside | Stays in the panel |
| --- | --- |
| the primary repository and branch | further repositories and the base branch |
| `+`/`−` lines, files, ahead and behind | untracked files |
| the model | the agent version |
| the cost tile (a `time` tile takes its place) | the ctx and tokens tiles |
| the cpu and mem tiles | the session's own CPU and memory |

The place, the activity and signal, and every quota card stay: the modeline
shows none of them. A modeline that failed to load hides nothing. Remove the
modeline and the panel shows everything again.

On a narrow terminal the modeline drops whole facts, machine load and cost
first. The panel does not know what it dropped, so those facts are then on
neither. Widen the terminal, or remove the modeline, to see them.

## Install

Requires Thurbox **3.38.0 or later**.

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

Run `thurbox-cli mod check`, then press **F2** or click **info**: the column
starts hidden. The panel follows the selected session. It is a readout and never
takes keyboard focus.

**Grant run once** so it can read quotas: `Ctrl+,` → `]` (Interface) → select
the info-panel file → `t`. Until then the QUOTA card says **trust run in
Interface settings** and the panel runs nothing.

Update with `thurbox-cli mod update`. Remove with
`thurbox-cli mod remove info_panel`, then delete the layout entry.

## Keys and palette actions

The panel takes one global key, **F2**, and no pane keys. Every action is in the
command palette: **^P** (thurbox's **Commands**), or **ctrl+space** with the
command-palette mod, whose keys view lists F2 too.

| Action | Palette entry | Key |
| --- | --- | --- |
| `info.toggle` | show or hide the info panel | F2 |
| `info.quota.refresh` | refresh account quotas on all hosts | |
| `info.scroll.down` | scroll the info panel down a page | |
| `info.scroll.up` | scroll the info panel up a page | |

Bind the scroll actions in `ui.json` bindings if you want keys for them.

When the column is too short, the whole panel scrolls: one row per wheel tick
over it, or a page at a time from the palette. The border counts the rows above
(`▲ 3`, top right) and below (`▼ 4`, bottom right), and shows the F2 hint at the
bottom left. A card cut by the top edge draws its rows without its frame. The
position is kept within what fits after a resize or a refresh.

## Account quotas

The panel reads each provider's quota itself, with `curl` and the credentials
the provider's own tools already saved; nothing else needs installing. It asks
when the interface loads, when a session is created, on F2 and on **refresh
account quotas on all hosts**. Each answer is kept for 60 seconds. A pending
answer shows **loading**.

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

Pi's store is `${PI_CODING_AGENT_DIR:-~/.pi/agent}/auth.json`. A key that starts
with `!` or holds `$` is a command or a variable for Pi to expand, so the panel
skips it. A balance with no window (DeepSeek, a MiniMax balance key, Command
Code's credits, an OpenRouter key with no spend cap) shows beside the provider's
name, as in `deepseek  12.34 USD left`.

Alibaba and Higgsfield have no credential the panel can see: their CLI is the
account, so without `bl` or `higgsfield` on `PATH` the provider is left out.
Higgsfield's credits show as a percentage only when the transaction page holds
one subscription grant and the balance matches it minus the spending since;
otherwise the line shows the balance, as in `higgsfield  150.5 credits`.

Muse's endpoint mints a model API key with every answer. The probe rebuilds the
answer from its usage numbers alone, so the key never leaves the script, and
keeps that rebuilt answer in `${XDG_CACHE_HOME:-~/.cache}/thurbox-info-panel/muse`
for 300 seconds. A refresh inside that time replays it without a request.

Thurbox runs the panel's program with `sh -c`. The program is one POSIX sh
script, `lib/probe.lua`: it finds each credential, asks every provider at once
and prints one framed answer per provider, which Lua reads. A token goes to curl
only on its standard input (`curl -K -`), never as an argument, and never reaches
the panel. The script never refreshes a credential: an expired one reads
**auth needed** until the provider's own tool renews it.

```text
refresh (load, new session, F2, palette)
  → run(probe script) in the background, 60-second TTL, 30-second timeout
  → @@<provider> <status> frames → Lua mapping → pure render
```

Nothing is polled, launched or fetched in `render`. Frames are decoded only when
their contents or result change, or the snapshot crosses a minute boundary.

The QUOTA card at 50 columns (`tests/snapshots/quota-50.txt`):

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

Session, week and model windows stay separate, in the provider's order; nothing
is summed. The labels of the windows with the least left are in the bold accent.
Labels are shortened (`wk`, `wkly`, `5h`, `prem int`, `Gem`) to keep one line
per window, and gauges start and numbers end in one column.

Times are countdowns and ages in the two largest units, floored (`<1m`, `45m`,
`5h`, `23h 59m`, `1d 5h`, `10d`, from a hundred days only `144d`, `now` once
due). At 38 columns a countdown shows its largest unit (`1d`). A reset given
only as text is shown under its window. The reading's age appears on the border
once it is over 90 seconds old.

A provider with no credential on the machine is left out, as is Antigravity when
its language server is not running. Otherwise its line says what went wrong:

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
cleaned of terminal escapes and cut to 120 characters). With no provider set up,
the card says **no configured providers**. Account emails are never read or
shown. On Windows the panel shows **not read on Windows yet**.

### Remote host quotas

Every other machine your sessions can run on gets its own card under QUOTA,
titled **⇅ <host>**:

- each `mux/<name>` Fleet place (`mux/devbox` is reached as `ssh devbox`),
  except `local` and a place that makes a new machine per session;
- each Fleet in Thurbox's `[fleets]` settings reached over ssh
  (`transport = { ssh = "me@devbox" }`), whose destination wins over a place
  for the same machine.

Thurbox runs a mod's program on this machine only, so the panel reaches a remote
machine with a local `ssh -o BatchMode=yes -o ConnectTimeout=10 <host>`, which
reads your `~/.ssh/config` and never prompts. It sends the same probe script to
`sh -s` there, so each machine's own credentials are read there; the remote
machine needs only `sh` and `curl`. A host name holding anything but letters,
digits, `.`, `_`, `-` and one `@` is never put in a command; its card says
**host name cannot be reached by ssh**.

```text
refresh → run_forget(retired host keys)
  → run("quota",             machine = "local")  probe script
  → run("quota.host:<name>", machine = "local")  ssh <host> sh -s, one per host
  → cached answers (60-second TTL each) → pure render
```

Every host is asked at once, each with its own 30-second timeout. Readings are
never pooled: a host's card shows only that host's report, and its border shows
the host's state (on a narrow column, the first line inside):

| State | Meaning |
| --- | --- |
| **ok** | a fresh report; its gauges follow |
| **checking** | the first answer is still on its way |
| **offline** | ssh could not connect (exit 255) or no answer within the timeout |
| **auth needed** | reachable, but every provider answered 401 or 403 |
| **stale · 3h old** | the host's report is older than five minutes |
| **error** | the probe failed or printed something unreadable |

A host that is not ok gets one line saying why and holds up none of the others.
A host that answered once keeps its last gauges when it drops off, as
**offline · 12m old**. When a host leaves Fleet or `[fleets]`, the next refresh
forgets its answer and any queued request; a command already running is bounded
by Thurbox's own timeout. Remote quota needs ssh, so on Windows each host card
says so instead.

## Sources

| Readout | Source |
| --- | --- |
| Session card: name, state, agent, parent, host, place, activity, signal | the selected session |
| Repositories, base branch and diff | the session's directories and git snapshot |
| The session's own CPU and memory | `metrics.sessions[id]` |
| ctx, cost, time and tokens tiles | the agent's statusline metrics |
| cpu and mem tiles | `metrics.system` |
| AUTOMATIONS card | `thurbox.automations` |

The place is named as Thurbox's place picker names it: **this machine (herdr)**
for a runtime's local place, **a mux place** for another one. Until the
session's Fleet has listed its places, the card shows the place's own name, such
as `herdr/local`. Process CPU can exceed one core, so it is a plain percentage
rather than a gauge.

## Development

```sh
bash scripts/check.sh
```

The gate bootstraps an isolated release interface under `.cache/`, runs StyLua,
Selene and rumdl, renders fixtures from 19 to 80 columns, sweeps the preview
scenarios and drives a real TUI with tmux. It needs Python 3, Node.js, Lua 5.4
or later, Thurbox and those tools on `PATH`. Tests never grant a capability or
change the live interface.

- `tests/look.lua` and `tests/look.py` check the cards and tiles, one line per
  quota window, that everything fits a 38x61 column, the F2 hint, the palette
  actions and what steps aside for the modeline.
- `tests/scroll.lua` checks that the wheel and palette paging reach every line
  at 28 to 44 columns and 3 to 14 rows, and that no frame overflows.
- `tests/snapshots/` pins the QUOTA card at 50 and 30 columns
  (`lua tests/snapshot.lua .cache/check/ui --update` rewrites them), and
  `tests/format.lua` pins the duration format at its boundaries.
- Native Windows CI installs and checks the same mod.

With `INFO_PANEL_CORE_BIN` naming a directory holding a `thurbox` and
`thurbox-cli`, the gate also runs `tests/remote-smoke.py`. It puts five hosts
behind a fake `ssh` and a fake curl in a disposable HOME. It checks that local and remote
readings stay distinct, that a slow host times out without holding up the
others, that offline, missing and unreadable hosts say so, and that the 60-second
TTL sends one command per host.

The `extension/` directory holds a once-a-minute refresh for Thurbox 2, which a
separate CI job checks on Thurbox 2.51.7. Thurbox 3 has no extensions, so it
does not apply to this release.

`demo/record.sh` records the demo from the working tree into `.demo/`, which git
ignores. Media is never committed: it goes up as release assets.
`lua dev/preview.lua .cache/check/ui 38 full` prints a plain-text preview.

CI runs on pull requests; Renovate keeps the pinned actions current, with a
seven-day release age. Releases follow conventional commit subjects, and the
release tag matches the `mod.toml` version.

## Manual test

Install a revision in a disposable interface, place the column as above, run
`thurbox-cli mod check`, open Thurbox, press F2 and grant run.

- Refresh from the palette: each provider you are logged in to shows a line
  with a gauge, percentage and reset for every window at 38 and 44 columns, or a
  state word. At 28 columns each provider sits above its windows.
- Resize the column between 28 and 44 and switch between a light and a dark
  theme: text, bars and borders stay inside the column.
- With a HOME holding no credentials, the QUOTA card says **no configured
  providers**.
- With a `mux/<name>` place or an ssh `[fleets]` entry, refresh with no session
  open: each host gets its own **⇅ <host>** card. An unreachable host says
  **offline** and why while the others keep their gauges.
- Shrink the terminal until the border shows `▼`, wheel down to the last card
  and back, then page with **scroll the info panel down a page**. Make it tall
  again: the counts go away.
- Install the modeline: the cpu and mem tiles, the cost tile, the model, the
  primary repository and the `+`/`−` numbers leave the panel. Remove it and
  they come back.

## License

MIT — see [LICENSE](LICENSE). The JSON decoder is adapted from
[thurbox-auto-continue](https://github.com/Thurbeen/thurbox-auto-continue) (MIT).
