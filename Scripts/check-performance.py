#!/usr/bin/env python3
"""Capture a Metal frame separately and check the two city scenes and the live client."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
DEFAULT = ROOT / 'Build/FeliCity-QA.app/Contents/MacOS/FeliCity'
SIZES = [(1920, 1080), (3840, 2160), (5120, 2880)]
ROW = re.compile(
    r'^(\d+) × (\d+) from (\d+) × (\d+) \| (\d+) frames(?:, ([\d.]+) s,| \|) '
    r'([\d.]+) FPS \| GPU p50 ([\d.]+)(?: ms)? p95 ([\d.]+) ms', re.M)


def measure(scene, log, seconds):
    live = scene == 'live'
    census = re.search(r'City startup [\d.]+ s \| (\d+) resident records' if live
                       else r'Scene (\d+) residents', log)
    if not census or int(census[1]) < (10_000 if scene == 'city' else 1_000_000):
        raise ValueError(f'{scene} missing or undersized census')
    result = dict(scene=scene, residents=int(census[1]), frames=[], failures=[])
    if live:
        saved = re.search(r'Live save verified at \d+, (\d+) residents, (\d+) on municipal books', log)
        steps = re.findall(r'Progress (\d+)→(\d+) h', log)
        if not saved or saved[1] != saved[2] or int(saved[1]) < 1_000_000:
            result['failures'].append('Missing or inconsistent live save')
        if len(steps) != len(SIZES) or any(int(a) >= int(b) for a, b in steps):
            result['failures'].append('Not all sizes crossed an hourly settlement')
    elif 'MetalFX temporal, displaySyncEnabled=false' not in log:
        result['failures'].append('Missing temporal MetalFX sample')
    for row in ROW.finditer(log):
        w, h, x, y, count = map(int, row.groups()[:5])
        fps, p50, p95 = map(float, row.groups()[6:])
        if fps < 60 or not (0 < p50 <= p95) or not (0 < x < w and 0 < y < h):
            result['failures'].append(f'{w} × {h} missed 60 FPS or invalid GPU counters')
        if live:
            if not row[6] or float(row[6]) < seconds - 0.01:
                result['failures'].append(f'{w} × {h} truncated time sample')
        elif count < 120:
            result['failures'].append(f'{w} × {h} truncated frame sample')
        result['frames'].append(dict(output=[w,h], internal=[x,y], count=count, fps=fps,
                                     gpu_p50_ms=p50, gpu_p95_ms=p95))
    if [tuple(row['output']) for row in result['frames']] != SIZES:
        result['failures'].append('Expected one complete sample per display size')
    return result


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--executable', type=Path, default=DEFAULT)
    cli.add_argument('--seconds', type=int, default=5)
    args = cli.parse_args()
    if not 5 <= args.seconds <= 300:
        cli.error('Choose 5 to 300 seconds per live sample')
    binary = args.executable.resolve(strict=True)
    (ROOT/'.build').mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix='profile-', dir=ROOT/'.build'))
    print(folder, flush=True)
    env = {key:value for key,value in os.environ.items() if not key.startswith(('FEL_', 'MTL_'))}
    report = dict(sha256=hashlib.sha256(binary.read_bytes()).hexdigest(), live_seconds=args.seconds,
                  target_fps=60, scenes=[])
    for name, flag in [('trace','--trace'),('city','--benchmark'),('million','--million-render'),('live','--live')]:
        target = folder/name
        target.mkdir()
        command = [str(binary),flag,str(target)]
        if name == 'live':
            command += ['42',str(args.seconds)]
        output = folder/(name+'.log')
        print('Running',name,flush=True)
        with output.open('w') as stream:
            subprocess.run(command,cwd=ROOT,stdout=stream,stderr=subprocess.STDOUT,check=True,
                           env=dict(env,MTL_CAPTURE_ENABLED='1') if name=='trace' else env)
        log = output.read_text()
        if name == 'trace':
            trace = next(target.glob('*.gputrace'),None)
            if not trace or trace.name not in log or not any(p.is_file() and p.stat().st_size for p in trace.rglob('*')):
                raise ValueError('Missing or empty Xcode GPU frame capture')
            report['capture'] = str(trace.relative_to(folder))
        else:
            result = measure(name,log,args.seconds)
            report['scenes'].append(result)
            print(' / '.join(f"{r['fps']:.2f} FPS" for r in result['frames']),result['failures'],flush=True)
        (folder/'summary.json').write_text(json.dumps(report,indent=2,ensure_ascii=False)+'\n')
    return int(any(scene['failures'] for scene in report['scenes']))


if __name__ == '__main__':
    raise SystemExit(main())
