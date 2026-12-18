#!/usr/bin/env python3
"""Shared footer for Claude Code, Codex, Antigravity CLI, and Pi."""
from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from time import time
import unicodedata

sys.dont_write_bytecode = True
from agent_turns import (agy_summary, claude_summary, codex_summary, number, pi_summary,
                         record_agy_event, record_claude_stop, timestamp)


URI = 'ui://dotfiles-statusline/footer'
TOOL = {
    'name': 'statusline',
    'title': 'Dotfiles status line',
    'description': 'Show directory, context, quota, model, and last turn.',
    'inputSchema': {'type': 'object', 'properties': {}},
    '_meta': {'openai/ui': {'entrypoints': [{'type': 'statusline', 'resourceUri': URI}]}},
}
COLORS = {'blue': 34, 'green': 32, 'cyan': 36, 'yellow': 33, 'magenta': 35, 'red': 31, 'dim': 2}


@dataclass
class Footer:
    path: str
    branch: str
    context: float | None
    quota: dict
    model: str
    effort: str = ''
    completed: str | None = None


def percent(remaining, used):
    remaining = number(remaining)
    used = number(used)
    if remaining is not None and remaining >= 0:
        return remaining
    return 100 - used if used is not None and used >= 0 else None


def countdown(seconds):
    if seconds is None:
        return ''
    seconds = int(seconds)
    if seconds <= 0:
        return 'now'
    if seconds >= 86400:
        return f'{seconds // 86400}d{seconds % 86400 // 3600}h'
    if seconds >= 3600:
        return f'{seconds // 3600}h{seconds % 3600 // 60}m'
    return f'{seconds // 60}m'


def reset_at(epoch):
    epoch = timestamp(epoch)
    return epoch - time() if epoch and epoch > 0 else None


def shorten_home(path):
    if not path:
        return '—'
    home = os.path.expanduser('~')
    return '~' + path[len(home):] if path == home or path.startswith(home + '/') else path


def git_branch(cwd):
    if not cwd:
        return ''
    for args in (('branch', '--show-current'), ('rev-parse', '--short', 'HEAD')):
        try:
            result = subprocess.run(['git', '--no-optional-locks', '-C', cwd, *args],
                                    capture_output=True, text=True, timeout=0.15)
        except (OSError, subprocess.TimeoutExpired):
            return ''
        if result.returncode:
            return ''
        if result.stdout.strip():
            return result.stdout.strip()
    return ''


def quota_windows(source, fields, percent_key, reset_key):
    windows = {}
    for label, field in zip(('S', 'W'), fields):
        window = source.get(field) or {}
        windows[label] = (percent(None, window.get(percent_key)), reset_at(window.get(reset_key)))
    return windows


def claude_weekly(model, weekly):
    if not any(re.search(r'\bfable\b', model.get(key) or '', re.I) for key in ('id', 'display_name')):
        return weekly
    # Claude's /usage command caches the model-scoped counters in its local state.
    try:
        config = json.loads((Path.home() / '.claude.json').read_text())
    except (OSError, ValueError):
        return weekly
    cached = config.get('cachedUsageUtilization') or {}
    account = (config.get('oauthAccount') or {}).get('accountUuid')
    if account and cached.get('accountUuid') != account:
        return weekly
    usage = cached.get('utilization') or {}
    shares = {share.get('limit_index'): share for share in usage.get('weekly_scoped_shares') or []}
    for index, limit in enumerate(usage.get('limits') or []):
        model_scope = (limit.get('scope') or {}).get('model') or {}
        if limit.get('kind') != 'weekly_scoped' or (model_scope.get('display_name') or '').lower() != 'fable':
            continue
        reset = reset_at(limit.get('resets_at'))
        used = number(limit.get('percent_precise'))
        if used is None:
            used = number(limit.get('percent'))
        if reset is None or reset <= 0 or used is None:
            continue
        share = shares.get(index, {})
        allowance = number(share.get('allowance_percent_of_weekly'))
        consumed = number(share.get('used_percent_of_weekly'))
        if (weekly[0] is not None and allowance is not None and consumed is not None
                and weekly[0] < allowance - consumed):
            return weekly
        return (100 - used, reset)
    return weekly


