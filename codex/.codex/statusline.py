#!/usr/bin/env python3
"""Render the Codex footer to match Claude Code's status line and opencode's stopped-at row."""
from datetime import datetime
import glob
import json
import os
import subprocess
import sys
import time

URI = 'ui://dotfiles-statusline/footer'
TOOL = {
    'name': 'statusline',
    'title': 'Dotfiles status line',
    'description': 'Show model, path, branch, context, subscription limits, and turn-end timestamp.',
    'inputSchema': {'type': 'object', 'properties': {}},
    '_meta': {'openai/ui': {'entrypoints': [{'type': 'statusline', 'resourceUri': URI}]}},
}

ACTIVE_STATES = {'starting', 'working', 'thinking'}
_last_state = {}
_stopped_at = {}
_rollout_cache = {}


def fmt_tokens(n):
    if n >= 1_000_000:
        return f'{n / 1_000_000:.1f}M'
    if n >= 1_000:
        return f'{n / 1_000:.0f}k'
    return str(int(n))


def countdown(timestamp):
    if timestamp is None:
        return ''
    seconds = int(timestamp - time.time())
    if seconds <= 0:
        return 'now'
    if seconds >= 86400:
        return f'{seconds // 86400}d{seconds % 86400 // 3600}h'
    if seconds >= 3600:
        return f'{seconds // 3600}h{seconds % 3600 // 60}m'
    return f'{seconds // 60}m'


def format_stamp(epoch):
    dt = datetime.fromtimestamp(epoch)
    now = datetime.now()
    clock = dt.strftime('%H:%M')
    if dt.date() == now.date():
        return clock
    return dt.strftime('%Y-%m-%d %H:%M')


def rollout_mtime(thread_id):
    if not thread_id:
        return None
    cached = _rollout_cache.get(thread_id)
    if cached and os.path.isfile(cached):
        try:
            return os.path.getmtime(cached)
        except OSError:
            return None
    pattern = os.path.expanduser(f'~/.codex/sessions/*/*/*/rollout-*-{thread_id}.jsonl')
    matches = glob.glob(pattern)
    if matches:
        path = max(matches, key=lambda p: os.path.getmtime(p))
        _rollout_cache[thread_id] = path
        try:
            return os.path.getmtime(path)
        except OSError:
            return None
    return None


def track_stopped(thread_id, agent_state):
    if not thread_id:
        return None
    prev = _last_state.get(thread_id)
    _last_state[thread_id] = agent_state
    if agent_state in ACTIVE_STATES:
        return None
    if prev in ACTIVE_STATES:
        _stopped_at[thread_id] = time.time()
    elif thread_id not in _stopped_at:
        mtime = rollout_mtime(thread_id)
        if mtime is not None:
            _stopped_at[thread_id] = mtime
    return _stopped_at.get(thread_id)


def git_branch(cwd):
    try:
        out = subprocess.run(
            ['git', '-C', cwd, '--no-optional-locks', 'branch', '--show-current'],
            capture_output=True, text=True, timeout=0.2, check=False,
        ).stdout.strip()
        if out:
            return out
        return subprocess.run(
            ['git', '-C', cwd, '--no-optional-locks', 'rev-parse', '--short', 'HEAD'],
            capture_output=True, text=True, timeout=0.2, check=False,
        ).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return ''


