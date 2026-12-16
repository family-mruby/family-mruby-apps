# frozen_string_literal: true

# "Try in the runtime" in the browser version opened on a PC: the save is
# made here (Project#make_save, as server.rb makes it), and the PC's helper
# (web/helper_ops.rb, run by fmruby-web's rake serve) puts it in the
# runtime's /home and starts the game. The helper knows no folder of the
# page, so the game and what it requires are sent to it, only the files
# that differ from what it holds (their SHA-256), as "try in the browser"
# sends only what changed. Project#try takes this as its runner when the
# page has a helper; without one /api/try is refused before (entry.rb).
require "base64"
require "digest"

module RpgEditor
  class HelperTry
    PUT_BYTES = 8 * 1024 * 1024 # base64 per put

    attr_reader :sent

    def initialize(project)
      @p = project
      @sent = { files: 0, bytes: 0 }
    end

    # Project#try's runner: [run_app's answer, previous_save].
    def run(app)
      call("runtime", {}, 30)
      save = yield
      stage(StudioTry.new(@p.root, nil).requires_of(app) + [app])
      r = call("try", { "id" => File.basename(app), "save" => save }, 120)
      kept = r.delete("previous_save")
      [r.merge("sent_files" => @sent[:files], "sent_bytes" => @sent[:bytes]), kept]
    end

    private

    def call(op, args, timeout)
      FmrbWeb.helper(op, args, timeout: timeout)
    rescue FmrbWeb::HelperError => e
      raise Project::Refused, e.message
    end

    # Every file of each app directory (the runtime copies them all, as
    # FmrbDev::Runtime#install does), only those the helper lacks sent.
    def stage(dirs)
      apps = dirs.map do |dir|
        files = {}
        FmrbWeb.walk_files(dir, "") { |rel| files[rel] = Digest::SHA256.hexdigest(FmrbWeb.read_bytes(File.join(dir, rel))) }
        [File.basename(dir), dir, files]
      end
      need = call("stage", { "apps" => apps.map { |id, _, f| { "id" => id, "files" => f } } }, 60)["need"] || {}
      apps.each do |id, dir, _|
        batch = {}
        size = 0
        Array(need[id]).each do |rel|
          b64 = Base64.strict_encode64(FmrbWeb.read_bytes(File.join(dir, rel)))
          batch[rel] = b64
          size += b64.bytesize
          @sent[:files] += 1
          @sent[:bytes] += b64.bytesize * 3 / 4
          next if size < PUT_BYTES

          call("put", { "id" => id, "files" => batch }, 60)
          batch = {}
          size = 0
        end
        call("put", { "id" => id, "files" => batch }, 60) unless batch.empty?
      end
    end
  end

  module TryInVm
    def try(params, runner = nil) = super(params, runner || HelperTry.new(self))
  end

  Project.prepend(TryInVm)
end
