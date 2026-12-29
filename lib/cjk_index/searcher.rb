# frozen_string_literal: true

require "json"
require "set"

module CJKIndex
  # Queries an index in Ruby, with the same matching, ranking, highlighting
  # and excerpts as the browser runtime (runtime.js). The test suite runs
  # both on the same index and checks that they agree.
  #
  #   searcher = CJKIndex::Searcher.new(builder)            # or a parsed JSON index
  #   searcher.search("鳥瞰図")  # => [{ ref: "item1.html", score: 1.2, fields: ["title"] }]
  #   searcher.highlight("東京帝國大學", "帝国大学")  # => "東京<mark>帝國大學</mark>"
  #
  # The normalizer is taken from the tables the index was built with, so a
  # query folds exactly like the indexed text.
  class Searcher
    # BM25 parameters (the usual defaults, as in Lucene and Pagefind).
    K1 = 1.2
    B = 0.75
    # Score multiplier for matches found by prefix or typo expansion.
    EXPANDED = 0.6

    attr_reader :fields, :normalizer

    # index is a Builder, its to_h, or the JSON it wrote (String or parsed).
    # A Searcher made from a Builder answers for the builder's current
    # documents, also after later add, remove and update.
    # prefix: the last Latin word of a query also matches longer words.
    # typos: Latin words of 5+ letters also match words one edit away.
    #
    # path is an index file, or a split index (its directory or its
    # manifest); the shards of a split index are read as queries need them.
    def self.load(path, **options)
      path = File.join(path, Builder::MANIFEST) if File.directory?(path)
      data = JSON.parse(File.read(path, encoding: "UTF-8"))
      if data.is_a?(Hash) && data["shards"]
        dir = File.dirname(path)
        options = { load_shard: ->(file) { JSON.parse(File.read(File.join(dir, file), encoding: "UTF-8")) } }.merge(options)
      end
      new(data, **options)
    end

    # load_shard: for the manifest of a split index, a callable that returns
    # a shard (a Hash of token => posting list) given its file name.
    def initialize(index, prefix: true, typos: true, normalizer: nil, load_shard: nil)
      @prefix = prefix
      @typos = typos
      @load_shard = load_shard
      if index.is_a?(Builder)
        @builder = index
        data = index.live_data
      else
        data = index.is_a?(String) ? JSON.parse(index) : index
        unless data.is_a?(Hash) && Builder::FORMATS.include?(data["format"])
          raise ArgumentError, "cjk_index: unsupported index format #{data.is_a?(Hash) ? data['format'].inspect : data.class}"
        end
      end

      @normalizer = normalizer || @builder&.normalizer || Normalizer.new(tables: data["variants"], expand: data["expand"] || [])
      @normalizer.check!(data)

      if data["shards"] && !@load_shard
        raise ArgumentError, "cjk_index: a split index needs load_shard (or Searcher.load(directory))"
      end

      setup(data)
    end

    # Refs of the documents in the index, in index order.
    def refs
      refresh
      @refs.compact
    end

    # Names of the filters the index was built with.
    def filters
      refresh
      @filters.keys
    end

    # Every phrase of the query must occur in the document (in any field),
    # with its tokens adjacent and in order. Returns [{ ref:, score:, fields: }]
    # with the best match first; fields lists the fields that matched.
    #
    # filter: { "type" => "地図", "subject" => ["植物", "動物"], "date" => 1900..1950 }
    # keeps the documents that meet every condition: a value filter matches
    # any of the given values (folded like the query), a year filter takes a
    # Range, { "min" => 1900, "max" => 1950 } or one year. Scores do not
    # depend on the filter. With a filter, a blank query returns every
    # document that passes it, in index order, with score 0.
    def search(query, filter: nil)
      refresh
      nf = @fields.length
      n = @count
      conditions = filter && compile_filter(filter)
      qp = Tokenizer.phrases(query, normalizer: @normalizer)
      if qp.empty?
        return [] unless conditions

        return @refs.each_index.select { |doc| @refs[doc] && pass?(doc, conditions) }
                    .map { |doc| { ref: @refs[doc], score: 0.0, fields: [] } }
      end

      parts_of = Hash.new { |h, k| h[k] = [] } # doc => what each hit adds to its score
      matched_fields = Hash.new { |h, k| h[k] = [] }
      docs_so_far = nil

      qp.each_with_index do |phrase, q|
        expanded = false
        parts = phrase.each_with_index.map do |(token, offset), i|
          tokens, exp = alternatives(token, q == qp.length - 1 && i == phrase.length - 1)
          expanded ||= exp
          [offset, positions(tokens)]
        end
        return [] if parts.any? { |_, pos| pos.empty? }

        hits = match_phrase(parts)
        docs = hits.keys.map { |key| key / nf }.to_set
        docs_so_far = docs_so_far ? docs_so_far & docs : docs
        return [] if docs_so_far.empty?

        # When expansion fired, only hits that did not also match the original
        # query tokens are weighted down by EXPANDED.
        exact_keys = if expanded
                       ep = phrase.map { |token, offset| [offset, positions([token])] }
                       ep.any? { |_, pos| pos.empty? } ? Set.new : match_phrase(ep).keys.to_set
                     end

        # idf counts every document with the phrase, not only those that also
        # have the phrases before it: the order of the words does not matter.
        idf = Math.log(1 + ((n - docs.size + 0.5) / (docs.size + 0.5)))
        hits.each do |key, tf|
          weight = expanded && !exact_keys.include?(key) ? EXPANDED : 1
          doc = key / nf
          field = key % nf
          norm = 1 - B + (B * @lengths[key] / @avg_length[field])
          parts_of[doc] << (weight * @boosts[field] * idf * (tf * (K1 + 1)) / (tf + (K1 * norm)))
          matched_fields[doc] |= [@fields[field]]
        end
      end

      docs_so_far = docs_so_far.select { |doc| pass?(doc, conditions) } if conditions
      # Added smallest first, so that rounding does not depend on the order of
      # the words either and equal scores stay equal. (Not Array#sum, which
      # rounds differently from the browser.)
      scores = docs_so_far.to_h { |doc| [doc, parts_of[doc].sort.inject(:+)] }
      docs_so_far.sort_by { |doc| [-scores[doc], doc] }
                 .map { |doc| { ref: @refs[doc], score: scores[doc], fields: matched_fields[doc] } }
    end

    # Counts of the values of a filter, for a facet list: over results (as
    # returned by search, or refs) or over the whole index. Returns
    # [{ value:, count: }], the most frequent first, ties in index order.
    # Year filters count each year.
    def facets(field, results = nil)
      refresh
      filter = @filters.fetch(field.to_s) { raise ArgumentError, "cjk_index: no filter #{field}" }
      docs = if results
               results.filter_map { |r| @slot_of[r.is_a?(Hash) ? (r[:ref] || r["ref"]) : r.to_s] }
             else
               @refs.each_index.select { |doc| @refs[doc] }
             end
      counts = Hash.new(0)
      docs.each do |doc|
        value = filter[:docs][doc]
        if filter[:kind] == "year" then counts[value] += 1 unless value.nil?
        else value.each { |id| counts[filter[:keys][id]] += 1 }
        end
      end
      counts.sort_by { |key, count| [-count, filter[:rank][key]] }
            .map { |key, count| { value: filter[:display][key], count: count } }
    end

    def highlight(text, query) = CJKIndex.highlight(text, query, normalizer: @normalizer)

    def excerpt(text, query, length = 80) = CJKIndex.excerpt(text, query, length, normalizer: @normalizer)

    private

    def setup(data)
      @version = @builder&.version
      @fields = data["fields"]
      @boosts = data["boosts"]
      @refs = data["refs"]
      @lengths = data["lengths"]
      @tokens = data["tokens"]
      @encoded = data["format"] == Builder::FORMAT
      @decoded = {}
      if data["shards"]
        @shard_first = data["shards"].map(&:first)
        @shard_file = data["shards"].map(&:last)
        @shards = {}
      end
      @count = data["count"] || @refs.length
      nf = @fields.length
      avg = Array.new(nf, 0.0)
      @lengths.each_with_index { |len, i| avg[i % nf] += len if len }
      @avg_length = avg.map { |s| (v = s / [1, @count].max).zero? ? 1 : v }
      # A split index lists its Latin tokens in a file, read only for typos.
      @latin_file = data["latin"] unless @tokens
      @latin_tokens = @latin_file ? nil : @tokens.keys.select { |t| latin?(t) }.sort
      @latin_set = @latin_tokens&.to_set
      @slot_of = {}
      @refs.each_with_index { |ref, doc| @slot_of[ref] ||= doc if ref }
      @filters = (data["filters"] || {}).to_h { |name, f| [name, setup_filter(f)] }
    end

    # Filter values by document: a year, or the ids of values (value
    # filters), with the folded key of each id, the ids of each key, the
    # form to show for each key and its rank of first appearance.
    def setup_filter(f)
      if f["kind"] == "year"
        rank = {}
        f["docs"].each_with_index { |year, doc| rank[year] ||= rank.size if @refs[doc] && !year.nil? }
        return { kind: "year", docs: f["docs"], display: rank.keys.to_h { |year| [year, year] }, rank: rank }
      end

      values = f["values"]
      docs = f["docs"]
      unless values
        id_of = {}
        values = []
        docs = docs.map { |pairs| (pairs || []).map { |key, v| id_of[key] ||= (values << v).size - 1 } }
      end
      keys = values.map { |v| Builder.filter_key(v, @normalizer) }
      ids = Hash.new { |h, key| h[key] = [] }
      keys.each_with_index { |key, id| ids[key] << id }
      display = {}
      values.each_with_index { |v, id| display[keys[id]] ||= v }
      rank = {}
      docs.each_with_index do |list, doc|
        list.each { |id| rank[keys[id]] ||= rank.size } if @refs[doc]
      end
      { kind: f["kind"], docs: docs, keys: keys, ids: ids, display: display, rank: rank }
    end

    def refresh
      setup(@builder.live_data) if @builder && @builder.version != @version
    end

    # [[filter, test], ...] from a filter argument of search.
    def compile_filter(filter)
      filter.filter_map do |name, condition|
        f = @filters.fetch(name.to_s) { raise ArgumentError, "cjk_index: no filter #{name}" }
        next if condition.nil? || (condition.is_a?(Array) && condition.empty?)

        if f[:kind] == "year"
          range = case condition
                  when Range then condition
                  when Hash then (condition["min"] || condition[:min])..(condition["max"] || condition[:max])
                  else Integer(condition)..Integer(condition)
                  end
          [f, ->(year) { !year.nil? && range.cover?(year) }]
        else
          # Compares value ids, not folded strings.
          ids = Array(condition).flat_map { |v| f[:ids].fetch(Builder.filter_key(v, @normalizer), []) }.to_set
          [f, ->(list) { list.any? { |id| ids.include?(id) } }]
        end
      end
    end

    def pass?(doc, conditions) = conditions.all? { |f, test| test.call(f[:docs][doc]) }

    def latin?(token) = !token.match?(Tokenizer::CJK)

    # "doc * nf + field" => phrase occurrences for sorted [offset, positions] parts.
    def match_phrase(parts)
      parts = parts.sort_by.with_index { |(_, pos), i| [pos.size, i] }
      rare_offset, rare = parts.first
      hits = {}
      rare.each do |key, set|
        tf = set.count do |pos|
          start = pos - rare_offset
          parts.drop(1).all? { |offset, other| other[key]&.include?(start + offset) }
        end
        hits[key] = tf if tf.positive?
      end
      hits
    end

    # "doc * nf + field" => Set of positions, merged over the alternatives.
    def positions(tokens)
      nf = @fields.length
      map = {}
      tokens.each do |token|
        postings = postings(token) or next
        i = 0
        while i < postings.length
          count = postings[i + 2]
          (map[(postings[i] * nf) + postings[i + 1]] ||= Set.new).merge(postings[i + 3, count])
          i += 3 + count
        end
      end
      map
    end

    # Number of the shard that holds token (split index), or -1.
    def shard_index(token) = (@shard_first.bsearch_index { |first| first > token } || @shard_first.length) - 1

    def shard(i) = @shards[@shard_file[i]] ||= @load_shard.call(@shard_file[i])

    # The Hash that holds token's posting list if it is in the index, or nil.
    def table(token)
      return @tokens unless @shard_first

      i = shard_index(token)
      i.negative? ? nil : shard(i)
    end

    def token?(token) = !!table(token)&.key?(token)

    # The posting list of a token as [doc, field, n, pos, ...], or nil.
    def postings(token)
      list = table(token)&.[](token)
      return list unless list && @encoded

      @decoded[token] ||= Postings.decode(list, @fields.length)
    end

    # Index words that start with token, token itself left out.
    def with_prefix(token)
      unless @shard_first
        from = @latin_tokens.bsearch_index { |k| k >= token } || @latin_tokens.length
        return @latin_tokens[from..].take_while { |k| k.start_with?(token) }.reject { |k| k == token }
      end

      # In token's shard and the next ones that start with it (tokens are sorted).
      first = [shard_index(token), 0].max
      last = first
      last += 1 while last + 1 < @shard_first.length && @shard_first[last + 1].start_with?(token)
      (first..last).flat_map { |i| shard(i).keys.select { |k| k != token && k.start_with?(token) } }
    end

    def latin_tokens
      @latin_tokens ||= @load_shard.call(@latin_file).sort
    end

    # Alternatives for one query token: itself, and for Latin words the index
    # words it is a prefix of (last word only) or one edit away from.
    def alternatives(token, last)
      return expand_cjk(token) unless latin?(token)

      has = @shard_first ? token?(token) : @latin_set.include?(token)
      out = has ? [token] : []
      out.concat(with_prefix(token)) if @prefix && last
      out.concat(latin_tokens.select { |k| one_edit?(token, k) }) if @typos && !has && token.length >= 5
      [out, !out.empty? && out.first != token]
    end

    # The token, then (expand: [zh]) the index tokens made by replacing a
    # character with the folded Traditional forms it stands for (发 -> 発, 髪).
    def expand_cjk(token)
      return [[token], false] if @normalizer.expansion.empty?

      out = @normalizer.spellings(token).select { |t| t == token || token?(t) }
      out = [token] if out.empty?
      [out, out.any? { |t| t != token }]
    end

    # true when a and b differ by exactly one insertion, deletion or substitution.
    def one_edit?(a, b)
      return false if a == b || (a.length - b.length).abs > 1

      i = 0
      i += 1 while i < a.length && i < b.length && a[i] == b[i]
      if a.length == b.length then a[(i + 1)..] == b[(i + 1)..]
      elsif a.length > b.length then a[(i + 1)..] == b[i..]
      else a[i..] == b[(i + 1)..]
      end
    end
  end

  HTML_ESCAPES = { "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", '"' => "&quot;", "'" => "&#39;" }.freeze

  def self.escape_html(text) = text.gsub(/[&<>"']/, HTML_ESCAPES)

  # [start, end) ranges, in characters of the original text, where a phrase
  # of the query occurs after normalization.
  def self.match_ranges(text, query, normalizer: Normalizer.default)
    chars = text.to_s.chars
    norm = +""
    origin = []
    ends = []
    chars.each_with_index do |ch, i|
      folded = normalizer.normalize(ch)
      # 々 depends on the previous character, so fold it in context.
      folded = norm[-1] if folded == Normalizer::ITERATION_MARK && !norm.empty?
      # A character that folds to nothing (a variation selector) belongs to
      # the one before it: a match on 珊 marks its selector too.
      ends[-1] = i + 1 if folded.empty? && !ends.empty?
      norm << folded
      folded.length.times { origin << i; ends << i + 1 }
    end
    needles = normalizer.normalize(query).split(Tokenizer::SEPARATOR).reject(&:empty?)
    # With expand: every spelling of a needle (at most Normalizer::MAX_COMBINATIONS).
    needles = needles.flat_map { |needle| normalizer.spellings(needle) }
    ranges = needles.flat_map do |needle|
      found = []
      from = 0
      while (at = norm.index(needle, from))
        found << [origin[at], ends[at + needle.length - 1]]
        from = at + needle.length
      end
      found
    end
    merged = ranges.sort_by(&:first).each_with_object([]) do |r, acc|
      if acc.last && r[0] <= acc.last[1] then acc.last[1] = [acc.last[1], r[1]].max
      else acc << r.dup
      end
    end
    [chars, merged]
  end

  # HTML-escaped text with every match of the query wrapped in <mark>.
  # 「東京帝國大學」 is marked for the query 「帝国大学」.
  def self.highlight(text, query, normalizer: Normalizer.default)
    chars, ranges = match_ranges(text, query, normalizer: normalizer)
    at = 0
    out = +""
    ranges.each do |from, to|
      out << escape_html(chars[at...from].join) << "<mark>" << escape_html(chars[from...to].join) << "</mark>"
      at = to
    end
    out << escape_html(chars[at..].join)
  end

  # A highlighted window of about `length` characters around the first match.
  def self.excerpt(text, query, length = 80, normalizer: Normalizer.default)
    chars, ranges = match_ranges(text, query, normalizer: normalizer)
    if ranges.empty?
      return chars.length > length ? "#{escape_html(chars[0, length].join)}…" : escape_html(chars.join)
    end

    start = [0, ranges[0][0] - (length / 3)].max
    stop = [chars.length, start + length].min
    "#{start.positive? ? '…' : ''}#{highlight(chars[start...stop].join, query, normalizer: normalizer)}" \
      "#{stop < chars.length ? '…' : ''}"
  end

  # Substring test on normalized text, ignoring whitespace.
  def self.includes?(haystack, needle, normalizer: Normalizer.default)
    strip = ->(s) { normalizer.normalize(s).gsub(/\s+/, "") }
    strip.call(haystack).include?(strip.call(needle))
  end
end
