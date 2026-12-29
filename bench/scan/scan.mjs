// Compares the index with a sequential scan, with the browser runtime under
// Node, on the data written by build.rb.
//
//   node bench/scan/scan.mjs OUT [name ...]
//
// index:  JSON.parse + new Index, then idx.search(q)
// scan:   JSON.parse of the already folded text, then for each query fold the
//         query and look for it in every field of every record (indexOf),
//         score = occurrences x field boost, sorted by score
// split:  the split index. Each trial starts from a freshly loaded manifest, so
//         searchAsync fetches and parses the shards of the query, as a first
//         search on a page does. fetch is answered from memory (no network
//         time); bytes are the gzip sizes of the files. "session" is all the
//         queries one after another on one page, each shard fetched once.
// fold:   what folding the raw text costs in the browser; add it once to the
//         load when the folded text is not shipped, or to every query when
//         nothing is kept
//
// The two are timed alternately. The minimum over the trials is kept, since
// other processes on the machine can only make a trial slower.
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';

const [out, ...names] = process.argv.slice(2);
vm.runInThisContext(fs.readFileSync(path.join(out, 'cjk-index.js'), 'utf8'));
const CJKIndex = globalThis.CJKIndex;
const now = () => performance.now();
const median = (xs) => { const s = [...xs].sort((a, b) => a - b); return s[Math.floor(s.length / 2)]; };
const best = (f, trials) => { let m = Infinity; for (let i = 0; i < trials; i++) { const t = now(); f(); m = Math.min(m, now() - t); } return m; };

function scan(rows, boosts, query) {
  const q = CJKIndex.normalize(query);
  const hits = [];
  for (const row of rows) {
    let score = 0;
    for (let f = 1; f < row.length; f++) {
      let at = row[f].indexOf(q);
      while (at !== -1) { score += boosts[f - 1]; at = row[f].indexOf(q, at + q.length); }
    }
    if (score) hits.push([row[0], score]);
  }
  return hits.sort((a, b) => b[1] - a[1]);
}

async function split(dir, meta) {
  const text = Object.fromEntries(Object.keys(meta.split_gzip).map((f) => [f, fs.readFileSync(path.join(dir, 'split', f), 'utf8')]));
  const base = 'https://example.test/';
  let fetched = [];
  globalThis.fetch = (url) => {
    const f = String(url).replace(base, '');
    fetched.push(f);
    return Promise.resolve({ ok: true, json: () => Promise.resolve(JSON.parse(text[f])) });
  };
  const size = (files) => files.reduce((n, f) => n + meta.split_gzip[f], 0);
  const out = { ms: [], bytes: [], files: [], refs: [], load: Infinity };
  for (const q of meta.queries) {
    let ms = Infinity, results;
    for (let i = 0; i < 15; i++) {
      let t = now();
      const idx = await CJKIndex.load(`${base}index.json`);
      out.load = Math.min(out.load, now() - t);
      fetched = [];
      t = now();
      results = await idx.searchAsync(q);
      ms = Math.min(ms, now() - t);
    }
    out.ms.push(ms); out.bytes.push(size(fetched)); out.files.push(fetched.length);
    out.refs.push(new Set(results.map((r) => r.ref)));
  }
  fetched = [];
  const page = await CJKIndex.load(`${base}index.json`);
  for (const q of meta.queries) await page.searchAsync(q);
  out.session = size(fetched);
  return out;
}

for (const name of names.length ? names : fs.readdirSync(out).filter((d) => fs.existsSync(path.join(out, d, 'meta.json')))) {
  const dir = path.join(out, name);
  const read = (f) => fs.readFileSync(path.join(dir, f), 'utf8');
  const meta = JSON.parse(read('meta.json'));
  const boosts = meta.fields.map((f) => meta.boosts[f] || 1);
  const [indexText, normText, rawText] = ['index.json', 'normalized.json', 'raw.json'].map(read);
  const load = { index: Infinity, scan: Infinity };
  for (let i = 0; i < 5; i++) {
    load.index = Math.min(load.index, best(() => new CJKIndex.Index(JSON.parse(indexText)), 1));
    load.scan = Math.min(load.scan, best(() => JSON.parse(normText), 1));
  }
  const raw = JSON.parse(rawText);
  const fold = best(() => raw.map((r) => [r[0], ...r.slice(1).map(CJKIndex.normalize)]), 3);
  const idx = new CJKIndex.Index(JSON.parse(indexText));
  const rows = JSON.parse(normText);
  const t = { index: [], scan: [] };
  const differ = [];
  for (const q of meta.queries) {
    let a = Infinity, b = Infinity;
    for (let i = 0; i < 15; i++) {
      a = Math.min(a, best(() => { for (let k = 0; k < 5; k++) idx.search(q); }, 1) / 5);
      b = Math.min(b, best(() => scan(rows, boosts, q), 1));
    }
    t.index.push(a); t.scan.push(b);
    const x = new Set(idx.search(q).map((r) => r.ref)), y = new Set(scan(rows, boosts, q).map((r) => r[0]));
    const onlyX = [...x].filter((r) => !y.has(r)).length, onlyY = [...y].filter((r) => !x.has(r)).length;
    if (onlyX || onlyY) differ.push(`${q} index+${onlyX} scan+${onlyY}`);
  }
  const s = await split(dir, meta);
  meta.queries.forEach((q, i) => {
    const x = new Set(idx.search(q).map((h) => h.ref));
    if (x.size !== s.refs[i].size || [...x].some((ref) => !s.refs[i].has(ref))) differ.push(`${q} split differs`);
  });
  const r = (x) => Number(x.toPrecision(2));
  console.log(JSON.stringify({ name, docs: meta.docs, chars: meta.chars,
    gzip_MB: { index: r(meta.index_gzip / 1e6), folded: r(meta.normalized_gzip / 1e6), raw: r(meta.raw_gzip / 1e6) },
    load_ms: { index: r(load.index), scan: r(load.scan) }, fold_ms: r(fold),
    query_ms: { index: [r(median(t.index)), r(Math.max(...t.index))], scan: [r(median(t.scan)), r(Math.max(...t.scan))],
      split: [r(median(s.ms)), r(Math.max(...s.ms))] },
    split_KB: { manifest: r(meta.split_manifest_gzip / 1e3), per_query: [r(median(s.bytes) / 1e3), r(Math.max(...s.bytes) / 1e3)],
      first_search: [r((meta.split_manifest_gzip + median(s.bytes)) / 1e3), r((meta.split_manifest_gzip + Math.max(...s.bytes)) / 1e3)],
      session: r(s.session / 1e3) },
    split_load_ms: r(s.load), requests: [median(s.files), Math.max(...s.files)], differ }));
}
