# thurbox-info-panel

A [thurbox](https://github.com/Thurbeen/thurbox) column of framed cards for the
selected session (state, place, git, agent context, cost and tokens), account
quotas on this machine and on remote hosts, CPU and memory, and automations.

![The info panel beside the session tree: framed cards for the selected session, its agent's context, cost and tokens, one quota line per window and the machine's CPU and memory, all within 38 columns; F2 hides the panel and shows it again](https://github.com/Thurbeen/thurbox-info-panel/releases/download/v0.5.1/demo.gif)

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

The column starts hidden: press F2 to show it. The pane holds the `run`
capability it declares as soon as it loads, so quotas need no trust step.

`thurbox-cli mod update` fetches a newer version.

`RECIPE.md` tells the agent that installs the mod what it needs and offers.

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

Both are in Settings (`Ctrl+,`) → `]` (Interface), under the info pane, and are
kept in `~/.config/thurbox/ui.json` under `settings`.

| Setting | Default | What it does |
| --- | --- | --- |
| `info.lean` | `false` | Leaves out what a status line already shows: the cpu and mem tiles, the cost tile (a time tile takes its place), the model, the main repository, the `+`/`−` diff numbers with the file count, and `↑`/`↓` ahead and behind |
| `info.accounts` | `""` | Extra credential homes, one QUOTA lane each (see below) |

`info.accounts` holds entries separated by `;`, each
`<provider>:<name>=<absolute home>`:

```text
claude:work=/home/me/.claude-work; codex:side=/home/me/.codex-side
```

The home is the directory the provider's own variable names:
`CLAUDE_CONFIG_DIR` for `claude`, `CODEX_HOME` for `codex`. Only these two
providers take extra homes. Each entry becomes a lane right after the
provider's default lane, labelled `· <name>`, or `<provider> · <name>` below
about 34 columns and when the default has no credential. A home with no
credential reads **logged out**. An entry is ignored when the provider is
another one, the name is `default` or holds characters other than letters,
digits, `.`, `_` and `-` (at most 32), or the home is not an absolute path of
letters, digits and `/._+@-`. Extra homes are read on this machine only, never
on remote hosts. With the setting empty, the panel reads only the default
credentials.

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

## Interface

The panel knows no other mod. This is everything it reads and offers, for
anyone wiring it to something else.

Reads:

| Input | Shape |
| --- | --- |
| Setting `info.lean` | boolean, default `false` |
| Setting `info.accounts` | string, default `""`: `<provider>:<name>=<absolute home>` entries separated by `;`; `provider` is `claude` or `codex` |
| `store.selected` | the selected session id, which the panel follows |
| `thurbox.sessions`, `.metrics`, `.automations`, `.hosts`, `.fleets`, `.runs`, `.registry`, `.theme`, `.platform`, `.taken_at_ms` | thurbox's own snapshot |
| Credential files and variables | the table under [Account quotas](#account-quotas), plus each `info.accounts` home's `.credentials.json` (claude) or `auth.json` (codex) |

Offers:

| Output | Shape |
| --- | --- |
| Actions | `info.toggle`, `info.quota.refresh`, `info.scroll.down`, `info.scroll.up`, all in the command palette |
| Key | F2, global, runs `info.toggle` |
| Pill | **info**, runs `info.toggle` |

It writes no `store` key and exposes no file or CLI.

## Limits

- `info.lean` does not know what a status line actually shows: on a narrow
  terminal, a fact the status line dropped is then on neither.
- An extra `claude:` home is read from `<home>/.credentials.json` only. On
  macOS, a login kept only in the Keychain reads `logged out`.
- A change to `info.accounts` shows once the cached quota answer is a minute
  old.

## Develop

- `bash scripts/check.sh` runs `tests/independence.sh` (no other mod or quota
  CLI named, and an `## Interface` section kept), `tests/recipe.sh` (mod.toml's
  `[agent]` and `RECIPE.md` follow thurbox's recipe contract), `tests/media.sh` (no media
  committed, and `demo/record.sh` records in the Doom theme), StyLua, Selene,
  rumdl, the Lua tests and a tmux smoke test. It needs Python 3, Node.js, Lua
  5.4 or later, thurbox, tmux, StyLua, Selene and rumdl on `PATH`.
- `INFO_PANEL_CORE_BIN=<dir with thurbox and thurbox-cli>` makes the gate also
  run the remote-host smoke test.
- `lua dev/preview.lua .cache/check/ui 38 full` prints a plain-text preview.
- `node extension/refresh.mjs` runs `info.quota.refresh` in every running
  interface. `extension.toml` schedules it once a minute as a thurbox 2
  extension; thurbox 3 has no extensions, so this mod cannot use it.

## License

MIT. See [LICENSE](LICENSE).
