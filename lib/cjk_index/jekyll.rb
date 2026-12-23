# frozen_string_literal: true

require "jekyll"
require_relative "../cjk_index"

module CJKIndex
  # Jekyll plugin. Add `gem "cjk_index"` to the :jekyll_plugins group (or list
  # "cjk_index/jekyll" under `plugins:`), then configure in _config.yml:
  #
  #   cjk_index:
  #     output: assets/cjk-index          # where files are written (default)
  #     variants: [ja]                    # variant tables: ja (default), zh-safe, zh, ko, or a file of your own
  #     expand: [zh]                      # query side only: 发 also finds 發 and 髮 (default: none)
  #     indexes:
  #       - name: posts                   # -> assets/cjk-index/posts.json
  #         collection: posts             # a Jekyll collection, or...
  #         fields: [title, tags, content]
  #         boosts: { title: 3 }
  #       - name: items
  #         data: metadata                # ...rows of _data/metadata.csv
  #         ref: objectid                 # column used as the result's ref
  #         fields: [title, creator, subject]
  #         filters:                      # fields to filter on (optional)
  #           type: value
  #           subject: { kind: value, separator: ";" }
  #           date: year
  #       - name: search
  #         preset: collectionbuilder     # reads CollectionBuilder's own config
  #       - name: texts
  #         collection: texts
  #         fields: [title, content]
  #         split: true                   # -> assets/cjk-index/texts/index.json and shards
  #         shard_size: 32000             # bytes per shard (optional)
  #
  # The browser script is written to <output>/cjk-index.js. A split index is
  # loaded with CJKIndex.load('<output>/<name>/index.json') and searched with
  # searchAsync, which fetches only the shards a query needs (see Builder).
  module Jekyll
    DEFAULT_OUTPUT = "assets/cjk-index"
    RUNTIME_NAME = "cjk-index.js"
    CB_DEFAULT_INDEXES = [{ "name" => "search", "preset" => "collectionbuilder" }].freeze

    # A file whose content is produced at build time (no source file, no Liquid).
    class GeneratedFile < ::Jekyll::StaticFile
      def initialize(site, dir, name, content)
        super(site, site.source, dir, name)
        @generated_content = content
      end

      def write(dest)
        path = destination(dest)
        return false if File.exist?(path) && File.read(path, encoding: "UTF-8") == @generated_content

        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, @generated_content)
        true
      end
    end

    class Generator < ::Jekyll::Generator
      safe true
      priority :lowest

      def generate(site)
        config = site.config["cjk_index"]
        config = {} if config.nil? && site.data.key?("config-search")
        return unless config.is_a?(Hash) && config["enabled"] != false

        output = config.fetch("output", DEFAULT_OUTPUT).sub(%r{\A/+}, "").sub(%r{/+\z}, "")
        normalizer = Normalizer.new(tables: Array(config.fetch("variants", Normalizer::DEFAULT_TABLES)), base: site.source,
                                    expand: Array(config.fetch("expand", [])))
        site.static_files << GeneratedFile.new(site, output, RUNTIME_NAME, Runtime.source(normalizer: normalizer))
        indexes = if config.key?("indexes")
                    Array(config["indexes"])
                  elsif site.data.key?("config-search")
                    CB_DEFAULT_INDEXES
                  else
                    []
                  end
        indexes.each do |spec|
          builder = build(site, spec, normalizer)
          if spec["split"]
            dir = "#{output}/#{spec.fetch('name')}"
            files = builder.each_split_file(shard_size: Integer(spec.fetch("shard_size", Builder::SHARD_SIZE)))
                           .map { |name, content| GeneratedFile.new(site, dir, name, content) }
            site.static_files.concat(files)
            ::Jekyll.logger.info "cjk_index:", "#{dir}/#{Builder::MANIFEST} (#{builder.refs.length} documents, " \
                                               "#{files.length - 2} shards)"
          else
            name = "#{spec.fetch('name')}.json"
            site.static_files << GeneratedFile.new(site, output, name, builder.to_json)
            ::Jekyll.logger.info "cjk_index:", "#{output}/#{name} (#{builder.refs.length} documents)"
          end
        end
      end

      private

      def build(site, spec, normalizer)
        return Presets::CollectionBuilder.build(site, spec, normalizer) if spec["preset"] == "collectionbuilder"
        raise ::Jekyll::Errors::FatalException, "cjk_index: unknown preset #{spec['preset']}" if spec["preset"]

        builder = Builder.new(fields: Array(spec.fetch("fields")), boosts: spec.fetch("boosts", {}),
                              normalizer: normalizer, filters: spec.fetch("filters", {}))
        if spec["collection"]
          docs = site.collections.fetch(spec["collection"]) do
            raise ::Jekyll::Errors::FatalException, "cjk_index: no collection #{spec['collection']}"
          end.docs
          docs.each { |doc| builder.add(doc.url, document_fields(doc, builder.fields | builder.filters.keys)) }
        elsif spec["data"]
          ref = spec.fetch("ref", "id")
          Array(site.data[spec["data"]]).each do |row|
            builder.add(row[ref], row) unless row[ref].to_s.empty?
          end
        else
          raise ::Jekyll::Errors::FatalException, "cjk_index: index #{spec['name']} needs collection or data"
        end
        builder
      end

      def document_fields(doc, fields)
        fields.to_h { |f| [f, f == "content" ? doc.content : doc.data[f]] }
      end
    end

    module Presets
      # Mirrors assets/js/lunr-store.js of CollectionBuilder (collectionbuilder-csv):
      # items with an objectid, child objects only when the theme asks for them,
      # fields marked index=true in _data/config-search.csv, and the same "id"
      # values, so results can be looked up in the existing search store.
      # Filters default to the theme's metadata-facets-fields (values
      # separated by ";", as CollectionBuilder writes them) and a year from
      # the date column.
      module CollectionBuilder
        module_function

        def build(site, spec, normalizer)
          rows = Array(site.data[site.config["metadata"]])
          children = site.data.dig("theme", "search-child-objects") == true
          fields = Array(site.data["config-search"])
                   .select { |f| f["index"].to_s == "true" }
                   .map { |f| f["field"] }
          boosts = spec.fetch("boosts") { fields.first ? { fields.first => 3 } : {} }
          builder = Builder.new(fields: fields, boosts: boosts, normalizer: normalizer,
                                filters: spec.fetch("filters") { default_filters(site, rows) })
          rows.each do |row|
            next if row["objectid"].to_s.empty?
            next if !row["parentid"].to_s.empty? && !children

            builder.add(ref_for(row), row.to_h { |k, v| [k, v.is_a?(String) ? v.split.join(" ") : v] })
          end
          builder
        end

        def default_filters(site, rows)
          facets = site.data.dig("theme", "metadata-facets-fields").to_s.split(",").map(&:strip).reject(&:empty?)
          filters = facets.to_h { |f| [f, { "kind" => "value", "separator" => ";" }] }
          filters["date"] = "year" if rows.any? { |row| row.key?("date") } && !filters.key?("date")
          filters
        end

        def ref_for(row)
          parent = row["parentid"].to_s
          parent.empty? ? "#{row['objectid']}.html" : "#{parent}.html##{row['objectid']}"
        end
      end
    end
  end
end
