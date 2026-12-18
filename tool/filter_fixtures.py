"""Generates the data filter test fixtures from downloaded API data.

Input: a directory of JSON files as returned by
/REST/v1/fetch/waterTempFaehrweg,airTempFaehrweg?range=<start>-<end>
(e.g. one per year). For each fixture span, the readings in that span are
written together with the readings the reference implementation
(docs/superpowers/specs/2026-12-17-data-filter-reference.py) hides when it
sees only the span's data.

Usage: python3 -I tool/filter_fixtures.py <download dir> <output dir>
"""
import datetime as d
import glob
import importlib.util
import json
import os
import sys

REFERENCE = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'docs',
                         'superpowers', 'specs', '2026-12-17-data-filter-reference.py')

# name: (start, end), both inclusive like the API's range= parameter.
SPANS = {
    'battery-2025': ('2025-09-29T00:00:00Z', '2025-10-02T00:00:00Z'),
    'indoors-2026': ('2026-12-14T00:00:00Z', '2026-12-16T00:00:00Z'),
    'fog-2026': ('2026-02-09T00:00:00Z', '2026-02-16T00:00:00Z'),
}


def load_reference():
    spec = importlib.util.spec_from_file_location('filter_reference', REFERENCE)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def parse(t):
    return d.datetime.fromisoformat(t.replace('Z', '+00:00'))


def load_raw(path, keys):
    """Like the reference's load(), but keeps the API's ISO strings."""
    series = {k: {} for k in keys}
    for f in sorted(glob.glob(os.path.join(path, '*.json'))):
        with open(f) as fh:
            j = json.load(fh)
        for k in series:
            for t, v in j.get(k, []):
                series[k][t] = float(v)
    return series


def main(source, target):
    ref = load_reference()
    raw = load_raw(source, (ref.WATER, ref.AIR))
    os.makedirs(target, exist_ok=True)
    for name, (start, end) in SPANS.items():
        lo, hi = parse(start), parse(end)

        def select(key):
            rows = [(parse(t), t, v) for t, v in raw[key].items()]
            return sorted(r for r in rows if lo <= r[0] <= hi)

        water, air = select(ref.WATER), select(ref.AIR)
        iso = {r[0]: r[1] for r in water + air}
        hw, ha = ref.hidden({r[0]: r[2] for r in water}, {r[0]: r[2] for r in air})
        fixture = {
            'water': [[r[1], r[2]] for r in water],
            'air': [[r[1], r[2]] for r in air],
            'hiddenWater': [iso[t] for t in sorted(hw)],
            'hiddenAir': [iso[t] for t in sorted(ha)],
        }
        with open(os.path.join(target, name + '.json'), 'w') as fh:
            json.dump(fixture, fh, separators=(',', ':'))
            fh.write('\n')
        print(f'{name}: water {len(water)}, air {len(air)}, '
              f'hidden water {len(hw)}, hidden air {len(ha)}')


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
