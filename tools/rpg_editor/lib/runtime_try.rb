# frozen_string_literal: true

# "Try in the runtime": the released Family mruby in a docker container
# (tools/fmrb_dev/runtime.rb), the save put where its /home is and the game
# started there. Project#try asks this for the game where it is; the
# browser version asks the PC's helper (web/helper_ops.rb), which asks this
# for the game as the page sent it.
module RpgEditor
  class RuntimeTry
    # root: the checkout (its runtime settings, .work/rpg_editor/saves).
    def initialize(root)
      @root = root
    end

    # app: the game's directory (what it requires is found beside it, then
    # under apps/). The block gives the save's text; it is asked only once
    # the runtime is known to be up. A save there before is kept under
    # .work/rpg_editor/saves/. Returns [run_app's answer, where the save
    # before was kept (from the checkout) or nil].
    def run(app)
      require File.join(@root, "tools", "fmrb_dev", "runtime")
      rt = FmrbDev::Runtime.new(FmrbDev::Config.new(@root))
      rt.require_up
      save = yield
      home = File.join(rt.user_dir, "home")
      FileUtils.mkdir_p(home)
      dest = File.join(home, "#{File.basename(app)}.save.json")
      kept = nil
      if File.exist?(dest)
        kept = File.join(@root, ".work", "rpg_editor", "saves", "#{Time.now.strftime('%Y%m%d-%H%M%S-%L')}-#{File.basename(app)}.save.json")
        FileUtils.mkdir_p(File.dirname(kept))
        FileUtils.cp(dest, kept)
      end
      File.write(dest, save)
      [rt.run_app(app), kept && kept.delete_prefix("#{@root}/")]
    rescue FmrbDev::Error => e
      raise Project::Refused, e.message
    end
  end
end
