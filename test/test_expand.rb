# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "tmpdir"

# Query-side expansion of Simplified characters (expand: [zh]).
class TestExpand < Minitest::Test
  TABLES = %w[ja zh-safe].freeze
  DOCS = {
    "a" => "發展の歴史",
    "b" => "発展の歴史",
    "c" => "以後の話",
    "d" => "機械の話",
    "e" => "復興と複雑",
    "f" => "頭髮と頭髪",
    "g" => "发展中"
  }.freeze
  QUERIES = %w[发展 后 机 复 发 髪 発展 复兴 发展中].freeze

  def normalizer(expand) = CJKIndex::Normalizer.new(tables: TABLES, expand: expand)

  def builder(expand)
    b = CJKIndex::Builder.new(fields: %w[title], normalizer: normalizer(expand))
    DOCS.each { |ref, title| b.add(ref, "title" => title) }
    b
  end

  def refs(expand, query) = CJKIndex::Searcher.new(builder(expand)).search(query).map { |r| r[:ref] }.sort

  def test_chinese_query_finds_traditional_and_japanese_forms
    assert_equal %w[a b g], refs(%w[zh], "发展")
    assert_equal %w[a b], refs(%w[zh], "發展"), "a Traditional query is not widened"
  end

  def test_off_by_default
    assert_equal %w[g], refs([], "发展")
    assert_equal [], refs([], "复")
  end

  def test_japanese_characters_are_not_expanded
    assert_equal [], refs(%w[zh], "后")
    refute_includes refs(%w[zh], "机"), "d"
    refute_includes refs(%w[zh], "后"), "c"
  end

  def test_one_character_with_two_sources
    assert_equal %w[e], refs(%w[zh], "复")
    assert_equal %w[e], refs(%w[zh], "复兴")
    assert_includes refs(%w[zh], "发"), "a"
  end

  def test_expanded_matches_weigh_less
    b = CJKIndex::Builder.new(fields: %w[title], normalizer: normalizer(%w[zh]))
    b.add("trad", "title" => "發展の歴史")
    b.add("simp", "title" => "发展的歴史")
    s = CJKIndex::Searcher.new(b)
    scores = s.search("发展").to_h { |r| [r[:ref], r[:score]] }
    assert_operator scores["trad"], :<, scores["simp"]
    assert_in_delta scores["simp"] * CJKIndex::Searcher::EXPANDED, scores["trad"], 1e-9
  end

  def test_expansion_skips_already_folded_and_empty_entries
    exp = normalizer(%w[zh]).expansion
    assert_empty exp.select { |_, v| v.empty? }
    refute exp.key?("浄"), "净 folds to Joyo kanji 浄 under [ja, zh-safe] and must not expand 浄"
    assert_equal %w[浄土], normalizer(%w[zh]).spellings("浄土")
  end

  def test_expand_does_not_touch_the_index
    on = builder(%w[zh])
    off = builder([])
    assert_equal normalizer([]).digest, normalizer(%w[zh]).digest
    assert_equal off.to_h.reject { |k, _| k == "expand" }, on.to_h.reject { |k, _| k == "expand" }
    assert_equal %w[zh], on.to_h["expand"]
    refute off.to_h.key?("expand")
    assert_equal normalizer([]).normalize("发展"), normalizer(%w[zh]).normalize("发展")
  end

  def test_searcher_reads_expand_from_the_index
    json = builder(%w[zh]).to_json
    assert_equal %w[a b g], CJKIndex::Searcher.new(json).search("发展").map { |r| r[:ref] }.sort
  end

  def test_highlight
    n = normalizer(%w[zh])
    assert_equal "<mark>發展</mark>と<mark>発展</mark>", CJKIndex.highlight("發展と発展", "发展", normalizer: n)
    assert_equal "發展", CJKIndex.highlight("發展", "发展", normalizer: normalizer([]))
    assert_equal "以後", CJKIndex.highlight("以後", "后", normalizer: n)
  end

  def test_spellings_are_capped
    n = normalizer(%w[zh])
    assert_operator n.spellings("发复发复发复发复").length, :<=, CJKIndex::Normalizer::MAX_COMBINATIONS
    assert_equal %w[发展], normalizer([]).spellings("发展")
  end

  def test_unknown_table
    assert_raises(ArgumentError) { CJKIndex::Normalizer.new(expand: %w[nope]) }
  end

  def test_table_file
    path = File.expand_path("../data/zh-expand.tsv", __dir__)
    rows = File.readlines(path, chomp: true, encoding: "UTF-8").reject { |l| l.start_with?("#") || l.empty? }
    assert_equal 163, rows.length
    chars = rows.map { |l| l.split("\t").first }
    assert_empty chars & %w[后 机 系 舍 游 并 个]
    assert_includes chars, "发"
  end

  def test_runtime_source_bakes_the_expansion
    out = CJKIndex::Runtime.source(normalizer: normalizer(%w[zh]))
    assert_includes out, '"发":["発","髪"]'
    refute_includes CJKIndex::Runtime.source(normalizer: normalizer([])), "发"
  end

  # --- the browser script gives the same answers --------------------------

  def run_node(script, input, expand)
    skip "node is not installed" unless system("node", "--version", out: File::NULL, err: File::NULL)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "cjk-index.js"), CJKIndex::Runtime.source(normalizer: normalizer(expand)))
      File.write(File.join(dir, "run.js"), script)
      out, err, status = Open3.capture3("node", File.join(dir, "run.js"), stdin_data: JSON.generate(input))
      assert status.success?, err
      JSON.parse(out)
    end
  end

  def test_runtime_agrees_with_ruby
    [%w[zh], []].each do |expand|
      b = builder(expand)
      js = run_node(<<~JS, [b.to_h, QUERIES], expand)
        const c = require('./cjk-index.js');
        const [data, queries] = JSON.parse(require('fs').readFileSync(0, 'utf8'));
        const idx = new c.Index(data);
        console.log(JSON.stringify(queries.map(q => idx.search(q).map(r => [r.ref, r.score]))));
      JS
      s = CJKIndex::Searcher.new(b)
      ruby = QUERIES.map { |q| s.search(q).map { |r| [r[:ref], r[:score]] } }
      assert_equal ruby, js, "expand #{expand.inspect}"
    end
  end

  def test_runtime_runs_when_the_index_says_otherwise
    js = run_node(<<~JS, [builder([]).to_h], %w[zh])
      const c = require('./cjk-index.js');
      const [data] = JSON.parse(require('fs').readFileSync(0, 'utf8'));
      console.log(JSON.stringify(new c.Index(data).search('发展').map(r => r.ref).sort()));
    JS
    assert_equal %w[a b g], js
  end

  def test_runtime_highlight_agrees_with_ruby
    texts = ["發展と発展", "以後", "復興と複雑", "發展"]
    n = normalizer(%w[zh])
    js = run_node(<<~JS, [texts, QUERIES], %w[zh])
      const c = require('./cjk-index.js');
      const [texts, queries] = JSON.parse(require('fs').readFileSync(0, 'utf8'));
      console.log(JSON.stringify(texts.map(t => queries.map(q => [c.highlight(t, q), c.excerpt(t, q, 6)]))));
    JS
    ruby = texts.map { |t| QUERIES.map { |q| [CJKIndex.highlight(t, q, normalizer: n), CJKIndex.excerpt(t, q, 6, normalizer: n)] } }
    assert_equal ruby, js
    assert_equal "<mark>發展</mark>と<mark>発展</mark>", js[0][0][0]
  end

  def test_runtime_split_index
    b = builder(%w[zh])
    Dir.mktmpdir do |dir|
      files = {}
      b.each_split_file(shard_size: 40) { |name, content| files[name] = content }
      manifest = JSON.parse(files.fetch(CJKIndex::Builder::MANIFEST))
      js = run_node(<<~JS, [manifest, files], %w[zh])
        const c = require('./cjk-index.js');
        const [manifest, files] = JSON.parse(require('fs').readFileSync(0, 'utf8'));
        const idx = new c.Index(manifest, { loadShard: f => Promise.resolve(JSON.parse(files[f])) });
        idx.searchAsync('发展').then(r => console.log(JSON.stringify(r.map(x => x.ref).sort())));
      JS
      assert_equal %w[a b g], js
      s = CJKIndex::Searcher.new(manifest, load_shard: ->(f) { JSON.parse(files[f]) })
      assert_equal %w[a b g], s.search("发展").map { |r| r[:ref] }.sort
    end
  end
end
