# Index or sequential scan?

For a small collection, folding the text and looking for the query in every
record (a sequential scan) may be enough. This compares the two with the
browser runtime under Node.

```
ruby -Ilib bench/scan/build.rb tmp/scan aozora:catalog:<aozora.jsonl.gz>:1000 aozora:fulltext:<aozora.jsonl.gz>:1000
node bench/scan/scan.mjs tmp/scan
```

- scan: the text is folded in advance with the same rules, the browser loads
  it, and each query is folded and looked for in every field (`indexOf`).
  Score: occurrences × field boost.
- index: one file, `JSON.parse` + `new Index`, then `search`.
- split: the split index (default shards). Every trial starts from a freshly
  loaded manifest, so the time includes parsing the shards of the query.
  "Session" is the manifest and the shards of all 20 queries, run one after
  another on one page, each shard loaded once.
- fold: folding the unfolded text in the browser. Paid once per page when the
  site ships plain text, or on every query when nothing is kept.
- 20 queries of `bench/corpus.rb`; per query the minimum of 15 alternating
  trials. Load and fold are minimums of 5 and 3. No network time.

Measured 2026-12-23, cjk_index 1.1.3 (0116e41), Node 25.2.1, Apple M4 Max. The
machine was busy with other work, so the times are rough. Sizes are gzip -9.

What a browser loads in all:

| data | records | characters | folded text (scan) | index, one file | split: manifest | split: manifest + one query (median / max) | split: session of 20 queries |
|---|---|---|---|---|---|---|---|
| catalog | 100 | 0.02 M | 0.03 MB | 0.11 MB | 1 KB | 29 / 94 KB | 0.11 MB |
| catalog | 1,000 | 0.2 M | 0.24 MB | 0.90 MB | 5 KB | 39 / 110 KB | 0.60 MB |
| catalog | 5,000 | 1.0 M | 1.2 MB | 4.0 MB | 23 KB | 59 / 140 KB | 0.81 MB |
| catalog | 16,951 | 3.5 M | 4.0 MB | 12.9 MB | 72 KB | 110 / 190 KB | 0.91 MB |
| fulltext | 100 | 0.7 M | 0.67 MB | 2.4 MB | 3 KB | 41 / 130 KB | 0.78 MB |
| fulltext | 1,000 | 10.4 M | 10.5 MB | 33.2 MB | 28 KB | 71 / 200 KB | 1.1 MB |
| fulltext | 3,000 | 35.7 M | 34.4 MB | 108.6 MB | 76 KB | 120 / 460 KB | 1.5 MB |

Times (query: median / max of the 20):

| data | records | load, scan | load, index | load, manifest | fold | query, scan | query, index | query, split |
|---|---|---|---|---|---|---|---|---|
| catalog | 100 | 0.1 ms | 4 ms | 0.03 ms | 3 ms | 0.01 / 0.02 ms | 0.002 / 0.03 ms | 0.6 / 2.0 ms |
| catalog | 1,000 | 0.8 ms | 21 ms | 0.2 ms | 32 ms | 0.10 / 0.19 ms | 0.01 / 0.17 ms | 0.5 / 1.4 ms |
| catalog | 5,000 | 3.5 ms | 59 ms | 1 ms | 180 ms | 0.61 / 1.3 ms | 0.03 / 0.54 ms | 0.4 / 1.6 ms |
| catalog | 16,951 | 14 ms | 130 ms | 4 ms | 540 ms | 2.3 / 4.8 ms | 0.11 / 2.1 ms | 0.4 / 3.9 ms |
| fulltext | 100 | 1.6 ms | 36 ms | 0.05 ms | 100 ms | 0.17 / 0.51 ms | 0.01 / 0.14 ms | 0.4 / 1.1 ms |
| fulltext | 1,000 | 26 ms | 210 ms | 0.4 ms | 1.9 s | 3.3 / 8.3 ms | 0.10 / 3.1 ms | 0.3 / 4.8 ms |
| fulltext | 3,000 | 93 ms | 450 ms | 1 ms | 5.7 s | 12 / 36 ms | 0.25 / 12 ms | 0.4 / 16 ms |

All three found the same records for every query (the queries are Japanese
words of two or more characters; order was not compared).

- Query time does not decide it: the scan stays under 5 ms at 16,951 catalog
  records and under 40 ms at 3,000 full texts.
- Against one index file, the scan wins on download (about a third to a
  quarter of the size) and on load.
- At 1,000 catalog records the scan also wins against the split index once a
  page runs many queries (0.24 MB against 0.60 MB for the 20).
- From 5,000 catalog records or 1,000 full texts on, the split index loads less
  even over 20 queries. At 5,000 records the gap is small (0.81 against 1.2 MB).
- A split query makes 2 requests (median; 6 at most) that a scan does not.
- Not measured: phones, a real network, memory, Latin-script queries.
