"""Read turn boundaries and estimate text generation rates without tool execution time."""
from collections import defaultdict
from contextlib import closing
from datetime import datetime
from functools import lru_cache
import json
import os
from pathlib import Path
import re
import sqlite3
from tempfile import NamedTemporaryFile
from time import time


def number(value):
    try:
        result = float(value)
        return result if float('-inf') < result < float('inf') else None
    except (TypeError, ValueError, OverflowError):
        return None


def timestamp(value):
    seconds = number(value)
    if seconds is not None:
        return seconds / 1000 if seconds > 10**12 else seconds
    if isinstance(value, str):
        try:
            return datetime.fromisoformat(value.replace('Z', '+00:00')).timestamp()
        except ValueError:
            pass
    return None


def records(path, limit=1024 * 1024):
    if not path:
        return
    try:
        with Path(path).expanduser().open('rb') as stream:
            end = stream.seek(0, os.SEEK_END)
            stream.seek(max(0, end - limit))
            if end > limit:
                stream.readline()
            for line in stream:
                try:
                    record = json.loads(line)
                except (ValueError, UnicodeError):
                    continue
                if isinstance(record, dict):
                    yield record
    except OSError:
        return


def state_path(agent, session):
    if not isinstance(session, str) or not re.fullmatch(r'[\w-]{1,100}', session):
        return None
    directory = Path(os.environ.get('XDG_STATE_HOME') or Path.home() / '.local/state')
    return directory / 'dotfiles' / 'agent-turns' / f'{agent}-{session}.json'


def read_state(path):
    try:
        return json.loads(path.read_text()) if path else {}
    except (OSError, ValueError):
        return {}


def save_state(path, state):
    if not path:
        return
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with NamedTemporaryFile(mode='w', dir=path.parent, delete=False) as output:
        json.dump(state, output)
        staged = Path(output.name)
    try:
        staged.replace(path)
    finally:
        staged.unlink(missing_ok=True)


def summary(ended, samples, wait_seconds=None):
    if ended is None:
        return None
    local = datetime.fromtimestamp(ended)
    clock = local.strftime('%H:%M:%S' if local.date() == datetime.now().date() else '%Y-%m-%d %H:%M:%S')
    result = f'Ended {clock}'
    if wait_seconds is not None:
        result += f' · {wait_seconds:.0f}s wait'
    if samples:
        tokens = sum(count for count, _ in samples)
        seconds = sum(duration for _, duration in samples)
        result += f' · ~{tokens / seconds:.0f} tok/s'
    return result


def record_claude_stop(payload):
    if payload.get('hook_event_name') != 'Stop':
        return
    prompt = payload.get('prompt_id')
    if prompt:
        save_state(state_path('claude', payload.get('session_id')), {'prompt': prompt, 'ended': time()})


def otel_events(path, event_name):
    for line in records(path, limit=4 * 1024 * 1024):
        for resource in line.get('resourceLogs', []):
            for scope in resource.get('scopeLogs', []):
                for event in scope.get('logRecords', []):
                    attrs = {a['key']: next(iter(a['value'].values()), None)
                             for a in event.get('attributes', [])}
                    if attrs.get('event.name') == event_name:
                        yield attrs


def claude_summary(payload):
    session = payload.get('session_id')
    prompt = payload.get('prompt_id')
    state = read_state(state_path('claude', session))
    if not prompt or state.get('prompt') != prompt:
        return None

    text_requests = set()
    mixed_requests = set()
    thinking_ms = defaultdict(float)
    thinking_tokens = {}
    for record in records(payload.get('transcript_path')):
        if record.get('type') != 'assistant' or record.get('isSidechain'):
            continue
        request = record.get('requestId')
        message = record.get('message') or {}
        blocks = message.get('content') or []
        usage = message.get('usage') or {}
        if usage:
            thinking_tokens[request] = number((usage.get('output_tokens_details') or {}).get('thinking_tokens')) or 0
        for block in blocks:
            kind = block.get('type')
            if kind == 'text' and block.get('text'):
                text_requests.add(request)
            elif kind == 'thinking' and number(record.get('thinkingDurationMs')) is not None:
                thinking_ms[request] += float(record['thinkingDurationMs'])
            elif kind != 'text':
                mixed_requests.add(request)

    samples = []
    if text_requests - mixed_requests:
        directory = Path(os.environ.get('OTEL_DIR') or Path.home() / '.local/state/otel')
        counted = set()
        for event in otel_events(directory / 'logs.jsonl', 'api_request'):
            request = event.get('request_id')
            if (not request or request not in text_requests or request in mixed_requests or request in counted
                    or event.get('session.id') != session or event.get('prompt.id') != prompt):
                continue
            duration, ttft, tokens = (number(event.get(key)) for key in ('duration_ms', 'ttft_ms', 'output_tokens'))
            if duration is None or ttft is None or not tokens:
                continue
            # Transcript usage is shared by the blocks in a response.
            usage = thinking_tokens.get(request, 0)
            elapsed = (duration - ttft - thinking_ms[request]) / 1000
            if elapsed > 0 and tokens > usage:
                samples.append((tokens - usage, elapsed))
                counted.add(request)
    return summary(state.get('ended'), samples)

