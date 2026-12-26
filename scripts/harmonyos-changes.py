#!/usr/bin/env python3
"""Read-only mobile impact report. Fetch the remote refs before calling this file.

Default interval: last upstream ancestor of harmonyos .. upstream/main.
For a pinned interval: python3 scripts/harmonyos-changes.py --base OLD --target NEW
The result is a triage aid, never permission to push or skip a build.
"""

import argparse
import json
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def git(*args):
    return subprocess.check_output(['git', '-C', str(ROOT), *args])


def commit(ref):
    return git('rev-parse', '--verify', '--end-of-options', ref + '^{commit}').decode().strip()


def impact(path):
    if path.startswith(('ios-native/', 'android-native/', 'harmonyos-native/')):
        return 'mobile'
    if path.startswith(('shared/lib/relayE2E/', 'shared/lib/threadStateLedger',
                        'relay-server/', 'electron/mobile-', 'electron/relay-e2e-',
                        'electron/go-mobile-', 'server-go/internal/mobile',
                        'server-go/internal/relaye2e/', 'server-go/contract/ct_mobile')):
        return 'protocol'
    # Unknown paths (including new modules, dependencies and desktop code) need review.
    return 'review'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--target', default='refs/remotes/upstream/main')
    parser.add_argument('--base')
    args = parser.parse_args()
    target = commit(args.target)
    if args.base:
        base = commit(args.base)
    else:
        stable = commit('refs/heads/harmonyos')
        bases = git('merge-base', '--all', stable, target).decode().splitlines()
        if len(bases) != 1:
            raise SystemExit('Ambiguous upstream base; stop for manual review.')
        base = bases[0]
    git('merge-base', '--is-ancestor', base, target)
    span = base + '..' + target
    # Inspect all commits, including intermediate changes later reverted. Disabling
    # rename detection deliberately lists both paths for cross-directory moves.
    raw = git('log', '--format=', '--name-only', '-z', '--no-renames',
              '--diff-merges=first-parent', span, '--')
    paths = sorted({os.fsdecode(p) for p in raw.split(b'\0') if p})
    groups = {'mobile': [], 'protocol': [], 'review': []}
    for path in paths:
        groups[impact(path)].append(path)
    count = int(git('rev-list', '--count', span))
    action = 'unchanged' if not count else 'review'
    if groups['mobile'] or groups['protocol']:
        action = 'rebuild'
    print(json.dumps({'base': base, 'target': target, 'commits': count,
                      'action': action, 'paths': groups}, indent=2))


if __name__ == '__main__':
    main()
