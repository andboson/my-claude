#!/usr/bin/env python3
"""Process cost of the latest Claude Code or OMP session run in a directory, subagents included.

Usage: stats.py DIR [SESSION.jsonl]
Finds the newest session for DIR under ~/.claude/projects and ~/.omp/agent/sessions
(or reads the given file) and prints wall time, turns, tokens and tool errors.
"""
import glob, json, os, re, sys
from datetime import datetime

def ts(s):
    return datetime.fromisoformat(s.replace('Z', '+00:00'))

def scan(path, acc):
    seen = set()
    for line in open(path):
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if d.get('timestamp'):
            t = ts(d['timestamp']); acc['start'] = min(acc.get('start', t), t); acc['end'] = max(acc.get('end', t), t)
        m = d.get('message') or {}
        if m.get('role') == 'assistant' and m.get('id', id(m)) not in seen:
            seen.add(m.get('id', id(m))); acc['turns'] += 1
            u = m.get('usage') or {}
            acc['input'] += u.get('input_tokens', 0) + u.get('cache_creation_input_tokens', 0) + u.get('input', 0) + u.get('cacheWrite', 0)
            acc['cache_read'] += u.get('cache_read_input_tokens', 0) + u.get('cacheRead', 0)
            acc['output'] += u.get('output_tokens', 0) + u.get('output', 0)
        content = m.get('content')
        if m.get('role') == 'toolResult' and m.get('isError'):
            acc['tool_errors'] += 1
        if isinstance(content, list):
            acc['tool_errors'] += sum(1 for c in content if isinstance(c, dict) and c.get('type') == 'tool_result' and c.get('is_error'))

def latest(directory):
    home = os.path.expanduser('~'); d = os.path.abspath(directory)
    claude = os.path.join(home, '.claude/projects', re.sub(r'[^A-Za-z0-9]', '-', d))
    omp = os.path.join(home, '.omp/agent/sessions', '-' + os.path.relpath(d, home).replace('/', '-'))
    files = glob.glob(claude + '/*.jsonl') + glob.glob(omp + '/*.jsonl')
    return max(files, key=os.path.getmtime) if files else None

def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    path = sys.argv[2] if len(sys.argv) > 2 else latest(sys.argv[1])
    if not path:
        sys.exit(f'no Claude Code or OMP session found for {sys.argv[1]}')
    acc = dict(turns=0, input=0, cache_read=0, output=0, tool_errors=0)
    subs = glob.glob(path[:-6] + '/subagents/*.jsonl') + [p for p in glob.glob(path[:-6] + '/*.jsonl') if not p.endswith('/changes.jsonl')]  # Claude, OMP
    for p in [path] + subs:
        scan(p, acc)
    wall = acc.pop('end') - acc.pop('start') if 'start' in acc else None
    print(f'session: {path} (+{len(subs)} subagents)')
    print(f'wall time: {wall}  ' + '  '.join(f'{k}: {v:,}' for k, v in acc.items()))

if __name__ == '__main__':
    main()
