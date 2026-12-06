# thurbox-info-panel

A [thurbox](https://github.com/Thurbeen/thurbox) column of framed cards for the
selected session (state, place, git, agent context, cost and tokens), account
quotas on this machine and on remote hosts, CPU and memory, and automations.

![The info panel beside the session tree: framed cards for the selected session, its agent's context, cost and tokens, one quota line per window and the machine's CPU and memory, all within 38 columns; F2 hides the panel and shows it again](https://github.com/Thurbeen/thurbox-info-panel/releases/download/v0.4.0/demo.gif)

`demo/record.sh` records the demo with Fleet's fake runtime and mock numbers.

## Install

```sh
thurbox-cli mod install git+https://github.com/Thurbeen/thurbox-info-panel
```

Add its column in `layout.lua`, inside the `columns` block before the `center`
entry:

```lua
if panels.shown("info") and filled_or_unknown(ctx, "info") then
  columns[#columns + 1] = { slot = "info", pct = 15, min = 28, max = 44 }
end
```

Then check it:

```sh
thurbox-cli mod check
```

The column starts hidden: press F2 to show it. To read quotas, trust the pane
to run commands: Settings (`Ctrl+,`) → `]` → select the info-panel file → `t`.
Until then the QUOTA card says **trust run in Interface settings**.

`thurbox-cli mod update` fetches a newer version.

## Keys and palette actions

The panel never takes keyboard focus.

| Key | What it does |
| --- | --- |
| F2 | Show or hide the panel (global) |

| Palette entry | Action |
| --- | --- |
| show or hide the info panel | `info.toggle`, also on F2 |
| refresh account quotas on all hosts | `info.quota.refresh` |
| scroll the info panel down a page | `info.scroll.down` |
| scroll the info panel up a page | `info.scroll.up` |

Bind the scroll actions in `ui.json` if you want keys for them.

Mouse: click the **info** pill to show or hide the panel. When the column is
too short, the mouse wheel over it scrolls one row per tick; the border counts
the rows above (`▲ 3`) and below (`▼ 4`).

## Settings

None. The panel reads quotas with the credentials each provider's own tool
already saved.

### Account quotas

The panel asks for quotas when the interface loads, when a session is created,
on F2 and on **refresh account quotas on all hosts**. Each answer is kept for
60 seconds. It never refreshes an expired credential: log in again with the
provider's own tool. A provider with no credential is left out.

| Provider | Credential, first found wins |
| --- | --- |
| Claude | `CLAUDE_CODE_OAUTH_TOKEN`, `${CLAUDE_CONFIG_DIR:-~/.claude}/.credentials.json`, the macOS Keychain item |
| Codex | `${CODEX_HOME:-~/.codex}/auth.json` |
| Copilot | `~/.config/github-copilot/apps.json`, then the `github.com` token in gh's `hosts.yml` (only when gh's keyring is off) |
| Antigravity | the running language server |
| OpenCode Go | the `opencode-go`, then `opencode` entry of `${XDG_DATA_HOME:-~/.local/share}/opencode/auth.json` |
| MiniMax | `MINIMAX_API_KEY`, Pi's `minimax` entry, `${MMX_CONFIG_DIR:-~/.mmx}/config.json` |
| MiMo | `MIMO_API_KEY`, Pi's `xiaomi` and `xiaomi-token-plan-*` entries; MiMo has no quota API, so its line says **no quota API** |
| DeepSeek | `DEEPSEEK_API_KEY`, Pi's `deepseek` entry |
| OpenRouter | `OPENROUTER_API_KEY`, Pi's `openrouter` entry |
| ElevenLabs | `ELEVENLABS_API_KEY` |
| Command Code | Pi's `commandcode` entry, `COMMAND_CODE_API_KEY`, `COMMANDCODE_API_KEY`, `~/.commandcode/auth.json`, `~/.omp/agent/auth.json` |
| Cursor | the editor's `state.vscdb` (`$CURSOR_STATE_DB`, else under `~/.config/Cursor/User/globalStorage/`), read with `sqlite3`; then `${CURSOR_CLI_CONFIG:-~/.config/cursor/auth.json}` on Linux |
| Kimi | Pi's `kimi-coding` entry, then `${KIMI_CODE_HOME:-~/.kimi-code}/credentials/` |
| Devin | `WINDSURF_API_KEY`, then `${XDG_DATA_HOME:-~/.local/share}/devin/credentials.toml` |
| Alibaba | the `bl` CLI's login; needs `bl` on `PATH` |
| Higgsfield | the `higgsfield` CLI's login; needs `higgsfield` on `PATH` |
| Muse | `${XDG_CONFIG_HOME:-~/.config}/muse/auth.json`, then `META_API_KEY` |

Pi's store is `${PI_CODING_AGENT_DIR:-~/.pi/agent}/auth.json`. The panel skips
a key that starts with `!` or holds `$`.

A provider's line shows a state word instead of gauges when its read fails:
**auth needed** (401 or 403: log in again), **rate limited**, **curl not
found**, **sqlite3 not found**, **timed out**, **unreachable**, **http N**,
**unreadable reply** or **stale** (older than five minutes). With no provider
set up, the card says **no configured providers**.

### Remote hosts

Each other machine your sessions run on gets its own card, titled
**⇅ &lt;host&gt;**:

- each `mux/<name>` Fleet place, reached as `ssh <name>`, except `local` and a
  place that makes a new machine per session;
- each Fleet in thurbox's `[fleets]` settings reached over ssh.

The panel runs `ssh -o BatchMode=yes -o ConnectTimeout=10 <host>` from this
machine and reads that host's own credentials there. Set the host up in
`~/.ssh/config` with a key that needs no prompt; the host needs `sh` and
`curl`. A host card shows **offline** when ssh cannot connect, and **host name
cannot be reached by ssh** for a name with characters other than letters,
digits, `.`, `_`, `-` and one `@`.

## Remove

```sh
thurbox-cli mod remove git+https://github.com/Thurbeen/thurbox-info-panel
```

Then delete the `info` column from `layout.lua`.

## Requirements

- thurbox 3.38.0 or later.
- Capability `run`, to read account quotas with `curl` and remote hosts with
  `ssh`.
- Linux, macOS or Windows. On Windows the panel shows no quotas: the QUOTA card
  says **not read on Windows yet**, and each host card says remote quota needs
  thurbox on a POSIX machine.
- `sh` and `curl` for quotas; `sqlite3` for Cursor; `bl` for Alibaba;
  `higgsfield` for Higgsfield; `ssh` for remote hosts.

## Limits

- With the [modeline](https://github.com/Thurbeen/thurbox-modeline) installed,
  the panel leaves out what the modeline shows. On a narrow terminal, what the
  modeline drops is then on neither.

## Develop

- `bash scripts/check.sh` runs StyLua, Selene, rumdl, the Lua tests and a tmux
  smoke test. It needs Python 3, Node.js, Lua 5.4 or later, thurbox, tmux,
  StyLua, Selene and rumdl on `PATH`.
- `INFO_PANEL_CORE_BIN=<dir with thurbox and thurbox-cli>` makes the gate also
  run the remote-host smoke test.
- `lua dev/preview.lua .cache/check/ui 38 full` prints a plain-text preview.
- `extension/` is a once-a-minute refresh for thurbox 2 only.

## License

MIT — see [LICENSE](LICENSE). The JSON decoder is adapted from
[thurbox-auto-continue](https://github.com/Thurbeen/thurbox-auto-continue) (MIT).
