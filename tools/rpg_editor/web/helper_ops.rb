# frozen_string_literal: true

# What the PC's helper does for the browser version opened on this PC
# (fmruby-web's rake serve loads this file, named by site.json's "helper",
# into its helper: web/helper.rb there). Only what the page cannot do
# itself, each with the editor's own code as server.rb runs it:
#
#   registry  the store's list as committed (git show HEAD:registry.json),
#             for the pre-store check's version (Prestore.committed_registry)
#   keep      files the VM kept before overwriting (.work/rpg_editor/backup/)
#             and the saves it moved aside (saves/), written under this
#             checkout's .work/rpg_editor/ as server.rb writes them
#   runtime   is the runtime (docker) up?
#   stage     the game and the apps it requires, as the page has them: which
#             of their files differ from what was sent before (their SHA-256)
#   put       those files, into .work/rpg_editor/stage/<id>/
#   try       the save put in the runtime's /home and the staged game started
#             (RuntimeTry, as Project#try runs it)
#
# The page sends the files (it knows no path on the PC); paths it names are
# checked (FmrbWeb::Helper.rel!) and stay under .work/rpg_editor/ of this
# checkout. Nothing here runs a command the page names.
require "base64"
require "digest"
require "fileutils"
require_relative "../lib/project"
require_relative "../lib/prestore"

module RpgEditor
  module HelperOps
    H = FmrbWeb::Helper
    APP_ID = /\A[a-z0-9_]{1,31}\z/

    module_function

    def root = H.checkout
    def work = File.join(root, ".work", "rpg_editor")
    def stage_dir(id) = File.join(work, "stage", app_id!(id))

    def app_id!(id)
      raise H::Refused, "not an app id: #{id.to_s[0, 40].inspect}" unless id.is_a?(String) && id.match?(APP_ID)

      id
    end

    def hash!(v, what)
      raise H::Refused, "#{what} must be an object" unless v.is_a?(Hash)

      v
    end

    def write(path, data)
      FileUtils.mkdir_p(File.dirname(path))
      File.binwrite(path, data)
    end

    def files_under(dir)
      return [] unless File.directory?(dir)

      Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).select { |r| File.file?(File.join(dir, r)) }.sort
    end

    H.refusal(Project::Refused)

    H.op("registry") do
      { "registry" => Prestore.committed_registry(HelperOps.root) }
    end

    H.op("keep") do |a|
      files = HelperOps.hash!(a["files"], "files")
      written = files.map do |rel, b64|
        H.rel!(rel)
        raise H::Refused, "keep takes backup/ and saves/ only: #{rel}" unless rel.start_with?("backup/", "saves/")

        path = File.join(HelperOps.work, rel)
        raise H::Refused, "there already: #{rel}" if File.exist?(path)

        HelperOps.write(path, Base64.strict_decode64(b64.to_s))
        rel
      end
      { "written" => written.size }
    end

    H.op("runtime") do
      require File.join(HelperOps.root, "tools", "fmrb_dev", "runtime")
      begin
        FmrbDev::Runtime.new(FmrbDev::Config.new(HelperOps.root)).require_up
      rescue FmrbDev::Error => e
        raise H::Refused, e.message
      end
      { "up" => true }
    end

    # {apps: [{id, files: {path: sha256}}]} -> {need: {id: [path]}}; what is
    # staged but not listed is removed.
    H.op("stage") do |a|
      apps = a["apps"]
      raise H::Refused, "apps must be a list" unless apps.is_a?(Array) && apps.size <= 16

      need = {}
      apps.each do |app|
        HelperOps.hash!(app, "an app")
        dir = HelperOps.stage_dir(app["id"])
        want = HelperOps.hash!(app["files"], "files")
        want.each_key { |rel| H.rel!(rel) }
        HelperOps.files_under(dir).each { |rel| FileUtils.rm_f(File.join(dir, rel)) unless want.key?(rel) }
        need[app["id"]] = want.select do |rel, sha|
          path = File.join(dir, rel)
          !File.file?(path) || Digest::SHA256.file(path).hexdigest != sha
        end.keys
      end
      { "need" => need }
    end

    # {id, files: {path: base64}}
    H.op("put") do |a|
      dir = HelperOps.stage_dir(a["id"])
      files = HelperOps.hash!(a["files"], "files")
      files.each { |rel, b64| HelperOps.write(File.join(dir, H.rel!(rel)), Base64.strict_decode64(b64.to_s)) }
      { "written" => files.size }
    end

    # {id, save: the save's text} -> run_app's answer and previous_save
    H.op("try") do |a|
      dir = HelperOps.stage_dir(a["id"])
      raise H::Refused, "#{a['id']} is not staged" unless File.directory?(dir)

      r, kept = RuntimeTry.new(HelperOps.root).run(dir) { a["save"].to_s }
      r.merge(previous_save: kept)
    end
  end
end
