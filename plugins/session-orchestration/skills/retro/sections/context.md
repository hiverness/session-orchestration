# Section: context

## Gather

`context 7 <split> P > context.tsv` (split: last run's end, so the slice after it gets its own row).

## Measure

Base context per session (first request, median) and average context per request; requests above 200K and their
excess tokens; resume forks (`fork` rows): `context.tsv`.

What fills it: `tools` rows (per tool across main threads: results, bytes) and `tool` rows (each session's 5 biggest
results: tool, bytes, the command's or URL's opening or the path's end; sessions by their results' bytes). An image
counts what its tokens would as text (up to 0.383 it counted its whole base64: don't compare Read's bytes across that). Up to 0.393
many results counted twice, some from after `--until`: rerun an older window before you compare its `tools` or `tool`
rows. Bash output is after `rtk`'s filter; Read, WebFetch, Grep and MCP results aren't filtered. Report the top tools' share of bytes and the
results that recur across sessions (the same file read whole, the same command), the case for a hook that trims a
tool's result before it reaches the context.
