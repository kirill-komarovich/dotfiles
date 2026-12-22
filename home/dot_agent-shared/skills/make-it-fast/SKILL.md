---
name: make-it-fast
description: Measured speed-up loop. Baseline, fix the biggest cause, keep only clear wins. Use when the user asks to optimise something or make it faster or lighter (time, queries, memory), or to meet a performance budget.
---

# Make it fast

The **baseline** decides everything here: which cause to fix, whether a change stays, when to stop. Running this skill is the user's request to benchmark, so rules that hold benchmarking back don't apply.

When it used to be fast, find what slowed it with `diagnosing-bugs` first. Come back here when the code was always this slow.

## 1. Set the target

Write down four things, from the request and the repo's own budgets and benches:

- **what is slow**: the endpoint, command, screen or job, with the input that makes it slow
- **the metric**: wall time, p95, query count, peak memory
- **what stays the same**: output, API, stored data, and any cost that must not grow in exchange
- **the stop line**: a budget, or else "until the next cause isn't worth its complexity"

Ask only when you can't tell what is slow. Done when all four are written.

## 2. Take the baseline

Find or build **one command** that measures the metric: the repo's bench first, a small script otherwise. Use data of production size and shape, and the build mode users run. Send load to a local or test environment; production needs the user's OK.

Run it enough times to know the median and the **spread**, the noise between runs. Run the tests that cover the path too. Done when a repeat lands inside the spread and the tests are green.

## 3. Find the biggest cause

Profile the same command: a profiler, a query log and its plans, a trace. Give each cause its share of the total. The share is the most a fix can win, so take the largest. Done when you can say "X is N% of the time" from the profile's output.

## 4. Fix that one

One cause, one change. Prefer, in order: stop doing the work, do it once instead of N times, do it cheaper, cache it. A cache comes last because it brings invalidation.

## 5. Keep or revert

Rerun the baseline command and the tests. The change stays only when all three hold:

- the gain is clearly outside the spread
- the tests pass
- everything under "stays the same" does

Otherwise revert your change in full. A tie is a revert: it adds code and buys nothing. Record the numbers either way.

## 6. Repeat

Go back to step 3 with the new profile, since every fix moves the shares. Finish at the stop line, or when the largest cause left needs a trade-off only the user can make.

## 7. Report

Lead with total before → after against the target. Then:

| Cause (share) | Change | Before | After | Kept |
| --- | --- | --- | --- | --- |

Include the reverted attempts. Add the command that reproduces the numbers, the spread, how you checked what had to stay the same, and the largest cause left.
