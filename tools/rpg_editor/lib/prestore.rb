# frozen_string_literal: true

# "Before the store" in the game's settings: what the game still lacks to
# be offered in the App Store (putting it there -- a pull request to main --
# is not done here). Each item: {key, label, state (ok | ng | note), detail,
# hint}; ng is something to fix, note something to know.
#
#   validate   rake validate's checks for this app only (Validate.run_app)
#   pictures   app_images (or <id>.png): there, and a capture of the screen
#   version    app_version against the committed registry.json
#   texts      the descriptions en/ja and the author, not the template's
#   requires   app_requires / app_requires_min / app_min_os against rd_engine
#   stage      stage = "dev" still there
#   credits    every picture under art/ credited (art/CREDITS.md)
#   baked      scenario/maps and gfx are what the sources bake to now
require "json"
require "open3"
require "tmpdir"
require "fileutils"
require "rbconfig"
require_relative "new_game"

module RpgEditor
  class Prestore
    SCREENS = [[426, 240], [640, 360], [320, 240], [480, 480]].freeze
    DESC_LONG = 100

    def initialize(project)
      @p = project
    end

    def run
      require File.join(@p.root, "tools", "validate")
      require File.join(@p.root, "tools", "registry")
      @items = []
      errors = Validate.run_app(@p.root, @p.app)
      add(:validate, "rake validate (このアプリだけ)", errors.empty? ? "ok" : "ng",
          errors.empty? ? "問題なし" : errors.join("\n"))
      m = begin
        Manifest.load(@p.app)
      rescue Manifest::Error => e
        add(:manifest, "manifest", "ng", e.message)
        return result
      end
      pictures(m)
      version(m)
      texts(m)
      requires(m)
      add(:stage, "stage", "note", "stage = \"dev\": 開発中の印 (ストアは「開発中のアプリを表示」がオンのときに出す)",
          "公開するときにこの行を消す。必要なファームウェアが未リリースなら、リリースの後に消す") if m["stage"] == "dev"
      credits
      baked
      result
    end

    private

    def result = { items: @items, problems: @items.count { |i| i[:state] == "ng" } }

    def add(key, label, state, detail, hint = nil)
      @items << { key: key, label: label, state: state, detail: detail, hint: hint }
    end

    def pictures(m)
      shot = "ランタイムで試し、`ruby tools/fmrb_dev.rb shot` で画面を写し、`ruby tools/fmrb_dev.rb crop X Y W H " \
             "#{@p.rel(File.join(@p.app, "#{@p.id}.png"))}` (画面全体なら写しをそのまま) で置く。2 枚目からは別の名前で置き、" \
             "「ストアの絵」で選ぶ (4 枚まで、640x480・65,536 バイトまで)"
      Manifest.images(m).each do |img|
        path = File.join(@p.app, img)
        unless File.file?(path)
          add(:pictures, "絵 #{img}", "ng", "無い", shot)
          next
        end
        w, h = Art.png_size(path)
        if SCREENS.include?([w, h])
          add(:pictures, "絵 #{img}", "ok", "#{w}x#{h}、#{File.size(path)} バイト (画面の大きさ)")
        else
          add(:pictures, "絵 #{img}", "note", "#{w}x#{h}、#{File.size(path)} バイト: 画面の大きさでない " \
                                            "(新しいゲームの雛形が地図から作った仮の絵なら、遊んでいる画面の写しに替える)", shot)
        end
      end
    end

    # The store's list as committed (registry.json at HEAD), or nil. The
    # browser version (web/prestore_web.rb) asks the PC's helper for it, or
    # without one fetches the published one.
    def registry = self.class.committed_registry(@p.root)

    def self.committed_registry(root)
      out, st = Open3.capture2("git", "-C", root, "show", "HEAD:registry.json", err: File::NULL)
      st.success? ? JSON.parse(out) : nil
    end

    def version(m)
      v = m["app_version"].to_s
      reg = registry
      listed = reg && reg["apps"].find { |a| a["id"] == m["app_id"] }
      unless listed
        add(:version, "バージョン #{v}", "note", "まだストアの一覧 (registry.json) に無い: 初めて出す")
        return
      end
      now = Registry.app_digest(@p.app, Manifest.install_files(m))
      cmp = Validate.version_cmp(v, listed["version"].to_s)
      if cmp.positive?
        add(:version, "バージョン #{v}", "ok", "一覧の #{listed['version']} から上がる")
      elsif cmp.negative?
        add(:version, "バージョン #{v}", "ng", "一覧の #{listed['version']} より古い", "ゲームの設定の「バージョン」で上げる")
      elsif listed["sha256"] == now
        add(:version, "バージョン #{v}", "ok", "一覧とバージョンも中身も同じ (公開し直すものは無い)")
      else
        add(:version, "バージョン #{v}", "ng", "一覧と同じバージョン #{v} で中身が違う: 端末のストアは更新と判断しない",
            "ゲームの設定の「バージョン」で上げる (修正は +0.0.1、追加は +0.1.0)")
      end
    end

    def texts(m)
      { "app_description" => [NewGame::PLACEHOLDER_DESC, "説明 (en)"],
        "app_description_ja" => [NewGame::PLACEHOLDER_DESC_JA, "説明 (ja)"] }.each do |k, (placeholder, label)|
        v = m[k].to_s.strip
        if v.empty?
          add(:texts, label, "ng", "無い", "ゲームの設定の「#{label}」に書く")
        elsif v == placeholder
          add(:texts, label, "ng", "雛形のまま (#{v})", "ゲームの設定の「#{label}」に、どんなゲームかを書く")
        elsif v.size > DESC_LONG
          add(:texts, label, "note", "#{v.size} 文字: ストアは 2 行に折り返し、入らない分は切る", "長ければ縮める")
        else
          add(:texts, label, "ok", v)
        end
      end
      n = m["app_screen_name"].to_s.strip
      if NewGame.ascii_name?(n)
        add(:texts, "名前 (en)", "ok", n)
      else
        add(:texts, "名前 (en)", "note", n.empty? ? "無い" : "英字でない (#{n}): 英語で使う端末とストアの一覧にこのまま出る",
            "ゲームの設定のタブの「名前 (en)」に英字で書く")
      end
      a = m["app_author"].to_s.strip
      if a.empty? || a == NewGame::PLACEHOLDER_AUTHOR
        add(:texts, "作者 (app_author)", "ng", a.empty? ? "無い" : "雛形のまま (#{a})",
            "ゲームの設定のタブの「作者」か #{@p.rel(File.join(@p.app, "#{@p.id}.app.toml"))} の app_author に書く (公開される名前)")
      else
        add(:texts, "作者 (app_author)", "ok", a)
      end
    end

    def requires(m)
      req = Array(m["app_requires"])
      mins = m["app_requires_min"].is_a?(Hash) ? m["app_requires_min"] : {}
      engine = File.basename(@p.engine_app)
      unless req.include?(engine)
        add(:requires, "依存", "ng", "app_requires に #{engine} が無い", "app_requires = [\"#{engine}\"]")
        return
      end
      e = Manifest.load(@p.engine_app)
      have = e["app_version"].to_s
      min = mins[engine]
      if min.nil?
        add(:requires, "依存 #{engine}", "note", "#{engine} #{have}。app_requires_min が無い (古い #{engine} の入った端末でも入る)",
            "app_requires_min = { #{engine} = \"#{have}\" }")
      else
        add(:requires, "依存 #{engine}", Validate.version_cmp(have, min) >= 0 ? "ok" : "ng",
            "#{engine} #{have}、このゲームは #{min} 以上を求める")
      end
      os = m["app_min_os"].to_s
      eos = e["app_min_os"].to_s
      if !eos.empty? && (os.empty? || Validate.version_cmp(os, eos).negative?)
        add(:requires, "app_min_os", "ng", "#{os.empty? ? '無い' : os}: #{engine} は #{eos} から", "app_min_os = \"#{eos}\" (以上)")
      else
        add(:requires, "app_min_os", "ok", "#{os} (#{engine} は #{eos.empty? ? '指定なし' : eos})")
      end
    end

    def credits
      files = @p.art.art_read[:files]
      bare = files.reject { |f| f[:credited] }.map { |f| f[:path] }
      if bare.empty?
        add(:credits, "素材の出どころ (art/CREDITS.md)", "ok", "#{files.size} 枚すべて書いてある")
      else
        add(:credits, "素材の出どころ (art/CREDITS.md)", "ng", "書いていない: #{bare.join(', ')}",
            "「タイルと絵」のタブの素材の欄で出どころ (CC0) を書く")
      end
    end

    # The sources baked again on a scratch copy, compared with what the game
    # holds (what is installed is what was baked last).
    def baked
      Dir.mktmpdir("rpg_prestore") do |tmp|
        copy = File.join(tmp, @p.id)
        FileUtils.mkdir_p(copy)
        FileUtils.cp_r(File.join(@p.app, "scenario"), copy)
        File.symlink(File.join(@p.app, "art"), File.join(copy, "art"))
        out = +""
        ok = %w[make_maps.rb bake_gfx.rb].all? do |tool|
          o, st = Open3.capture2e(RbConfig.ruby, @p.engine_tool(tool), copy)
          out << o
          st.success?
        end
        unless ok
          add(:baked, "焼いたもの", "ng", "焼けない:\n#{out.gsub(tmp, '(scratch)')}")
          return
        end
        stale = %w[maps gfx].flat_map do |d|
          Dir.children(File.join(copy, "scenario", d)).sort.reject do |n|
            mine = File.join(@p.app, "scenario", d, n)
            File.file?(mine) && File.binread(mine) == File.binread(File.join(copy, "scenario", d, n))
          end.map { |n| "scenario/#{d}/#{n}" }
        end
        if stale.empty?
          add(:baked, "焼いたもの", "ok", "地図と絵は今の元から焼いたものと同じ")
        else
          add(:baked, "焼いたもの", "ng", "元と違う: #{stale.join(', ')}", "「焼く」を押す")
        end
      end
    end
  end
end