def agy_quota(payload, display_name):
    model = (payload.get('model') or {}).get('id') or display_name
    model = model.lower()
    gemini = 'gemini' in model
    other_family = any(family in model for family in ('gpt', 'claude', 'opus', 'sonnet', 'haiku'))
    preferred = {}
    for name, bucket in (payload.get('quota') or {}).items():
        fraction = number(bucket.get('remaining_fraction'))
        if fraction is None or bucket.get('disabled'):
            continue
        key = name.lower().replace('_', '-')
        if re.search(r'(weekly|week|7-?d|seven.day)', key):
            label = 'W'
        elif re.search(r'(5-?h|five.hour|session|short)', key):
            label = 'S'
        else:
            continue
        key = re.sub(r'(weekly|week|7-?d|seven.day|5-?hours?|five.hours?|session|short)', '', key).strip('-')
        third_party = any(family in key for family in ('3p', 'third-party', 'claude', 'gpt'))
        if gemini and third_party or other_family and 'gemini' in key:
            continue
        score = 2 if (gemini and 'gemini' in key or other_family and third_party) else 1
        if ('flash' in model) != ('flash' in key) and 'flash' in key:
            continue
        if key and key in model:
            score += 1
        remaining = fraction * 100
        duration = number(bucket.get('reset_in_seconds'))
        if duration is None:
            duration = reset_at(bucket.get('reset_time'))
        # Untouched buckets can report an epoch-zero reset.
        if duration is not None and duration <= 0 and remaining >= 100:
            duration = None
        candidate = (score, -remaining)
        if label not in preferred or candidate > preferred[label][0]:
            preferred[label] = (candidate, (remaining, duration))
    return {label: selection[1] for label, selection in preferred.items()}


def adapt(agent, payload):
    if agent == 'codex':
        thread = payload.get('thread') or {}
        model = thread.get('model') or {}
        workspace = thread.get('workspace') or {}
        cwd = workspace.get('cwd')
        context = (thread.get('usage') or {}).get('context') or {}
        limits = (payload.get('account') or {}).get('rate_limits') or []
        quota = next((entry for entry in limits if entry.get('limit_id') == 'codex'), limits[0] if len(limits) == 1 else {})
        return Footer(shorten_home(cwd), git_branch(cwd),
                      percent(context.get('remaining_percentage'), context.get('used_percentage')),
                      quota_windows(quota, ('primary_limit', 'secondary_limit'), 'used_percent', 'resets_at'),
                      model.get('display_name') or model.get('id') or 'Codex',
                      model.get('reasoning_level') or '', codex_summary(thread))

    if agent == 'pi':
        model = payload.get('model') or {}
        name = model.get('display_name') or model.get('id') or 'Pi'
        cwd = (payload.get('workspace') or {}).get('current_dir') or payload.get('cwd')
        branch = payload.get('branch')
        if branch is None:
            branch = git_branch(cwd)
        context = payload.get('context_window') or {}
        remaining = percent(context.get('remaining_percentage'), context.get('used_percentage'))
        effort = model.get('effort') or ''
        return Footer(shorten_home(cwd), branch, remaining, {}, name, effort, pi_summary(payload))

    model = payload.get('model') or {}
    name = model.get('display_name') or model.get('id') or ('Claude' if agent == 'claude' else 'Antigravity')
    cwd = (payload.get('workspace') or {}).get('current_dir') or payload.get('cwd')
    context = payload.get('context_window') or {}
    remaining = percent(context.get('remaining_percentage'), context.get('used_percentage'))
    if agent == 'claude':
        quota = quota_windows(payload.get('rate_limits') or {}, ('five_hour', 'seven_day'), 'used_percentage', 'resets_at')
        quota['W'] = claude_weekly(model, quota['W'])
        effort = (payload.get('effort') or {}).get('level') or ''
        completed = claude_summary(payload)
    else:
        quota = agy_quota(payload, name)
        effort = model.get('effort') or ''
        completed = agy_summary(payload)
    return Footer(shorten_home(cwd), git_branch(cwd), remaining, quota, name, effort, completed)


def format_percent(value):
    return f'{max(0, min(100, value)):.0f}%' if value is not None else '—'


def groups(footer, path=None, branch=None, resets=True, model=None):
    path = footer.path if path is None else path
    branch = footer.branch if branch is None else branch
    name = footer.model if model is None else model
    directory = [(path, 'green')]
    if branch:
        directory.append((f' ({branch})', 'magenta'))
    quota = [('Quota:', None)]
    for label, color in (('S', 'yellow'), ('W', 'magenta')):
        value, duration = footer.quota.get(label, (None, None))
        reset = countdown(duration) if value is not None and resets else ''
        text = f' {label} {format_percent(value)}' + (f' ({reset})' if reset else '')
        quota.append((text, 'red' if value is not None and value <= 20 else color))
    model_parts = [(name, 'blue')]
    if footer.effort and f'({footer.effort.lower()})' not in footer.model.lower():
        model_parts.append((f' ({footer.effort})', 'cyan'))
    return [directory, [(f'Ctx: {format_percent(footer.context)}', 'cyan')], quota, model_parts]


def character_width(char):
    if unicodedata.category(char) in ('Mn', 'Cf', 'Me') or ord(char) < 32:
        return 0
    return 2 if unicodedata.east_asian_width(char) in ('F', 'W') else 1


