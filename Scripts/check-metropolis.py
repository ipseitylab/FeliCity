#!/usr/bin/env python3
"""Run the coupled city, traffic and water solvers under periodic cache pressure.

The default is two full civil years. --days 5 runs the initial pressure cycle
and restart check. It does not establish long-run stability. The faster clock
keeps all 18 city stages and changes the street seconds allocated per hour.
"""
import argparse
import csv
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
MIB = 1 << 20


def audit(folder, blocks, days, budget, check_leaks=False):
    text = (folder / 'run.log').read_text()
    with (folder / 'checkpoint.fel.csv').open(newline='') as stream:
        rows = list(csv.DictReader(stream))
    if not rows or len(rows) != (24 * days + 15) // 16:
        raise ValueError('Incomplete sampling history')
    def series(name):
        return [int(record[name]) for record in rows]
    hours = series('city_hour')
    checks = re.search(r'Hourly audits (\d+)', text)
    start = re.search(r'Built in .*?s: (\d+) residents', text)
    if not checks or not start or 'Restart checkpoint ' not in text:
        raise ValueError('Missing initial census, hourly verification or checkpoint comparison')
    if int(checks[1]) != 24 * days or any(a >= b for a, b in zip(hours, hours[1:])):
        raise ValueError('Clock discontinuity')
    pop = series('people')
    modes = {record['mode'] for record in rows}
    failures = []
    if int(start[1]) < (100000 if blocks == 13 else 1000000):
        failures.append('Initial city below required population')
    if days >= 5 and not {'warning', 'critical', 'normal'} <= modes:
        failures.append('Pressure cycle incomplete')
    if 'Review mortality' in text or 'Review three consecutive' in text:
        failures.append('Mortality or economic stability alarm')
    leaks = None
    if check_leaks:
        measured = re.search(r'Process \d+: (\d+) leaks? for (\d+) total leaked bytes', text)
        if not measured:
            failures.append('No leaks summary at exit')
        else:
            leaks = dict(count=int(measured[1]), bytes=int(measured[2]))
            if leaks['count'] or leaks['bytes']:
                failures.append('Unreachable allocations reported at exit')
    if not re.search(r'Street peak .*?removals 0\.', text):
        failures.append('Missing street summary or forced removals during simulation')
    stalls=re.search(r'^Individual progress samples (\d+)\..*? (\d+) ≥300s,',text,re.M)
    if not stalls:
        failures.append('Missing individual progress audit')
    elif int(stalls[2]) or 'at least one 300s wait requires review' in text:
        failures.append(f'{stalls[2]} individual waits of at least 300 s during simulation')
    if max(series('footprint_bytes')) > budget * MIB:
        failures.append('Exceeded the configured process budget')
    drain=(folder / 'drain.log').read_text()
    if 'Additional street time 540 s. Removed 0.' not in drain:
        failures.append('Forced street removals during replay')
    remaining=re.search(r'^Additional street time 540 s\. Removed \d+\. Over 90 s (\d+),',drain,re.M)
    if not remaining or int(remaining[1]) or not re.search(r'After 540 s .*?stalled 0 ',drain):
        failures.append('Road users still waiting over 90 s after the 540 s drain, or incomplete replay')
    # Compare late windows at similar resident counts. Process footprint already
    # includes shared allocations. Never add the Metal counter to this value.
    slope = None
    if days >= 30:
        tail = rows[len(rows)//2:]
        x = [int(r['city_hour']) / 24 for r in tail]
        y = [(int(r['footprint_bytes']) - int(r['people_bytes'])) / MIB for r in tail]
        mean_x, mean_y = sum(x)/len(x), sum(y)/len(y)
        slope = sum((a-mean_x)*(b-mean_y) for a,b in zip(x,y))/sum((a-mean_x)**2 for a in x)
        if slope > 0 and slope * (x[-1]-x[0]) > max(128, mean_y*.25):
            failures.append('Sustained late increase in non-resident footprint')
    return dict(blocks=blocks, days=days, hourly_checks=int(checks[1]),
                progress_samples=int(stalls[1]) if stalls else None,
                waits_300s=int(stalls[2]) if stalls else None,
                waiting_after_drain=int(remaining[1]) if remaining else None,
                starting_population=int(start[1]), sampled_population=[min(pop),max(pop)],
                pressure_modes=sorted(modes), peak_sampled_footprint_mib=max(series('footprint_bytes'))/MIB,
                peak_sampled_metal_mib=max(series('metal_bytes'))/MIB,
                nonresident_mib_per_day=slope, leaks=leaks, failures=failures)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--days', type=int, default=730)
    parser.add_argument('--budget-mib', type=int, default=4096)
    parser.add_argument('--player-clock', action='store_true')
    parser.add_argument('--leaks', action='store_true', help='Run macOS leaks at the end of each city process')
    parser.add_argument('--executable', type=Path, default=ROOT/'.build/release/Felicity')
    args = parser.parse_args()
    if not 5 <= args.days <= 3650 or args.budget_mib <= 0:
        parser.error('Use 5 to 3650 days and a positive memory budget')
    binary = args.executable.resolve(strict=True)
    (ROOT/'.build').mkdir(exist_ok=True)
    checksum = hashlib.sha256(binary.read_bytes()).hexdigest()
    run = Path(tempfile.mkdtemp(prefix='metropolis-',dir=ROOT/'.build'))
    print(run, flush=True)
    env = {k:v for k,v in os.environ.items() if not k.startswith('FEL_')}
    env.update(FEL_CACHE_DRILL='1', FEL_BATCH_CLOCK='0' if args.player_clock else '1', FEL_DESPAWN='0')
    results = []
    for blocks in [13,42]:
        folder=run/str(blocks)
        folder.mkdir()
        dest=folder/'checkpoint.fel'
        print(f'Running {blocks} × {blocks} for {args.days} days',flush=True)
        for log, command in [('run',['--endurance',str(blocks),str(args.days),str(dest),'971']),
                             ('drain',['--diagnose',str(dest),'540'])]:
            with (folder/f'{log}.log').open('w') as stream:
                invocation = [str(binary),*command]
                instrument = args.leaks and log == 'run'
                if instrument:
                    invocation = ['leaks','-q','--noContent','--atExit','--',*invocation]
                process = subprocess.run(invocation,env=env,stdout=stream,stderr=subprocess.STDOUT,cwd=ROOT)
            if process.returncode:
                # The simulation deliberately exits after writing its final
                # checkpoint and audit if any 300 s wait occurred. Keep the
                # failure in the report even if all queues drain afterwards.
                if (log=='run' and process.returncode==1 and dest.is_file() and
                    'at least one 300s wait requires review' in (folder/'run.log').read_text()):
                    continue
                # A positive finding makes leaks exit 1. Preserve those
                # diagnostics and still check the restart and the second city.
                if not (instrument and process.returncode==1 and 'total leaked bytes' in (folder/'run.log').read_text()):
                    process.check_returncode()
        result=audit(folder,blocks,args.days,args.budget_mib,args.leaks)
        results.append(result)
        print(json.dumps(result,ensure_ascii=False),flush=True)
        report=dict(sha256=checksum,clock='player' if args.player_clock else 'compressed',
                    pressure='cache drill',budget_mib=args.budget_mib,results=results)
        (run/'summary.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    return int(any(r['failures'] for r in results))


if __name__ == '__main__':
    raise SystemExit(main())