def agy_transcript(path, session):
    if path:
        supplied = Path(path).expanduser()
        if supplied.is_file():
            return supplied
        cli = Path(str(supplied).replace('/.gemini/antigravity/', '/.gemini/antigravity-cli/'))
        if cli.is_file():
            return cli
    if state_path('agy', session):
        return (Path.home() / '.gemini/antigravity-cli/brain' / session
                / '.system_generated/logs/transcript.jsonl')
    return None


def record_agy_event(payload):
    session = payload.get('conversationId')
    if payload.get('rootConversationId') not in (None, '', session):
        return
    path = state_path('agy', session)
    event = payload.get('hookEventName')
    if event == 'PreInvocation' and path:
        path.unlink(missing_ok=True)
    elif event == 'Stop' and payload.get('fullyIdle') is not False:
        save_state(path, {'ended': time()})


def protobuf_varint(data, offset):
    value = 0
    for shift in range(0, 64, 7):
        if offset == len(data):
            break
        byte = data[offset]
        offset += 1
        value |= (byte & 127) << shift
        if byte < 128 and value < 1 << 64:
            return value, offset
    raise ValueError('Invalid protobuf varint')


def protobuf_fields(data):
    offset = 0
    while offset < len(data):
        tag, offset = protobuf_varint(data, offset)
        field, wire = divmod(tag, 8)
        if wire == 0:
            value, offset = protobuf_varint(data, offset)
        else:
            if wire == 2:
                size, offset = protobuf_varint(data, offset)
            elif wire in (1, 5):
                size = 8 if wire == 1 else 4
            else:
                raise ValueError('Unknown protobuf wire type')
            end = offset + size
            if end > len(data):
                raise ValueError('Truncated protobuf field')
            value, offset = data[offset:end], end
        yield field, value


def protobuf_duration(data):
    fields = dict(protobuf_fields(data))
    seconds = fields.get(1, 0)
    nanos = fields.get(2, 0)
    if not (isinstance(seconds, int) and seconds < 1 << 63
            and isinstance(nanos, int) and nanos < 1_000_000_000):
        raise ValueError('Invalid protobuf duration')
    return seconds + nanos / 1_000_000_000


def agy_generations(database):
    query = 'SELECT data FROM gen_metadata ORDER BY idx DESC'
    uri = database.as_uri() + '?mode=ro'
    try:
        with closing(sqlite3.connect(uri, uri=True, timeout=0.05)) as connection:
            yield from connection.execute(query)
        return
    except sqlite3.OperationalError:
        if database.with_name(database.name + '-wal').exists():
            return
    # An idle WAL-mode database can lack sidecars. This also works when the
    # status line process has read-only access to the conversation directory.
    with closing(sqlite3.connect(uri + '&immutable=1', uri=True, timeout=0.05)) as connection:
        yield from connection.execute(query)


def agy_streaming(database, responses):
    samples = []
    wait_seconds = 0
    first_step = min(responses)
    remaining = set(responses)
    try:
        for blob, in agy_generations(database):
            if not isinstance(blob, bytes):
                continue
            # These field numbers are from agy's local conversation database.
            # Generation field 2 contains the generated trajectory step indices.
            response = b''
            steps = set()
            for field, value in protobuf_fields(memoryview(blob)):
                if field == 1:
                    response = value
                elif field == 2:
                    if isinstance(value, int):
                        steps.add(value)
                    else:
                        offset = 0
                        while offset < len(value):
                            step, offset = protobuf_varint(value, offset)
                            steps.add(step)
            if steps and max(steps) < first_step:
                break
            matched = steps & remaining
            if not matched:
                continue
            remaining.difference_update(matched)
            if all(responses[step] for step in matched):
                fields = dict(protobuf_fields(response))
                # 11 is time to first token and 12 is streaming time. In the
                # usage message, 10 counts response tokens separately from thinking.
                usage = dict(protobuf_fields(fields.get(4, b'')))
                tokens = usage.get(10)
                thinking = usage.get(9, 0)
                if (isinstance(tokens, int) and tokens > 0 and isinstance(thinking, int)
                        and usage.get(3) == tokens + thinking and 11 in fields and 12 in fields):
                    wait = protobuf_duration(fields[11])
                    stream = protobuf_duration(fields[12])
                    if stream > 0:
                        samples.append((tokens, stream))
                        wait_seconds += wait
            if not remaining:
                break
    except (OSError, sqlite3.Error, TypeError, ValueError):
        return [], None
    return samples, wait_seconds if samples else None


