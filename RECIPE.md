# info-panel

A column of framed cards for the selected session, its agent, account quotas
on this machine and on remote hosts, CPU and memory, and automations.

## What you see

A pane in the `info` slot that never takes focus. It starts hidden: `F2` or
the **info** pill shows and hides it. The mouse wheel scrolls it when the
column is too short.

## Interface

- Reads: `store.selected` and `thurbox.sessions`, `.metrics`,
  `.automations`, `.hosts`, `.fleets`, `.runs`, `.registry`, `.theme`,
  `.platform` and `.taken_at_ms`. The events `interface.reloaded` and
  `session.created` refresh the quotas. Each provider's credential files and
  variables (the README's Account quotas table), and each `info.accounts`
  home's `.credentials.json` (claude) or `auth.json` (codex).
- Runs: `sh` with `curl` on this machine to read account quotas, `sqlite3`
  for Cursor, `bl` and `higgsfield` when present, and
  `ssh -o BatchMode=yes -o ConnectTimeout=10 <host>` for each remote host.
  It declares the `run` capability for that.
- Exposes: two settings, `info.lean` (boolean, default `false`) and
  `info.accounts` (text, default `""`: entries
  `<provider>:<name>=<absolute home>` separated by `;`, provider `claude` or
  `codex`). No `user.*` event and no file. `F2` shows and hides the
  column through thurbox's own `panels` store key.
- Keys: `f2` shows or hides the pane (global). Palette actions
  `info.toggle`, `info.quota.refresh`, `info.scroll.down` and
  `info.scroll.up`.

## Setup

1. Run `thurbox-cli mod check`.

2. If it reports the `info` slot as unplaced, add the column to `layout.lua`,
   inside the `columns` block before the `center` entry:

   ```lua
   if panels.shown("info") and filled_or_unknown(ctx, "info") then
     columns[#columns + 1] = { slot = "info", pct = 15, min = 28, max = 44 }
   end
   ```

3. If the user has extra Claude or Codex credential homes, ask for them and
   fill `info.accounts`, for example
   `claude:work=/home/me/.claude-work; codex:side=/home/me/.codex-side`. The
   home is the `CLAUDE_CONFIG_DIR` or `CODEX_HOME` of that login.

## Integration

If an installed mod provides `accounts`, read its recipe for where its
account names and credential homes live. Ask the user, then fill
`info.accounts` with one `<provider>:<name>=<absolute home>` entry per Claude
or Codex account, separated by `;`. The name holds only letters, digits, `.`,
`_` and `-`, at most 32, and is not `default`. The home is an absolute path of
letters, digits and `/._+@-`. Other providers and malformed entries are
ignored. Set it on the `info.accounts` row of the Settings modal
(`Ctrl+,`), or under `settings` in `ui.json` (`thurbox-cli config show`
prints its path) as `"info.accounts": "..."`. New lanes appear within a
minute, or at once after the palette's `info.quota.refresh`.

## Watch out

- The pane sends credentials to each provider's quota API over the network,
  and runs `ssh` to every remote host your sessions or Fleets use. Hosts need
  a key that needs no prompt, plus `sh` and `curl`.
- It never refreshes an expired credential: the line says **auth needed**
  and the user logs in again with the provider's tool.
- Extra homes are read on this machine only. A `claude:` home on macOS whose
  login lives only in the Keychain reads **logged out**.
- On Windows it shows no quotas.
- Another mod may claim `F2`. `mod check` names a clash.

## Remove

Remove the `info` column you added to `layout.lua`. This mod fills nothing
in another mod. If a mod that provides `accounts` is removed, clear the
`info.accounts` entries you filled from it.

## Done when

`thurbox-cli mod check` exits 0, `F2` shows the column, and its QUOTA card
lists a line for each provider with a credential.