def cells(text):
    return sum(map(character_width, text))


def clip(text, width, keep_end=False):
    if cells(text) <= width:
        return text
    if width <= 0:
        return ''
    if keep_end:
        return clip(text[::-1], width)[::-1]
    available = width - 1
    kept = []
    for char in text:
        length = character_width(char)
        if length > available:
            break
        kept.append(char)
        available -= length
    return ''.join(kept) + '…'


def colored(text, color):
    return f'\x1b[{COLORS[color]}m{text}\x1b[0m' if color else text


def fit_groups(footer, width):
    parts = groups(footer)
    length = sum(cells(text) for group in parts for text, _ in group)
    gaps = len(parts) - 1
    if length + 2 * gaps <= width:
        return parts
    # Preserve the checkout name and try to keep the branch and quota resets visible.
    path = footer.path.split('/')
    short = '/'.join([p[:1] for p in path[:-2]] + path[-2:]) if len(path) > 2 else footer.path
    parts = groups(footer, path=short)
    length = sum(cells(text) for group in parts for text, _ in group)
    if length + gaps <= width:
        return parts
    parts = groups(footer, path=short, resets=False)
    length = sum(cells(text) for group in parts for text, _ in group)
    for index, minimum, keep_end in ((0, 8, True), (3, 10, False), (0, 1, True), (3, 1, False), (2, 1, False)):
        if length + gaps <= width:
            break
        plain = ''.join(text for text, _ in parts[index])
        old_width = cells(plain)
        budget = min(old_width, max(minimum, old_width - (length + gaps - width)))
        if budget < old_width:
            parts[index] = [(clip(plain, budget, keep_end), parts[index][0][1])]
            length -= old_width - cells(parts[index][0][0])
    return parts


def format_ansi(footer, width):
    parts = fit_groups(footer, width)
    visible = sum(cells(text) for group in parts for text, _ in group)
    gaps = len(parts) - 1
    gap, remainder = divmod(max(gaps, width - visible), gaps)
    if visible + gaps > width:
        plain = ' '.join(''.join(text for text, _ in part) for part in parts)
        line = clip(plain, width)
    else:
        line = ''.join(((' ' * (gap + int(index <= remainder))) if index else '')
                       + ''.join(colored(text, color) for text, color in group)
                       for index, group in enumerate(parts))
    if footer.completed:
        line += '\n' + colored(clip(footer.completed, width), 'dim')
    return line


def render_codex(payload):
    footer = adapt('codex', payload)

    def text_node(text, color):
        return {'type': 'text', 'props': {'color': color} if color else {}, 'children': [text]}

    # Codex owns the available width and relayouts the row as the composer resizes.
    row = {'type': 'row', 'props': {'justify': 'between', 'gap': 2, 'wrap': 'nowrap'}, 'children': [
        {'type': 'row', 'props': {'gap': 1, 'wrap': 'nowrap'},
         'children': [text_node(text.lstrip(), color) for text, color in part]}
        for part in groups(footer)
    ]}
    if footer.completed:
        return {'type': 'col', 'props': {'gap': 0},
                'children': [row, text_node(footer.completed, 'status-metadata')]}
    return row


def respond(method, params):
    if method == 'initialize':
        return {'protocolVersion': '2025-06-18', 'capabilities': {'tools': {}, 'resources': {}},
                'serverInfo': {'name': 'dotfiles-statusline', 'version': '1.0'}}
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
        return {'contents': [{'uri': URI, 'mimeType': 'application/json', 'text': json.dumps(render_codex(state))}]}
    raise ValueError('Unknown method or resource')


def serve_codex():
    for line in sys.stdin:
        request = None
        try:
            request = json.loads(line)
            if 'id' not in request:
                continue
            result = respond(request['method'], request.get('params') or {})
            response = {'jsonrpc': '2.0', 'id': request['id'], 'result': result}
        except (ValueError, KeyError, TypeError, OSError) as error:
            response = {'jsonrpc': '2.0', 'id': request.get('id') if isinstance(request, dict) else None,
                        'error': {'code': -32602, 'message': str(error)}}
        print(json.dumps(response), flush=True)


def main(agent):
    if agent == 'codex':
        serve_codex()
        return
    payload = json.load(sys.stdin)
    if agent == 'claude-stop':
        record_claude_stop(payload)
    elif agent == 'agy-hook':
        record_agy_event(payload)
        print('{}')
    else:
        width = number(payload.get('terminal_width')) or number(os.environ.get('COLUMNS')) or 80
        budget = max(1, int(width)) if agent == 'pi' else max(1, int(width) - 4)
        print(format_ansi(adapt(agent, payload), budget))


if __name__ == '__main__':
    main(sys.argv[1])
