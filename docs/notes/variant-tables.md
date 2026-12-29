# 0.2: variant tables

Lab notes for item 2 of the plan ("Variant tables checked against expert
sources"). Entries are dated and appended; earlier entries are not rewritten.

## 2026-10-27: sources, rules and counts

### Goal

- Extend the Japanese table beyond the 291 hand-written pairs of 0.1, from
  official or scholarly sources whose terms allow redistribution in an MIT gem.
- Review the Chinese table (OpenCC-derived) for merges that are wrong in some
  contexts (後/后).
- Hangul: check precomposed vs. conjoining jamo; handle old Hangul written in
  the Private Use Area, which occurs in the demo data.
- Keep the tables as plain TSV that other programs can read, and regenerable.

### Sources (as verified on 2026-10-27)

| Source | Version | Where | Terms (checked at the primary source) |
|---|---|---|---|
| 常用漢字表 (Joyo Kanji Table), Cabinet Notice No. 2 | 2010-11-30 | https://www.bunka.go.jp/kokugo_nihongo/sisaku/joho/joho/kijun/naikaku/kanji/ | Official notice; not subject to copyright (Copyright Act art. 13) |
| 人名用漢字, 戸籍法施行規則 (Family Register Act Enforcement Regulations) appended table 3 (別表第三; was 別表第二) | 2010, amended 2015, 2017, 2026 | e-Gov law 322M40000010094 | Ministerial ordinance; art. 13. The kanji lists are images in e-Gov, not text |
| Unicode Han Database (Unihan), UAX #38 rev. 41 | Unicode 18.0.0 (files dated 2026-07-31) | https://www.unicode.org/Public/18.0.0/ucd/Unihan.zip, SHA-256 4c93ea9c… | Unicode License v3 (https://www.unicode.org/license.txt), OSI-approved; notice in LICENSE-Unicode |
| OpenCC TSCharacters.txt, STCharacters.txt | commit 2939943b | https://github.com/BYVoid/OpenCC | Apache-2.0 (LICENSE-OpenCC, as in 0.1) |
| hypua crate table, by kiwiyou | commit 7e47655 (2020-03-29), crate 0.2.0 | https://github.com/kiwiyou/hypua | Unlicense (public domain dedication) |
| hypua2jamo, by mete0r (used only to cross-check) | 0.7 (PyPI) | https://github.com/mete0r/hypua2jamo | LGPL-3.0-or-later; "based on KTUG Hanyang PUA Table Project" |
| KTUG Hanyang PUA Table Project | completed c. 2006–2008; page archived 2024-10-12 | http://faq.ktug.org/faq/HanyangPuaTableProject (server down since 2024-12-07; read via web.archive.org) | No license stated on the page |
| 文字情報基盤 MJ縮退マップ (IPA / 文字情報技術促進協議会) | Ver. 1.2.0 | https://moji.or.jp/mojikiban/map/ | CC BY-SA 2.1 JP — **not used** (see below) |

Unihan carries the official lists as machine-readable fields, which is why it
is used for them: `kJapaneseOldVariant` (the bracketed old forms of the Joyo
Kanji Table, 364 pairs), `kJoyoKanji` with a code point (the JIS X 0208 form of
the 4 kanji whose Joyo form is JIS X 0213-only: 剝, 𠮟, 塡, 頰), and
`kJinmeiyoKanji` with a code point (230 variant links of the Jinmeiyo list:
part 2 "old forms of Joyo kanji" plus the pairs joined by "―" in part 1, which
the regulation glosses as "相互の漢字が同一の字種"). `kZVariant` (180 directed
links; "the same abstract shape encoded multiple times ... identical
semantics", UAX #38) covers characters outside both lists.

### Rules

Japanese (`ja`, default): fold when a source says the two are one character
(字種): Joyo brackets, Joyo two forms, Jinmeiyo links, kZVariant, and 19
hand-written glyph variants kept from 0.1 (`data/src/ja-extra.tsv`).
Each class folds to one member, preferring: the JIS X 0208 form of a Joyo
kanji (剥 over 剝) > a Joyo kanji > a 0.1 target > a Jinmeiyo kanji that is
not itself a variant > a JIS X 0208 character > the rest; ties by code point.
So the folded form of every 0.1 pair is unchanged. Entries whose source is a
compatibility ideograph are left out: NFKC runs first and they never reach
the table.

Dropped from 0.1: 籐→藤 (rattan vs. wisteria: two words), 聯→連 and 彎→湾
(substitutions of the 1956 list 同音の漢字による書きかえ, not variants; 聯
and 連 are also distinct in Chinese, which the default table meets too).

Chinese: `zh` is unchanged from 0.1 (backward compatible: indexes stored with
`zh` keep working). New `zh-safe` keeps a pair 繁→简 only if
1. the Simplified form converts back (STCharacters) to that Traditional
   character and no other — this drops 發/髮→发, 歷/曆→历;
2. the Simplified form is not itself a Traditional character — drops
   後→后, 幹→干, 麵→面, 裡→里, 鬆→松, 隻→只, 範→范, 製→制;
3. the Traditional character has a single Simplified form;
4. not both sides are Japanese kanji (Joyo/Jinmeiyo, after `ja`) that
   Japanese keeps apart — drops 機→机, 憐→怜, 棲→栖, 莊→庄. Pairs such as
   貓→猫, 腳→脚 stay: there the Simplified form is also the Japanese form.

Korean: Hangul syllables and conjoining jamo need no table: NFKC composes
modern L+V(+T) into syllables, in Ruby and in JavaScript alike. Compatibility
jamo (ㅎㅏㄴ) become conjoining jamo and an initial+vowel pair composes (하);
a following compatibility consonant stays an initial (ᄂ), not a final.
The KS X 1001 duplicate hanja (U+F900..) fold to unified ideographs by NFKC.
Korean-specific hanja variants are therefore not added: Korean uses the
traditional forms that `ja` and `zh` already link, and the duplicates are
handled by NFKC. Old Hangul in the Hanyang PUA: new opt-in table `ko`.

### Counts

| Table | Pairs | Notes |
|---|---|---|
| `ja` | 409 (0.1: 291) | by source of the variant: joyo 302, jinmei 21, joyo-jis 4, zvariant 68, extra 14; 395 classes; no class holds two Joyo kanji |
| `zh` | 3,202 | identical to 0.1 (regenerated byte for byte) |
| `zh-safe` | 2,767 | dropped from zh: 209 several Traditional, 181 Simplified is also Traditional, 20 same with no ST entry, 21 several Simplified, 4 both Japanese kanji |
| `ko` | 5,660 | U+E0BC..U+F8F7 → 1 to 3 jamo (361 / 2,753 / 2,546 by length); 1,342 contain a precomposed syllable after NFKC |

Groups of Joyo/Jinmeiyo kanji that `ja` keeps apart but a combination merges:
`[ja, zh]` 45 (丑醜 並併 云雲 后後 発髪 机機 暦歴 面麺 裏裡里 …), `[ja, zh-safe]` 0.

Gzipped browser script (`Zlib.gzip` level 9, this branch):

| Tables | gzip | raw |
|---|---|---|
| none | 6.3 KB | 18.6 KB |
| ja (0.1 table) | 7.8 KB | 21.0 KB |
| ja | 9.0 KB | 23.5 KB |
| ja, zh-safe | 24.1 KB | 55.8 KB |
| ja, zh | 25.9 KB | 60.6 KB |
| ko | 33.3 KB | 110.0 KB |
| ja, ko | 36.1 KB | 115.0 KB |
| ja, zh-safe, ko | 50.4 KB | 147.3 KB |

`ko` is opt-in for size and because other projects use the PUA for other
things (Japanese gaiji).

### Old Hangul in the demo data

cb-ja-demo `_data/utokyo-agri.csv` has 11 PUA characters, 6 distinct:
U+E97D ᄉᆞ (5×: 가ᄉᆞ[歌辭], 계녀ᄉᆞ[戒女詞], 어부ᄉᆞ[漁父詞], …), U+E3A8 ᄃᆡ (2×,
ᄃᆡ셩훈몽젼[大聖訓蒙傳]), U+E98B ᄉᆞᆷ (이십ᄉᆞᆷ일[二十三日]), U+F1FC ᄌᆞ (경ᄌᆞ[庚子]),
U+F212 ᄌᆡ (셰ᄌᆡ[歳在]), U+F537 ᄒᆞ. Every reading fits the hanja gloss next to
it, which identifies the convention as the Hanyang PUA (HWP / Hanyang fonts).

### 1→many folding

A PUA character folds to up to three jamo. In Ruby the table value is simply a
longer string; offsets count characters of the folded text in both Ruby and
the browser, so tokens line up. The browser's highlighter (`matchRanges`) used
to assume one folded character per original character; it now records, for
each folded code point, the range of original characters it came from, so a
query in standard jamo marks the PUA character and the other way round.

Found on the way: the highlighter normalized each character alone, so text
stored as conjoining jamo (ᄒ+ᅡ+ᆫ) or half-width kana with a sound mark (ｶﾞ)
was not highlighted for 한 or が, although search found it. It now normalizes
a base character together with the following vowel/final jamo or combining
marks. Tests: `test_highlight_*` in test/test_runtime.rb (two of them fail on
0.1's runtime).

### Rejected options

- MJ縮退マップ (IPA): the best source for variants beyond JIS, but CC BY-SA
  2.1 JP. A derived table would have to be share-alike, which does not fit an
  MIT gem's data directory. Could be an external, user-supplied table.
- Unihan `kSemanticVariant` / `kSpecializedSemanticVariant`: "similar or
  identical meaning", "only in certain contexts" — would merge distinct words.
- Changing `zh` to the safe subset: an index stored with `zh` and searched
  with the new table would silently miss matches (the index records only
  table names). Added `zh-safe` instead.
- hypua2jamo's packed tables (LGPL) as the shipped source: share-alike-like
  terms for the data file. Used only to cross-check: its composed table
  (p2jc) equals the hypua crate table for all 5,660 entries; hypua2jamo has
  one extra code point, U+F86A, mapped to the empty string.
- Choosing old forms as the folded form (圖 rather than 図): changes every 0.1
  index for no gain in recall.

### Non-obvious facts

- e-Gov's text of the regulation renumbered the kanji table from 別表第二 to
  別表第三 and gives the kanji only as images.
- Unihan `kJoyoKanji` holds a code point (not a year) on the JIS X 0208 form of
  the 4 Joyo kanji whose official form is JIS X 0213-only; UAX #38 describes
  this as "the code point of the JIS X 0208 variant".
- The KTUG wiki server has been down since 2024-12-07 (notice on the site);
  the table project page survives on web.archive.org (EUC-KR).
- NFKC composes a modern initial+vowel even when an old final follows
  (ᄀ+ᅱ+ᇰ → 귀+ᇰ). The `ko` table stores values in this form so that they match
  queries typed either way.

### Not checked

- No native-speaker review yet: docs/review/korean-checklist.md and
  docs/review/japanese-chinese-checklist.md are prepared.
- The 230 Jinmeiyo links were not compared one by one with the images of the
  regulation; Unihan's transcription is trusted.
- The provenance of the KTUG table: written by volunteers (DohyunKim, Karnes,
  JungshikShin, 원신, moosoy, MadToad per the archived page) with no license.
  The hypua author's public-domain dedication covers the author's own rights
  only. A mapping of code points to jamo is largely factual, but whether it
  is protected (e.g. as a database) in Korea is not checked. Asking KTUG or
  the volunteers for an explicit license would settle it.
- A PUA character followed by a stored standard jamo that would compose with
  its last jamo (rare) is not recomposed after folding.
- Ruby and Node may use different Unicode versions for NFKC; characters new in
  Unicode 16–18 are not tested.
- Index files do not record a digest of the tables, so an index built with the
  0.1 `ja` table and searched with this one can miss the 121 new pairs and
  still match the 3 dropped ones until it is rebuilt.

## 2026-10-28: tables of your own

Why: the specialist review planned for the tables cannot settle how wide a
site should fold, because that depends on the material. A Chinese-classics
catalogue built earlier with Elasticsearch shows it: one database folded a
list of a few thousand groups maintained by its librarians, a sister database
used a much wider synonym list (家 with 像, 宴 with 燕), and the two gave
different results for the same query. So the shipped tables stay narrow and a
site can bring its own list.

What: any `variants` entry that is not a built-in name is a file, relative to
the site's folder (Jekyll, Bridgetown) or the current folder. Format: one
group per line, tab-separated, the target first (the format such itaiji lists
already have; Elasticsearch mapping char_filters use the same idea). Cells are
folded before use (NFKC etc.), so a compatibility ideograph is not silently
dead, and a cell that NFKC already turns into the target (㍿ → 株式会社) is
dropped. Variant cells must be one character after folding: the normalizer
replaces single characters. The index records the entry as written, never the
absolute path (it is published). The 1.0 digest already covers table
contents, so an edited file makes old indexes fail to load instead of
silently missing matches.

Wider sources checked for shipping, and why not:

- CHISE / cjkvi-variants (github.com/cjkvi/cjkvi-variants, about 51,700
  pairs): the widest; the files carry "Copyright (c) 2014 CJKVI Database" and
  the repository has no licence file (checked 2026-10-28), so it cannot be
  redistributed in the gem. Its koseki-variants.txt links 宴 and 燕. A site may use it as its
  own table after checking the terms.
- 表外漢字字体表 (2000, Council on the National Language report): an official
  text, usable, but it has only 22 simplified-form pairs (hyogai/variant in
  cjkvi-variants' hyogai-variants.txt); not added yet.
- GlyphWiki: its dump (name | related | data) has no variant sets; `related`
  maps a glyph to one Unicode character.

Tests: test_normalizer (format, combining with ja, digest, errors),
test_runtime (Ruby and the browser fold a table file identically),
test_jekyll (path relative to the site), test_updates (load with normalizer:).
108 runs pass (the 2 Bridgetown ones skip in the main bundle and pass with
gemfiles/bridgetown.gemfile).

Size with a list of thousands of pairs, measured with cjkvi-variants.txt
(3,105 pairs, "variant,cjkvi/variant,target" turned into "target<TAB>variant";
used locally only, not shipped): `ja` alone 409 map entries, the table built
in 0.01 s, browser script 11.2 KB (gzip -9 of the generated script; README's
9.0 KB is measured differently); `ja` + the list 3,467 entries, 0.05 s,
28.7 KB. So about 6 bytes gzipped per entry. That list folds 燕 to 㷼, not to
宴, so it does not merge 宴 and 燕 by itself.

## 2026-10-28: variation selectors are dropped

Found while trying 1.1.0 with a librarian-maintained itaiji list of 7,426
groups (used locally only): one group has a cell written as 珊 + U+E0100 (an
ideographic variation sequence), and the whole table failed to load with "is
not one character". The text side had the same gap: a selector is neither CJK
nor a separator, so it ended the CJK run, and 「珊瑚」 did not find
「珊\u{E0100}瑚」 (the bigram 珊瑚 was never made).

What: after NFKC and lowercase, VS1–VS16 (U+FE00–U+FE0F) and VS17–VS256
(U+E0100–U+E01EF) are deleted, in Ruby and in the browser script. NFKC keeps
them, so this is a step of its own. A selector only picks a glyph of the
character before it, which is below what a search should tell apart; the
table cells then fold to the character itself (the 珊 + IVS cell becomes 珊
and is dropped as equal to the target). 々 after a selector repeats the
character. `highlight` / `excerpt` give the selector to the character before
it, so a mark never splits a variation sequence.

Rejected: keeping the selector and only skipping it in the tokenizer (the
normalized text, filter keys and table cells would still differ by it);
treating a sequence as its own variant (a site that wants 珊 and 珊 + IVS
apart is not a search case we know of). Not included: Mongolian free
variation selectors (U+180B–U+180D, U+180F), as the tokenizer does not treat
Mongolian as CJK anyway.

Measured: the list above loads with the change (9,703 map entries with ja),
and fails on main. normalize over 720,000 characters: 0.21–0.22 s on main,
0.22–0.23 s with the deletion (Ruby 4.0.1, three runs each).

Tests: test_normalizer (selectors dropped, 々 after one, a table cell with
one), test_runtime (the browser folds and splits the same samples as Ruby;
highlight keeps the selector inside the mark, same as Ruby). 113 runs pass.
Indexes built before this keep the selectors in their tokens and should be
rebuilt when the text has any (the digest does not change: it covers the
tables, not the folding steps).

## 2026-11-27: [ja, zh] chains unrelated kanji

Why: the plan change in #22 (tables from sources, plus a site's own table)
should be checked on real collections. Three prototype sites, each a
CollectionBuilder copy of an institution's catalogue (about 1,600–2,800
records of Japanese material), had been set up with `variants: [ja, zh]`.

Measured: every character of the indexed fields (config-search.csv) was
folded with each setting and counted. With [ja, zh], 337 / 572 / 638 distinct
characters fold (18,554 / 33,349 / 23,784 occurrences). With [ja, zh-safe],
290 / 500 / 553 (13,492 / 27,124 / 19,694).

Found: with both tables, characters that neither table links fold together.
面 and 麺, 歴 and 暦, 庄 and 荘, 娘 and 嬢, 髪 and 発, 据 and 拠, 岩 and 巖. Two
ways:
- one old form goes to different targets: 麵 is 面 in zh and 麺 in ja, so the
  groups of 面 and 麺 join;
- two old forms share a simplified form: 歷 → 历 and 曆 → 历 in zh, and ja
  sends them to 歴 and 暦, so those join.
Each table alone keeps the pairs apart; [ja, zh-safe] keeps all of them apart.
On one site the query 麺 found 674 records, all of them for 面.
The zh table alone also merges 機/机, 係/系 and 後/后, which are different
words in Japanese (机 found 748 records there).

Cost of zh-safe: pairs that are safe for Japanese text but not 1-to-1 in
Chinese are lost, e.g. 录 (錄 and 彔), so 实录 no longer finds 実録. Also lost:
Japanese variants that only the zh table had (敎 → 教, 舘 → 館). These are the
case for a site's own table (1.1).

Changed: the three sites now use [ja, zh-safe].

Open: [ja, zh] gives no hint of the chaining. Options: say so in the README
next to the table list, or warn at build time when a group holds two
characters that each table keeps apart. Not decided.

## 2026-12-18: the README warns against [ja, zh]

Decided: the open point of 2026-11-27 is settled with the README only, in
English and Japanese. The setup examples now use [ja, zh-safe].
Not chosen: a warning at build time. [ja, zh] is a valid choice for some
sites (it finds 実録 from 实录), and they would see the warning at every build.

## 2026-12-19: first answer on C2 and C3 (Chinese reader)

A researcher in Japanese linguistics whose first language is Chinese answered
checklist items C2 and C3 by email (asked in Japanese, 2026-12-18).

- C3: a query 发展 should also find 發展. 发 stands for both 發 and 髮, so some
  hits will be unrelated, but missing relevant records is worse.
- C2: a query 后 should also find records with 後 (e.g. 以後), for the same
  reason.
- General view: in searching research material, a few unrelated hits are
  acceptable; the reader checks each result and picks what is needed. Recall
  matters more than precision.

This is the opposite of the choice made on 2026-11-27 ([ja, zh-safe] on the
three sites), but the two answer different questions. The question here was
about a Chinese query; the 2026-11-27 problem was a Japanese query (机 finding
748 records of 機, 麺 finding 面).

Idea, not tried: expand Simplified-only characters on the query side,
one-to-many (发 → 发|發|髮), and keep the index folded with [ja, zh-safe].
发 is not a Japanese kanji, so Japanese queries are unaffected. 后 and 机 are
Japanese kanji, so the same expansion would bring back the 2026-11-27 problem
for them; they need a separate decision (后 → 後 adds little noise in Japanese
text, 机 → 機 adds a lot). Needs counts on the three sites before deciding.

Not known: one reader so far; C1, C4–C6 and the Japanese items are unanswered.

## 2026-12-19: counts for query-side expansion on the three sites

Measured: the same three sites as on 2026-11-27 (1,610 / 1,700 / 2,764
records, indexed fields of config-search.csv), folded with [ja, zh-safe]. For
every Simplified character S that zh links to a Traditional form and zh-safe
does not (336 characters), a query S was expanded to S plus each Traditional
source, and the records containing each were counted. S was called Japanese
if it is a Joyo or Jinmeiyo kanji (Unihan 18.0 kJoyoKanji, kJinmeiyoKanji) or
a form in the ja table: 119 are, 217 are Simplified-only.

| | site 1 | site 2 | site 3 |
|---|---|---|---|
| Simplified-only S that gain records | 68 | 53 | 39 |
| records added, summed over those S | 1,023 | 1,557 | 568 |
| Japanese S that gain records | 25 | 22 | 12 |
| records added, summed over those S | 1,228 | 1,822 | 776 |

Simplified-only: before expansion these queries find nothing (no Simplified
text in the records), so every added record is a record a Chinese query now
reaches: 团 → 団 404, 查 → 査 175, 种 → 種 156, 录 → 録 148, 个 → 個 133,
发 → 発 25 / 33. Unrelated hits come only where S has two sources and both
occur: 复 (復 62, 複 9), 并 (並 41, 併 21), 个 (個 132, 箇 1), 冲 (沖 3, 衝 2),
发 (發 25, 髮 1), 历, 汇, 钟. Small, and the kind of noise the reader on
2026-12-19 accepted. Japanese queries never contain these characters.

Japanese S: the added records are mostly noise for a Japanese query. 系 → 係
828, 机 → 機 747 / 323, 据 → 據 350, 采 → 採 275 / 102, 志 → 誌 172,
后 → 後 57 / 158 / 7, 制 → 製 94. A query cannot tell a Chinese 后 from a
Japanese 后.

Claim candidate: on Japanese collections, one-to-many expansion of
Simplified-only characters at query time gives Chinese queries the recall a
Chinese reader asked for, without changing any Japanese query (table above).

Not tried: implementing it. The index stays as it is; only the query side
(Ruby and the browser runtime) would change. Not decided: whether 后 (and
other Japanese S) should be expanded too, perhaps only when the query has
other Simplified-only characters. Counts and script are kept outside the
repository (site data).

## 2026-12-19: correction to the counts above

The split above counted S as Japanese only if it is Joyo, Jinmeiyo or in the
ja table. Old records use other kanji too: 舍, 游, 烟, 迹, 并, 冢, 雕 occur in
the Japanese text of the three sites, and expanding them would change
Japanese queries (宿舍 would find 捨). Recounted with JIS X 0208 (Unihan
kJis0) added to the Japanese set: 173 S are Japanese, 163 Simplified-only.

| | site 1 | site 2 | site 3 |
|---|---|---|---|
| Simplified-only S that gain records | 50 | 37 | 27 |
| records added, summed over those S | 907 | 1,274 | 476 |
| Japanese S that gain records | 43 | 38 | 24 |
| records added, summed over those S | 1,344 | 2,105 | 868 |

Moved to the Japanese side by this: 个 价 冢 冲 几 厂 咸 奸 并 广 愿 挂 杰 泄
游 溯 烟 舍 范 苹 荐 迹 雕 吊 愈. With the JIS rule, of the 163 Simplified-only
S, those that occur in the records (说 40, 馆 140, 绿 51, …) already fold to
their Traditional form through zh-safe, so expanding them adds nothing; the
one exception is 开 in one record. Unrelated hits that remain: 复 (復 62,
複 9), 发 (發 25, 髮 1), 历, 汇, 钟. 团 → 団 (404), 查 → 査 (175),
录 → 録 (148) are unchanged.

The claim candidate above stands with "Simplified-only" read as "not in JIS
X 0208". Still not known: whether the added records are relevant (counted by
character, not judged), and whether Chinese readers search these sites at all.

## 2026-12-19: expand: [zh] implemented, checked on one site

Added `expand: [zh]` (data/zh-expand.tsv, 163 characters; query side only,
off by default). Checked on site 2 (1,700 records) with [ja, zh-safe], Ruby
searcher and the browser runtime under Node give the same counts:

| query | without expand | with expand |
|---|---|---|
| 团体 | 0 | 125 |
| 记录 | 0 | 53 |
| 历史 | 0 | 105 |
| 复 | 0 | 67 |
| 发 | 0 | 33 |
| 机 (Japanese) | 1 | 1 |
| 后 (Japanese) | 2 | 2 |

Highlighting 发展 复 in 工学部の發展と復旧 marks 發展 and 復.