def render(state):
    thread = state.get('thread') or {}
    model = thread.get('model') or {}
    name = model.get('display_name') or model.get('id') or 'Codex'
    effort = model.get('reasoning_level')

    children = []

    # 1. Model (blue) + effort (cyan)
    model_parts = [{'type': 'text', 'props': {'color': 'blue'}, 'children': [name]}]
    if effort and f'({effort.lower()})' not in name.lower():
        model_parts.append({'type': 'text', 'props': {'color': 'cyan'}, 'children': [f'({effort})']})
    children.append({'type': 'row', 'props': {'gap': 1, 'wrap': 'nowrap'}, 'children': model_parts})

    # 2. Path (green) + git branch (magenta)
    cwd = (thread.get('workspace') or {}).get('cwd')
    if cwd:
        home = os.path.expanduser('~')
        path = '~' + cwd[len(home):] if cwd == home or cwd.startswith(home + '/') else cwd
        branch = git_branch(cwd)
        path_parts = [{'type': 'text', 'props': {'color': 'green'}, 'children': [path]}]
        if branch:
            path_parts.append({'type': 'text', 'props': {'color': 'magenta'}, 'children': [f'({branch})']})
        children.append({'type': 'row', 'props': {'gap': 1, 'wrap': 'nowrap'}, 'children': path_parts})

    # 3. Context window usage (cyan)
    context = (thread.get('usage') or {}).get('context') or {}
    used_pct = context.get('used_percentage')
    if used_pct is not None:
        ctx_text = f'Ctx {used_pct:.0f}%'
        used_tokens = context.get('used_tokens')
        window_size = context.get('context_window_size')
        if used_tokens is not None and window_size:
            ctx_text += f' {fmt_tokens(used_tokens)}/{fmt_tokens(window_size)}'
        children.append({'type': 'text', 'props': {'color': 'cyan'}, 'children': [ctx_text]})

    # 4. Subscription limits: Left: S <pct>% (<reset>) W <pct>% (<reset>)
    limits = (state.get('account') or {}).get('rate_limits') or []
    limit = next((entry for entry in limits if entry.get('limit_id') == 'codex'), None)
    if limit is None and len(limits) == 1:
        limit = limits[0]
    if limit:
        limit_parts = []
        for label, key, base_color in [('S', 'primary_limit', 'yellow'), ('W', 'secondary_limit', 'magenta')]:
            window = limit.get(key)
            if window and window.get('used_percent') is not None:
                remaining = max(0, min(100, 100 - window['used_percent']))
                reset = countdown(window.get('resets_at'))
                text = f'{label} {remaining:.0f}%' + (f' ({reset})' if reset else '')
                color = 'red' if remaining <= 20 else base_color
                limit_parts.append({'type': 'text', 'props': {'color': color}, 'children': [text]})
        if limit_parts:
            children.append({
                'type': 'row',
                'props': {'gap': 1, 'wrap': 'nowrap'},
                'children': [{'type': 'text', 'children': ['Left:']}, *limit_parts],
            })

    metrics_row = {'type': 'row', 'props': {'justify': 'between', 'gap': 2, 'wrap': 'nowrap'}, 'children': children}

    # Optional row 2: dim "stopped at HH:MM" while idle
    agent_state = (thread.get('agent') or {}).get('state') or 'ready'
    stopped_epoch = track_stopped(thread.get('id'), agent_state)
    if stopped_epoch is None:
        return metrics_row

    stopped_row = {
        'type': 'text',
        'props': {'color': 'status-metadata'},
        'children': [f'stopped at {format_stamp(stopped_epoch)}'],
    }
    return {'type': 'col', 'props': {'gap': 0}, 'children': [metrics_row, stopped_row]}


def respond(method, params):
    if method == 'initialize':
        return {
            'protocolVersion': '2025-06-18',
            'capabilities': {'tools': {}, 'resources': {}},
            'serverInfo': {'name': 'dotfiles-statusline', 'version': '1.0'},
        }
    if method == 'ping':
        return {}
    if method == 'tools/list':
        return {'tools': [TOOL]}
    if method == 'tools/call' and params.get('name') == TOOL['name']:
        return {'content': [{'type': 'text', 'text': URI}]}
    if method == 'resources/list':
        return {'resources': [{'name': 'footer', 'uri': URI, 'mimeType': 'application/json'}]}
    if method == 'resources/templates/list':
        return {'resourceTemplates': []}
    if method == 'resources/read' and params.get('uri') == URI:
        state = (params.get('_meta') or {}).get('com.openai/codex-statusline-state') or {}
        return {'contents': [{'uri': URI, 'mimeType': 'application/json', 'text': json.dumps(render(state))}]}
    raise ValueError('Unknown method or resource')


for line in sys.stdin:
    request = None
    try:
        request = json.loads(line)
        if 'id' not in request:
            continue
        response = {
            'jsonrpc': '2.0',
            'id': request['id'],
            'result': respond(request['method'], request.get('params') or {}),
        }
    except (ValueError, KeyError, TypeError) as error:
        response = {
            'jsonrpc': '2.0',
            'id': request.get('id') if isinstance(request, dict) else None,
            'error': {'code': -32602, 'message': str(error)},
        }
    print(json.dumps(response), flush=True)
