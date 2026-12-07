#!/usr/bin/env ruby
# frozen_string_literal: true

# Tests of the runtime tools that need no docker and no runtime: the screen
# size runtime_up and `fmrb_dev.rb up --screen` take, and the answer the MCP
# server gives when it is refused.
#
#   ruby tools/runtime_test.rb

require "minitest/autorun"
require "json"
require "stringio"
require_relative "fmrb_dev/runtime"
require_relative "mcp_server"

class RuntimeScreenTest < Minitest::Test
  R = FmrbDev::Runtime

  def test_no_screen_means_keep_or_default
    assert_nil R.check_screen(nil, "3.2.0")
    assert_nil R.check_screen("", "3.3.0")
  end

  def test_the_three_sizes_on_3_3_0
    %w[320x240 426x240 640x360].each { |s| assert_equal s, R.check_screen(s, "3.3.0") }
    assert_equal "640x360", R.check_screen(" 640X360 ", "3.4.1")
  end

  def test_other_sizes_are_refused
    %w[800x480 426 640x36 abc].each do |s|
      e = assert_raises(FmrbDev::Error) { R.check_screen(s, "3.3.0") }
      assert_includes e.message, "320x240, 426x240, 640x360"
    end
  end

  def test_an_older_release_takes_only_the_default
    assert_equal "426x240", R.check_screen("426x240", "3.2.0")
    %w[320x240 640x360].each do |s|
      e = assert_raises(FmrbDev::Error) { R.check_screen(s, "3.2.0") }
      assert_includes e.message, "3.3.0 or later"
      assert_includes e.message, "3.2.0"
    end
  end

  def test_up_refuses_before_touching_docker
    rt = R.new(Struct.new(:version).new("3.2.0"))
    def rt.docker(*) = raise("docker was called")
    e = assert_raises(FmrbDev::Error) { rt.up(screen: "640x360") }
    assert_includes e.message, "3.3.0 or later"
  end

  def test_mcp_runtime_up_lists_the_sizes_and_says_why_it_refuses
    rt = R.new(Struct.new(:version).new("3.2.0"))
    def rt.docker(*) = raise("docker was called")
    server = FmrbDev::McpServer.new(rt)
    tool = server.send(:build_tools).find { |t| t[:name] == "runtime_up" }
    assert_equal %w[320x240 426x240 640x360], tool[:inputSchema][:properties][:screen][:enum]
    input = StringIO.new(JSON.generate(jsonrpc: "2.0", id: 1, method: "tools/call",
                                       params: { name: "runtime_up", arguments: { screen: "320x240" } }) + "\n")
    output = StringIO.new
    server.serve(input, output)
    res = JSON.parse(output.string)["result"]
    assert res["isError"]
    assert_includes res["content"].map { |c| c["text"] }.join, "3.3.0 or later"
  end
end
