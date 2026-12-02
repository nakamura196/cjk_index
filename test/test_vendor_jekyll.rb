# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"

begin
  require "cjk_index/jekyll"
rescue LoadError
  # Jekyll is not in this bundle (e.g. gemfiles/bridgetown.gemfile): skip below.
end

# script/vendor_jekyll.rb copies the Jekyll plugin into a site's _plugins/.
# The copied plugin must build the same index as the gem, with no gem loaded.
class TestVendorJekyll < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SCRIPT = File.join(ROOT, "script/vendor_jekyll.rb")
  FIXTURE = File.expand_path("fixtures/cb-site", __dir__)
  CONFIG = "title: fixture\nmetadata: demo-metadata\ncjk_index:\n  variants: [ja, zh]\n"

  def setup
    skip "jekyll is not installed" unless defined?(::Jekyll::Site)
  end

  def vendor(site, *args)
    Open3.capture2e(RbConfig.ruby, SCRIPT, site, *args)
  end

  def with_site
    Dir.mktmpdir do |dir|
      site = File.join(dir, "site")
      FileUtils.cp_r(FIXTURE, site)
      File.write(File.join(site, "_config.yml"), CONFIG)
      yield site, dir
    end
  end

  def test_copy_leaves_out_files_that_need_other_gems
    with_site do |site|
      _, status = vendor(site)
      assert status.success?
      plugin = File.join(site, "_plugins/cjk_index")
      rb = Dir.glob("**/*.rb", base: plugin).sort
      assert_includes rb, "lib/cjk_index/jekyll.rb"
      refute rb.any? { |f| f =~ /bridgetown|cli|rake_task/ }, rb.inspect
      assert File.exist?(File.join(plugin, "data/zh-hant-hans.tsv"))
      assert File.exist?(File.join(plugin, "lib/cjk_index/runtime.js"))
      assert File.exist?(File.join(plugin, "NOTICE"))
    end
  end

  def test_copied_plugin_builds_the_same_index_without_the_gem
    with_site do |site, dir|
      vendor(site)
      # In-process build with the gem (lib/ of this checkout).
      gem_dest = File.join(dir, "gem")
      ::Jekyll::Site.new(::Jekyll.configuration("source" => site, "destination" => gem_dest,
                                                "quiet" => true, "safe" => true)).process
      # A separate Ruby with Jekyll but without requiring cjk_index: the index
      # can only come from _plugins/. (Bundler reads this checkout's gemspec,
      # which loads version.rb and nothing else.)
      vendored_dest = File.join(dir, "vendored")
      build = 'Jekyll::Site.new(Jekyll.configuration("source" => ARGV[0], "destination" => ARGV[1], ' \
              '"quiet" => true)).process; gem = $LOADED_FEATURES.grep(%r{/lib/cjk_index/(?!version)}) ' \
              '.reject { |f| f.include?("/_plugins/") }; abort gem.inspect unless gem.empty?'
      out, status = Open3.capture2e({ "RUBYOPT" => nil }, RbConfig.ruby, "-rjekyll", "-e", build, site, vendored_dest)
      assert status.success?, out
      %w[search.json cjk-index.js].each do |name|
        expected = File.read(File.join(gem_dest, "assets/cjk-index", name))
        assert_equal expected, File.read(File.join(vendored_dest, "assets/cjk-index", name)), name
      end
      refute File.exist?(File.join(vendored_dest, "_plugins")), "the copy must not be published"
    end
  end

  def test_check
    with_site do |site|
      _, status = vendor(site, "--check")
      refute status.success?
      vendor(site)
      _, status = vendor(site, "--check")
      assert status.success?
      File.write(File.join(site, "_plugins/cjk_index/lib/cjk_index/builder.rb"), "# edited\n", mode: "a")
      out, status = vendor(site, "--check")
      refute status.success?
      assert_match "lib/cjk_index/builder.rb", out
    end
  end
end
