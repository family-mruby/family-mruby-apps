# frozen_string_literal: true

# The API type signatures (RBS) of the Family mruby release the runtime runs,
# fetched into .work/sig/ for reading -- by the fmrb-app skill, by you, by an
# RBS-aware editor. Standard library only.
#
# They come from the fmruby-core repository at the release's tag (the
# FMRB_VERSION of runtime/release.env): the list from GitHub's contents API,
# each file from raw.githubusercontent.com, checked against the git blob id
# the list gives. .work/sig/VERSION records the version fetched, so a new
# release in runtime/release.env fetches them again.
#
# They are fetched rather than committed: they belong to fmruby-core (GPL-3.0)
# while this repository is MIT, and a copy in git would have to be kept in
# step with release.env by hand.

require "digest"
require "fileutils"
require "json"
require "net/http"
require "uri"

module FmrbDev
  module Sig
    REPO = "family-mruby/fmruby-core"

    module_function

    def dir(config) = File.join(config.work, "sig")
    def stamp(config) = File.join(dir(config), "VERSION")

    def version(config)
      f = stamp(config)
      File.exist?(f) ? File.read(f).strip : nil
    end

    def current?(config) = version(config) == config.version

    # Fetches the release's sig/*.rbs unless they are there already (or
    # force). Returns "present" or "fetched N files".
    def fetch(config, force: false, log: nil)
      return "present" if !force && current?(config)
      ver = config.version
      log&.call("fetching the API signatures of #{ver} from #{REPO}")
      list = JSON.parse(get("https://api.github.com/repos/#{REPO}/contents/sig?ref=#{ver}"))
      files = list.select { |e| e["type"] == "file" && e["name"].end_with?(".rbs") }
      raise Error, "no .rbs files in #{REPO} sig/ at #{ver}" if files.empty?
      tmp = "#{dir(config)}.part"
      FileUtils.rm_rf(tmp)
      FileUtils.mkdir_p(tmp)
      files.each do |e|
        data = get(e["download_url"])
        raise Error, "#{e['name']}: does not match its git blob id" unless blob_id(data) == e["sha"]
        File.binwrite(File.join(tmp, e["name"]), data)
      end
      File.write(File.join(tmp, "VERSION"), "#{ver}\n")
      FileUtils.rm_rf(dir(config))
      File.rename(tmp, dir(config))
      "fetched #{files.size} files"
    rescue JSON::ParserError => e
      raise Error, "the file list of #{REPO} sig/ at #{ver} is not JSON: #{e.message}"
    end

    def blob_id(data) = Digest::SHA1.hexdigest("blob #{data.bytesize}\0".b + data)

    def get(url, redirects = 5)
      uri = URI(url)
      res = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 20, read_timeout: 60) do |http|
        req = Net::HTTP::Get.new(uri)
        req["Accept"] = "application/vnd.github+json" if uri.host == "api.github.com"
        req["User-Agent"] = "family-mruby-apps"
        http.request(req)
      end
      case res
      when Net::HTTPRedirection
        raise Error, "#{url}: too many redirects" if redirects.zero?
        get(URI.join(url, res["location"]).to_s, redirects - 1)
      when Net::HTTPSuccess then res.body.b
      else raise Error, "#{url}: HTTP #{res.code}"
      end
    rescue SocketError, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError, Errno::ECONNREFUSED => e
      raise Error, "could not download #{url}: #{e.message}"
    end
  end
end
