#!/usr/bin/env python3
"""Render the Codex footer from the displayed thread's MCP snapshot."""
import json
import os
import subprocess
import sys
import time

URI = 'ui://dotfiles-statusline/footer'
TOOL = {'name': 'statusline', 'title': 'Dotfiles status line',
        'description': 'Show context and subscription limits.',
        'inputSchema': {'type': 'object', 'properties': {}},
        '_meta': {'openai/ui': {'entrypoints': [{'type': 'statusline', 'resourceUri': URI}]}}}


def countdown(timestamp):
    if timestamp is None:
        return ''
    seconds = max(0, int(timestamp - time.time()))
    if seconds >= 86400:
        return f'{seconds // 86400}d{seconds % 86400 // 3600}h'
    if seconds >= 3600:
        return f'{seconds // 3600}h{seconds % 3600 // 60}m'
    return f'{seconds // 60}m' if seconds else 'now'


def render(state):
    thread = state.get('thread') or {}
    model = thread.get('model') or {}
    name = model.get('display_name') or 'Codex'
    effort = model.get('reasoning_level')
    items = [(name + (f' ({effort})' if effort else ''), 'status-model')]
    cwd = (thread.get('workspace') or {}).get('cwd')
    if cwd:
        home = os.path.expanduser('~')
        path = '~' + cwd[len(home):] if cwd == home or cwd.startswith(home + '/') else cwd
        try:
            branch = subprocess.run(['git', '-C', cwd, '--no-optional-locks', 'branch', '--show-current'],
                                    capture_output=True, text=True, timeout=0.2, check=False).stdout.strip()
        except (OSError, subprocess.TimeoutExpired):
            branch = ''
        items.append((path + (f' ({branch})' if branch else ''), 'status-path'))
    context = (thread.get('usage') or {}).get('context') or {}
    if context.get('used_percentage') is not None:
        items.append((f"Ctx {context['used_percentage']:.0f}%", 'status-usage'))
    limits = (state.get('account') or {}).get('rate_limits') or []
    limit = next((entry for entry in limits if entry.get('limit_id') == 'codex'), None)
    if limit is None and len(limits) == 1:
        limit = limits[0]
    quotas = []
    if limit:
        for label, key in [('5h', 'primary_limit'), ('W', 'secondary_limit')]:
            window = limit.get(key)
            if window and window.get('used_percent') is not None:
                remaining = max(0, min(100, 100 - window['used_percent']))
                reset = countdown(window.get('resets_at'))
                quotas.append(f'{label} {remaining:.0f}%' + (f' ({reset})' if reset else ''))
    if quotas:
        items.append(('Left: ' + ' '.join(quotas), 'status-limit'))
    return {'type': 'row', 'props': {'gap': 2, 'wrap': 'nowrap'}, 'children': [
        {'type': 'text', 'props': {'color': color}, 'children': [text]} for text, color in items]}


def respond(method, params):
    if method == 'initialize':
        return {'protocolVersion': '2025-06-18', 'capabilities': {'tools': {}, 'resources': {}},
                'serverInfo': {'name': 'dotfiles-statusline', 'version': '1.0'}}
    if method == 'ping': return {}
    if method == 'tools/list': return {'tools': [TOOL]}
    if method == 'tools/call' and params.get('name') == TOOL['name']:
        return {'content': [{'type': 'text', 'text': URI}]}
    if method == 'resources/list':
        return {'resources': [{'name': 'footer', 'uri': URI, 'mimeType': 'application/json'}]}
    if method == 'resources/templates/list': return {'resourceTemplates': []}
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
        response = {'jsonrpc': '2.0', 'id': request['id'],
                    'result': respond(request['method'], request.get('params') or {})}
    except (ValueError, KeyError, TypeError) as error:
        response = {'jsonrpc': '2.0', 'id': request.get('id') if isinstance(request, dict) else None,
                    'error': {'code': -32602, 'message': str(error)}}
    print(json.dumps(response), flush=True)
