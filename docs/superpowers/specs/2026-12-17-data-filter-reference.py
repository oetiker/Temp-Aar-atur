"""Reference implementation of the data filter rules (design 2026-12-17).

Produced the "Expected effect" numbers in the design. Input: JSON files as
returned by /REST/v1/fetch?range=... for waterTempFaehrweg, airTempFaehrweg,
one per year, in <dir>/*.json. Usage: python3 -I this.py <dir>
"""
import bisect
import datetime as d
import glob
import json
import statistics as st
import sys

WATER, AIR = 'waterTempFaehrweg', 'airTempFaehrweg'


def load(path):
    series = {WATER: {}, AIR: {}}
    for f in sorted(glob.glob(path + '/*.json')):
        j = json.load(open(f))
        for k in series:
            for t, v in j.get(k, []):
                series[k][t] = float(v)
    parse = lambda t: d.datetime.fromisoformat(t.replace('Z', '+00:00'))
    return ({parse(t): v for t, v in series[WATER].items()},
            {parse(t): v for t, v in series[AIR].items()})


def hidden(water, air):
    """Returns (hidden water times, hidden air times)."""
    hw = {t for t, v in water.items() if not -10 <= v <= 30}          # rule 1
    ha = {t for t, v in air.items() if not -20 <= v <= 50}
    T = sorted(t for t in water if t not in hw)
    W = [water[t] for t in T]

    def window(i, hours):  # inclusive at both ends
        delta = d.timedelta(hours=hours)
        return bisect.bisect_left(T, T[i] - delta), bisect.bisect_right(T, T[i] + delta)

    for i in range(len(T)):                                            # rule 2
        lo, hi = window(i, 0.5)
        # statistics.median: mean of the two middle values for even counts
        if hi - lo >= 3 and abs(W[i] - st.median(W[lo:hi])) > 0.4:
            hw.add(T[i])
    unstable = set()                                                   # rule 3
    for i in range(len(T)):
        lo, hi = window(i, 1)
        if max(W[lo:hi]) - min(W[lo:hi]) > 2.0:
            unstable.update(range(lo, hi))   # union of all such windows
    for i in unstable:
        hw.add(T[i])
        a = air.get(T[i])  # air only at times with a range-valid water reading
        if a is not None and abs(a - W[i]) < 2:
            ha.add(T[i])
    TA = sorted(t for t, v in air.items() if -20 <= v <= 50)           # rule 4
    A = [air[t] for t in TA]
    for i in range(1, len(TA) - 1):  # first and newest reading are never judged
        if TA[i + 1] - TA[i - 1] > d.timedelta(hours=1):
            continue
        up = A[i] - A[i - 1] > 4 and A[i] - A[i + 1] > 4
        down = A[i - 1] - A[i] > 4 and A[i + 1] - A[i] > 4
        if up or down:
            ha.add(TA[i])
    return hw, ha


if __name__ == '__main__':
    water, air = load(sys.argv[1])
    hw, ha = hidden(water, air)
    print('hidden water', len(hw), 'air', len(ha))
