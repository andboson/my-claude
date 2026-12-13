#!/usr/bin/env python3
"""Scores two PRs built from twin issues, side by side.

Run from a clone of the target repo:  score.py PR_A PR_B [ACCEPTANCE_DIR]

- PR facts: diff size, commits, CI, flow/review, review findings by severity.
- Held-out acceptance tests: ACCEPTANCE_DIR mirrors repo paths; its *_test.go files are
  copied onto each PR's head and `go test -run '^TestAccept'` runs in their packages.
- Blind review: REVIEW_MODEL (default opus) gets the brief and both diffs as X and Y,
  twice with the order swapped, and scores each. It never learns which harness built which.
"""
import json, os, random, re, shutil, subprocess, sys, tempfile

def sh(*cmd, cwd=None, check=True):
    return subprocess.run(cmd, cwd=cwd, check=check, capture_output=True, text=True).stdout

def pr_facts(n):
    d = json.loads(sh('gh', 'pr', 'view', str(n), '--json',
                      'number,headRefOid,additions,deletions,changedFiles,commits,statusCheckRollup,body'))
    checks = d['statusCheckRollup'] or []
    state = lambda c: (c.get('conclusion') or c.get('state') or c.get('status') or '').upper()
    ci = [c for c in checks if c.get('context') != 'flow/review']
    review = next((state(c) for c in checks if c.get('context') == 'flow/review'), 'MISSING')
    m = re.search(r'## Review findings[ \t]*\n(.*?)(?=\n## |\Z)', d['body'].replace('\r', ''), re.S)
    bullets = re.findall(r'^\s*[-*+]\s+(.*)', m.group(1), re.M) if m else []
    sev = lambda s: sum(1 for b in bullets if b.lower().startswith(s))
    issue = re.search(r'(?i)\b(?:closes|fixes|resolves)\s+#(\d+)', d['body'])
    return {
        'pr': n, 'head': d['headRefOid'], 'issue': issue and int(issue.group(1)),
        'diff': f"+{d['additions']}/-{d['deletions']} in {d['changedFiles']} files",
        'commits': len(d['commits']),
        'ci': 'green' if ci and all(state(c) in ('SUCCESS', 'SKIPPED', 'NEUTRAL') for c in ci) else 'not green',
        'flow/review': review.lower(),
        'findings': f"{sev('important')} important, {sev('nit')} nit, {len(bullets)} total" if m else 'no section',
    }

def acceptance(pr, acc):
    wt = tempfile.mkdtemp(prefix=f'accept-{pr}-')
    ref = f'refs/flow-compare/{pr}'
    sh('git', 'fetch', '-q', 'origin', f'+pull/{pr}/head:{ref}')
    sh('git', 'worktree', 'add', '-q', '--detach', wt, ref)
    try:
        pkgs = set()
        for root, _, files in os.walk(acc):
            for f in files:
                if f.endswith('_test.go'):
                    rel = os.path.relpath(root, acc)
                    os.makedirs(os.path.join(wt, rel), exist_ok=True)
                    shutil.copy(os.path.join(root, f), os.path.join(wt, rel, f))
                    pkgs.add('./' + rel)
        r = subprocess.run(['go', 'test', '-count=1', '-v', '-run', '^TestAccept', *sorted(pkgs)],
                           cwd=wt, capture_output=True, text=True)
        out = r.stdout + r.stderr
        passed, failed = out.count('--- PASS: TestAccept'), out.count('--- FAIL: TestAccept')
        if 'build failed' in out or '[setup failed]' in out:
            return f'build failed ({passed} pass)'
        return f'{passed} pass, {failed} fail'
    finally:
        sh('git', 'worktree', 'remove', '--force', wt, check=False)

RUBRIC = ('ac (every acceptance criterion met and tested)', 'bugs (5 = none found)',
          'tests (assert behaviour, not implementation)', 'scope (nothing outside the brief)',
          'simplicity (smallest clear change)')

def blind_review(brief, diffs, model):
    """diffs: {'A': text, 'B': text}. Returns per-PR average scores and the verdicts."""
    keys = list(diffs); random.shuffle(keys)
    scores = {k: [] for k in keys}; verdicts = []
    for order in (keys, keys[::-1]):
        x, y = order
        prompt = (
            'Two independent implementations of the same agent brief follow, as diffs X and Y. '
            'Score each 0-5 on: ' + '; '.join(RUBRIC) + '. Then say which is better overall.\n'
            'Reply with only JSON: {"X": {"ac":n,"bugs":n,"tests":n,"scope":n,"simplicity":n,'
            '"notes":"one line"}, "Y": {...}, "better": "X"|"Y"|"tie"}\n\n'
            f'# Agent brief\n{brief}\n\n# Diff X\n{diffs[x]}\n\n# Diff Y\n{diffs[y]}\n')
        # from a temp dir, so the reviewer sees no repo CLAUDE.md
        out = subprocess.run(['claude', '-p', '--model', model, '--tools', '', '--no-session-persistence'],
                             input=prompt, capture_output=True, text=True,
                             cwd=tempfile.gettempdir(), check=True).stdout
        j = json.loads(re.search(r'\{.*\}', out, re.S).group(0))
        scores[x].append(j['X']); scores[y].append(j['Y'])
        verdicts.append({'X': x, 'Y': y}.get(j['better'], 'tie'))
    avg = {k: {r: sum(s[r] for s in v) / len(v) for r in ('ac', 'bugs', 'tests', 'scope', 'simplicity')}
           | {'notes': ' / '.join(s.get('notes', '') for s in v)} for k, v in scores.items()}
    return avg, verdicts

def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    prs = {'A': int(sys.argv[1]), 'B': int(sys.argv[2])}
    acc = sys.argv[3] if len(sys.argv) > 3 else None
    facts = {k: pr_facts(n) for k, n in prs.items()}
    if acc:
        for k, n in prs.items():
            facts[k]['acceptance'] = acceptance(n, acc)
    issue = facts['A']['issue']
    comments = json.loads(sh('gh', 'issue', 'view', str(issue), '--json', 'comments'))['comments'] if issue else []
    brief = next((c['body'] for c in reversed(comments) if '## Agent Brief' in c['body']), '')
    avg, verdicts = blind_review(brief, {k: sh('gh', 'pr', 'diff', str(n)) for k, n in prs.items()},
                                 os.environ.get('REVIEW_MODEL', 'opus'))
    rows = ['pr', 'diff', 'commits', 'ci', 'flow/review', 'findings'] + (['acceptance'] if acc else [])
    print(f"| | A (#{prs['A']}) | B (#{prs['B']}) |\n|---|---|---|")
    for r in rows:
        print(f"| {r} | {facts['A'][r]} | {facts['B'][r]} |")
    for r in ('ac', 'bugs', 'tests', 'scope', 'simplicity'):
        print(f"| blind {r} | {avg['A'][r]:.1f} | {avg['B'][r]:.1f} |")
    print(f"| blind verdicts | {verdicts.count('A')} of 2 | {verdicts.count('B')} of 2 |")
    print(f"\nNotes A: {avg['A']['notes']}\nNotes B: {avg['B']['notes']}")

if __name__ == '__main__':
    main()
