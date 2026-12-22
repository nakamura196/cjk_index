# frozen_string_literal: true

# Builds the data for the comparison of the index with a sequential scan.
#
# Usage (from the repository root):
#   ruby -Ilib bench/scan/build.rb OUT aozora:catalog:<path>:1000 [more sources, see bench/corpus.rb]
#
# Writes to OUT (not committed), for each source:
#   <name>/index.json       the index, one file
#   <name>/normalized.json  [[ref, title, author, text], ...], folded as the index folds
#   <name>/raw.json         the same, not folded
#   <name>/meta.json        sizes (gzip level 9), queries and boosts
# and cjk-index.js, the browser runtime.

require "cjk_index"
require "fileutils"
require "json"
require "tmpdir"
require "zlib"
require_relative "../corpus"

out, *specs = ARGV
abort "usage: build.rb OUT SOURCE [SOURCE ...]" if specs.empty?
FileUtils.mkdir_p(out)
File.write(File.join(out, "cjk-index.js"), CJKIndex::Runtime.source)
gz = ->(s) { Zlib.gzip(s, level: 9).bytesize }

specs.each do |spec|
  src = Corpus.load(spec)
  dir = File.join(out, src.name.tr(" ", "-"))
  FileUtils.mkdir_p(dir)
  builder = CJKIndex::Builder.new(fields: src.fields, boosts: src.boosts)
  src.docs.each { |ref, d| builder.add(ref, d) }
  index = builder.to_json
  norm = CJKIndex::Normalizer.new
  rows = ->(&f) { JSON.generate(src.docs.map { |ref, d| [ref, *src.fields.map { |k| f.call(d[k].to_s) }] }) }
  normalized = rows.call { |s| norm.normalize(s) }
  raw = rows.call { |s| s }
  manifest = Dir.mktmpdir do |tmp|
    builder.write_split(File.join(tmp, "s"))
    gz.call(File.read(File.join(tmp, "s", "index.json")))
  end
  File.write(File.join(dir, "index.json"), index)
  File.write(File.join(dir, "normalized.json"), normalized)
  File.write(File.join(dir, "raw.json"), raw)
  meta = { name: src.name, docs: src.docs.size, chars: src.docs.sum { |_, d| src.fields.sum { |k| d[k].to_s.size } },
           index_gzip: gz.call(index), normalized_gzip: gz.call(normalized), raw_gzip: gz.call(raw),
           split_manifest_gzip: manifest, fields: src.fields, boosts: src.boosts, queries: src.queries }
  File.write(File.join(dir, "meta.json"), JSON.generate(meta))
  puts meta.except(:queries, :fields, :boosts).to_json
end
