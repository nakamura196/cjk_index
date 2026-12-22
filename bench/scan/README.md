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
- fold: folding the unfolded text in the browser. Paid once per page when the
  site ships plain text, or on every query when nothing is kept.
- 20 queries of `bench/corpus.rb`; per query the minimum of 15 alternating
  trials. Load and fold are minimums of 5 and 3. No network time.

Measured 2026-12-22, cjk_index 1.1.3 (ce9ac8b), Node 25.2.1, Apple M4 Max. The
machine was busy with other work, so the times are rough. Sizes are gzip -9.

| data | records | characters | index, one file | folded text | split index, manifest | load, index | load, scan | fold | query, index (median / max) | query, scan (median / max) |
|---|---|---|---|---|---|---|---|---|---|---|
| catalog | 100 | 0.02 M | 0.11 MB | 0.03 MB | 1 KB | 4 ms | 0.1 ms | 4 ms | 0.002 / 0.03 ms | 0.01 / 0.03 ms |
| catalog | 1,000 | 0.2 M | 0.90 MB | 0.24 MB | 5 KB | 29 ms | 0.9 ms | 39 ms | 0.01 / 0.24 ms | 0.11 / 0.19 ms |
| catalog | 5,000 | 1.0 M | 4.0 MB | 1.2 MB | 23 KB | 130 ms | 5 ms | 240 ms | 0.04 / 0.65 ms | 0.62 / 1.2 ms |
| catalog | 16,951 | 3.5 M | 12.9 MB | 4.0 MB | 72 KB | 330 ms | 15 ms | 1.1 s | 0.13 / 2.3 ms | 2.3 / 4.6 ms |
| fulltext | 100 | 0.7 M | 2.4 MB | 0.67 MB | 3 KB | 63 ms | 1.5 ms | 110 ms | 0.01 / 0.21 ms | 0.17 / 0.46 ms |
| fulltext | 1,000 | 10.4 M | 33.2 MB | 10.5 MB | 28 KB | 190 ms | 25 ms | 1.8 s | 0.10 / 3.1 ms | 3.1 / 7.7 ms |
| fulltext | 3,000 | 35.7 M | 108.6 MB | 34.4 MB | 76 KB | 700 ms | 93 ms | 6.8 s | 0.26 / 9.8 ms | 11 / 37 ms |

Both found the same records for every query (the queries are Japanese words
of two or more characters; order was not compared).

- Query time does not decide it: the scan stays under 5 ms at 16,951 catalog
  records and under 40 ms at 3,000 full texts.
- Against one index file, the scan wins on download (about a third to a
  quarter of the size) and on load.
- The index wins when it is split: the manifest plus the shards of a query
  (median 39 KB for 16,951 records, 43 KB for 1,000 full texts, see
  ../README.md) against 4.0 MB and 10.5 MB of folded text.
- Not measured: phones, a real network, memory, Latin-script queries.
