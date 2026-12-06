"""End-to-end: the panel's look and its place among the look mods, in a real TUI."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time

MODELINE_STUB = '''return {
  name = "modeline",
  slot = "modeline",
  strip = true,
  pure = true,
  render = function()
    return { type = "text", text = "MODELINE-STUB" }
  end,
}
'''

source = Path('.cache/check').resolve()
cache = Path.home()/'.cache'
cache.mkdir(exist_ok=True)


def launch(root, ui):
    env = {k: v for k, v in os.environ.items() if not k.startswith('FLEET_')}
    env.update(HOME=str(root), THURBOX_UI_DIR=str(ui),
               THURBOX_CONFIG_DIR=str(root/'config'), THURBOX_DATA_DIR=str(root/'data'))
    (root/'config').mkdir(exist_ok=True)
    return env


def tmux(env, socket, *args, check=True):
    return subprocess.run(['tmux', '-S', socket, *args], env=env, check=check,
                          text=True, capture_output=True).stdout


def screen_once(root, ui, ready, name):
    env = launch(root, ui)
    socket = str(root/f'{name}.sock')
    try:
        tmux(env, socket, 'new-session', '-d', '-s', 'look', '-x', '160', '-y', '50', 'thurbox')
        screen = ''
        for _ in range(80):
            screen = tmux(env, socket, 'capture-pane', '-p', '-t', 'look')
            if ready(screen):
                break
            time.sleep(.1)
        cli = lambda *a: subprocess.run(['thurbox-cli', *a], env=env, check=True, text=True,
                                        capture_output=True).stdout
        instance = json.loads(cli('ui', 'instances', '--json'))['instances'][0]['id']
        actions = json.loads(cli('ui', '--instance', instance, 'actions', '--json'))
        tmux(env, socket, 'send-keys', '-t', 'look', 'C-q')
        return screen, json.dumps(actions)
    finally:
        tmux(env, socket, 'kill-server', check=False)


with tempfile.TemporaryDirectory(prefix='info-look-', dir=cache) as scratch:
    root = Path(scratch)
    shutil.copytree(source/'data', root/'data')
    ui = root/'ui'
    shutil.copytree(source/'ui', ui)
    layout = ui/'layout.lua'
    layout.write_text(layout.read_text().replace('slot = "info", len = 44', 'slot = "info", len = 38'))

    screen, actions = screen_once(root, ui, lambda s: '╭ QUOTA' in s and '╭ cpu' in s, 'alone')
    assert re.search(r'╭ QUOTA ─', screen), 'quota is a framed card\n' + screen
    assert re.search(r'╭ cpu ─+╮╭ mem ─', screen), 'machine load as two tiles side by side\n' + screen
    assert re.search(r'│ no session selected', screen), 'empty state inside the panel\n' + screen
    assert re.search(r'╰.*F2 hide', screen), 'key hint on the bottom border\n' + screen
    assert '▼' not in screen.split('╰ F2 hide')[1].split('╯')[0], 'panel needed scrolling\n' + screen
    for action in ('info.toggle', 'info.quota.refresh', 'info.scroll.down', 'info.scroll.up'):
        assert action in actions, action + ' missing from the palette actions'
    assert 'show or hide the info panel' in actions, actions

    (ui/'mods'/'88_modeline.lua').write_text(MODELINE_STUB)
    screen, _ = screen_once(root, ui, lambda s: 'MODELINE-STUB' in s and '╭ QUOTA' in s, 'beside-modeline')
    assert 'MODELINE-STUB' in screen, screen
    assert '╭ QUOTA' in screen, 'quota stays beside a modeline\n' + screen
    assert '╭ cpu' not in screen, 'the modeline shows machine load\n' + screen
print('Look e2e passed: cards, tiles, hint, palette actions, modeline hand-off')
