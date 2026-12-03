#!/usr/bin/env ruby
# frozen_string_literal: true

# Copies the Jekyll plugin into a site's _plugins/ folder, so the site can use
# cjk_index without adding the gem to its Gemfile (for CollectionBuilder
# add-ons and templates, whose users copy files rather than edit a Gemfile).
#
#   ruby script/vendor_jekyll.rb SITE_DIR            # write SITE_DIR/_plugins/cjk_index/
#   ruby script/vendor_jekyll.rb SITE_DIR --check    # exit 1 if the copy differs from this checkout
#
# The gem stays the source of truth: do not edit the copy, run this again.
#
# Jekyll requires every .rb file under _plugins/, so only the files the Jekyll
# plugin needs are copied: the Rake task, the command-line tool and the
# Bridgetown plugin require gems a Jekyll site may not have. lib/ and data/
# keep their places side by side, because the normalizer finds the variant
# tables at ../../data from lib/cjk_index/ and the runtime reads runtime.js
# next to runtime.rb.

require "fileutils"

ROOT = File.expand_path("..", __dir__)
require File.join(ROOT, "lib/cjk_index/version")

SKIP = %w[lib/cjk_index/bridgetown.rb lib/cjk_index/cli.rb lib/cjk_index/rake_task.rb].freeze
FILES = (Dir.glob("lib/**/*.{rb,js}", base: ROOT) - SKIP +
         Dir.glob("data/*.tsv", base: ROOT) +
         %w[LICENSE LICENSE-OpenCC LICENSE-Unicode NOTICE]).sort.freeze

README = <<~MD
  # cjk_index #{CJKIndex::VERSION} (copied Jekyll plugin)

  This folder is a copy of the Jekyll plugin of the
  [cjk_index](https://github.com/nakamura196/cjk_index) gem, version #{CJKIndex::VERSION}.
  Jekyll loads it from `_plugins/`, so the site does not need the gem in its `Gemfile`.

  Do not edit these files. Send fixes to cjk_index (issue or pull request), then update
  the copy with `ruby script/vendor_jekyll.rb <site>` in a checkout of cjk_index
  (`--check` tells whether the copy matches). If the `Gemfile` also lists the `cjk_index`
  gem, remove one of the two: Jekyll would load both.

  Licenses: MIT (code); the variant tables in `data/` come from Unicode (Unicode License v3),
  OpenCC (Apache-2.0) and hypua (Unlicense). See `NOTICE`.
MD

def expected
  FILES.to_h { |f| [f, File.binread(File.join(ROOT, f))] }.merge("README.md" => README)
end

def actual(dest)
  Dir.glob("**/*", base: dest).reject { |f| File.directory?(File.join(dest, f)) }
     .to_h { |f| [f, File.binread(File.join(dest, f))] }
end

site, flag = ARGV
abort "usage: ruby script/vendor_jekyll.rb SITE_DIR [--check]" if site.nil? || (flag && flag != "--check")
abort "cjk_index: #{site} is not a folder" unless File.directory?(site)

dest = File.join(site, "_plugins", "cjk_index")
want = expected

if flag == "--check"
  have = File.directory?(dest) ? actual(dest) : {}
  diff = (want.keys | have.keys).sort.reject { |f| want[f] == have[f] }
  if diff.empty?
    puts "cjk_index: #{dest} matches #{CJKIndex::VERSION}"
  else
    warn "cjk_index: #{dest} differs from #{CJKIndex::VERSION}: #{diff.join(', ')}"
    exit 1
  end
else
  FileUtils.rm_rf(dest)
  want.each do |f, content|
    path = File.join(dest, f)
    FileUtils.mkdir_p(File.dirname(path))
    File.binwrite(path, content)
  end
  puts "cjk_index: wrote #{want.length} files to #{dest} (#{CJKIndex::VERSION})"
end