def agy_summary(payload):
    if payload.get('agent_state') != 'idle':
        return None
    session = payload.get('conversation_id') or payload.get('session_id')
    state_file = state_path('agy', session)
    state = read_state(state_file)
    ended = state.get('ended')
    if ended is None:
        return None
    transcript = agy_transcript(payload.get('transcript_path'), session)
    responses = {}
    latest_prompt = None
    for record in records(transcript):
        if record.get('type') == 'USER_INPUT' and record.get('source') == 'USER_EXPLICIT':
            latest_prompt = timestamp(record.get('created_at'))
            responses.clear()
        elif record.get('source') == 'MODEL' and record.get('type') == 'PLANNER_RESPONSE':
            step = record.get('step_index')
            if isinstance(step, int):
                responses[step] = bool(record.get('content') and not record.get('tool_calls')
                                       and record.get('status') == 'DONE')
    if latest_prompt is not None and latest_prompt > ended:
        return None
    if not responses:
        return summary(ended, [])
    database = Path.home() / '.gemini/antigravity-cli/conversations' / f'{session}.db'
    samples, wait = agy_streaming(database, responses)
    return summary(ended, samples, wait)


@lru_cache(maxsize=32)
def codex_rollout(home, thread):
    if not isinstance(thread, str) or not re.fullmatch(r'[\w-]{1,100}', thread):
        return None
    candidates = list((home / 'sessions').glob(f'*/*/*/rollout-*-{thread}.jsonl'))
    if not candidates:
        candidates = list((home / 'archived_sessions').glob(f'rollout-*-{thread}.jsonl'))
    return next(iter(candidates), None)


@lru_cache(maxsize=32)
def codex_completed_turn(path, version):
    samples = []
    started = ended = text_done = None
    wrote_tool = False
    for record in records(path, limit=2 * 1024 * 1024):
        event = record.get('payload') or {}
        kind = event.get('type') or ''
        event_time = timestamp(record.get('timestamp'))
        if record.get('type') == 'event_msg':
            if kind in ('task_started', 'turn_started'):
                started, ended, text_done, wrote_tool = event_time, None, None, False
                samples = []
            elif kind in ('task_complete', 'turn_completed'):
                ended = event_time
            elif kind in ('turn_aborted', 'task_aborted'):
                ended = None
            elif kind == 'token_count':
                usage = (event.get('info') or {}).get('last_token_usage')
                if not usage:
                    continue
                tokens = (number(usage.get('output_tokens')) or 0) - (number(usage.get('reasoning_output_tokens')) or 0)
                if started is not None and text_done is not None and text_done > started and not wrote_tool and tokens > 0:
                    samples.append((tokens, text_done - started))
                started, text_done, wrote_tool = event_time, None, False
        elif record.get('type') == 'response_item':
            if kind in ('function_call', 'custom_tool_call', 'local_shell_call', 'web_search_call',
                        'image_generation_call', 'computer_call', 'mcp_call', 'tool_search_call'):
                wrote_tool = True
            elif kind.endswith('_output'):
                wrote_tool = True
            elif kind == 'reasoning' and text_done is None:
                started = event_time
            elif kind == 'message' and event.get('role') == 'assistant':
                if any(part.get('type') == 'output_text' and part.get('text') for part in event.get('content', [])):
                    text_done = event_time
    return ended, samples


def codex_summary(thread):
    if (thread.get('agent') or {}).get('state') not in ('ready', 'idle', None):
        return None
    home = Path(os.environ.get('CODEX_HOME') or Path.home() / '.codex')
    thread_id = thread.get('id')
    path = codex_rollout(home, thread_id)
    if path is None:
        codex_rollout.cache_clear()
        return None
    try:
        ended, samples = codex_completed_turn(path, path.stat().st_mtime_ns)
    except OSError:
        codex_rollout.cache_clear()
        return None
    return summary(ended, samples)


def pi_summary(payload):
    turn = payload.get('turn')
    if not isinstance(turn, dict):
        return None
    ended = timestamp(turn.get('ended'))
    if ended is None:
        return None
    samples = []
    for item in turn.get('samples') or []:
        if isinstance(item, (list, tuple)) and len(item) == 2:
            tokens, duration = number(item[0]), number(item[1])
            if tokens is not None and duration is not None and tokens > 0 and duration > 0:
                samples.append((tokens, duration))
    wait = number(turn.get('wait_seconds'))
    return summary(ended, samples, wait if wait is not None and wait >= 0 else None)
