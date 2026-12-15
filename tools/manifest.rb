# Reading an app's manifest.
#
# The manifest is the .app.toml the device itself reads, plus the distribution
# keys (spec.md 3.2). A one-file app carries the same keys in a fenced comment
# block at the top of the .rb instead, which is what the device's spawner does
# (fmruby-core main/app/fmrb_app_spawner.c, "Comment-embedded toml").
#
# Only the subset of TOML the device's own readers use is supported: flat
# `key = value` lines with strings, integers, booleans, single-line arrays
# of strings, and single-line inline tables of strings
# (app_requires_min = { rd_engine = "1.2.0" }). Tables ([name] headers) and
# multi-line values are deliberately not supported -- an author would write
# something that works in CI and not on the machine. The inline table is fine
# there: the device's TOML reader (tomlc99) parses it, and the metadata walk
# the launcher uses skips a table value rather than failing on it.

module Manifest
  # The device reads only the first 512 bytes of a .rb looking for the fence,
  # and the fence must come before the first non-comment line.
  INLINE_SCAN_BYTES = 512
  FENCE_OPEN  = "#---fmrb"
  FENCE_CLOSE = "#---"

  SCRIPT_EXTS = %w[rb lua bas py].freeze

  class Error < StandardError; end

  # Every app directory holds exactly one app. Returns a Hash of the manifest
  # keys plus :dir, :id_from_path, :toml_path (nil when inline), :script_path.
  def self.load(dir)
    base = File.basename(dir)
    toml = File.join(dir, "#{base}.app.toml")
    script = SCRIPT_EXTS.map { |e| File.join(dir, "#{base}.app.#{e}") }.find { |p| File.file?(p) }

    unless File.file?(toml)
      # The device does support a manifest in a fenced comment at the top of
      # the .rb, and that is fine for a script you launch yourself. It is not
      # enough for an app someone installs: the launcher's scan walks .toml
      # files and never opens a .rb looking for a fence, so an app without a
      # sidecar installs and is then invisible. The spawner refuses to take
      # launcher metadata from a comment for the same reason (it says so:
      # "launcher metadata needs a .toml sidecar"). Measured 2026-09-02.
      raise Error, "#{dir}: no #{base}.app.toml -- a distributed app needs a " \
                   "sidecar manifest, or it never shows up in the launcher"
    end
    keys = parse(File.read(toml), toml)
    toml_path = toml

    keys.merge(dir: dir, id_from_path: base, toml_path: toml_path, script_path: script)
  end

  # A stamp pack's pictures: every *.png in its directory but the store's
  # picture (<id>.png), by name. The chat app on the device picks them out the
  # same way (any name ending in .png, in any case), so this is exactly what
  # it will offer.
  def self.stamp_files(m)
    id = m[:id_from_path]
    Dir.children(m[:dir]).select { |n| n.downcase.end_with?(".png") && File.file?(File.join(m[:dir], n)) }
       .reject { |n| n == "#{id}.png" }
       .sort
  end

  # The pictures the store shows for the app, in order (spec.md 10.2):
  # app_images when it is written, else the one app_image, else <id>.png.
  # app_images wins when both are there. validate judges what is in the list;
  # this only says which list it is.
  def self.images(m)
    list = m["app_images"]
    return list if list.is_a?(Array)
    [m["app_image"] || "#{m[:id_from_path]}.png"]
  end

  # The files the store installs, in the order the registry lists them: the
  # manifest, the script, app_files (a "dir/" entry expanded), and a stamp
  # pack's stamps. registry.rb, validate.rb and device_push all take the list
  # from here, so the three cannot disagree about what an app is made of.
  def self.install_files(m)
    names = []
    names << File.basename(m[:toml_path]) if m[:toml_path]
    names << File.basename(m[:script_path]) if m[:script_path]
    listed = m["app_files"]
    names.concat(expand_files(m[:dir], listed)) if listed.is_a?(Array)
    names.concat(stamp_files(m)) if m["stamp_pack"] == true
    names.uniq
  end

  # app_files with every "dir/" entry (a trailing slash) replaced by the
  # files under that directory: all levels, in name order, leaving out any
  # name that starts with a dot. A "dir/" that is not a directory stays as
  # it is written, for validate to complain about.
  def self.expand_files(dir, listed)
    listed.flat_map do |f|
      next [f] unless f.is_a?(String) && f.end_with?("/")
      full = File.join(dir, f)
      File.directory?(full) ? walk(dir, f) : [f]
    end
  end

  # The files under rel (which ends in "/"), relative to dir.
  def self.walk(dir, rel)
    Dir.children(File.join(dir, rel)).sort.flat_map do |n|
      next [] if n.start_with?(".")
      path = "#{rel}#{n}"
      full = File.join(dir, path)
      if File.directory?(full)
        walk(dir, "#{path}/")
      elsif File.file?(full)
        [path]
      else
        []
      end
    end
  end

  # The fenced comment block at the top of a .rb, with the leading "# "
  # stripped, exactly as the device assembles it before handing it to its TOML
  # parser. Raises when the fence is not there or does not close.
  def self.inline_body(path)
    # Read as bytes so the 512-byte window is the same one the device sees
    # (it counts bytes, not characters), then hand the text back as UTF-8 --
    # a Japanese app_screen_name_ja would otherwise travel as BINARY and blow
    # up in JSON.generate.
    head = File.open(path, "rb") { |f| f.read(INLINE_SCAN_BYTES) } || ""
    head = head.force_encoding(Encoding::UTF_8)
    lines = head.split("\n")
    open_at = nil
    lines.each_with_index do |line, i|
      stripped = line.strip
      if stripped.start_with?(FENCE_OPEN)
        open_at = i
        break
      end
      # The device stops looking at the first line that is not a comment.
      break unless stripped.empty? || stripped.start_with?("#")
    end
    raise Error, "#{path}: no #{FENCE_OPEN} fence in the first #{INLINE_SCAN_BYTES} bytes" unless open_at

    body = []
    closed = false
    lines[(open_at + 1)..].to_a.each do |line|
      stripped = line.strip
      if stripped == FENCE_CLOSE
        closed = true
        break
      end
      raise Error, "#{path}: line inside the fence is not a comment: #{line}" unless stripped.start_with?("#")
      body << stripped.sub(/\A#\s?/, "")
    end
    unless closed
      raise Error, "#{path}: the #{FENCE_OPEN} fence does not close within " \
                   "the first #{INLINE_SCAN_BYTES} bytes"
    end
    body.join("\n")
  end

  # The subset of TOML described at the top of this file.
  def self.parse(text, where)
    out = {}
    text.split("\n").each_with_index do |line, i|
      s = line.strip
      next if s.empty? || s.start_with?("#")
      if s.start_with?("[")
        raise Error, "#{where}:#{i + 1}: tables are not supported (the device's " \
                     "launcher reads .app.toml line by line and cannot see them)"
      end
      eq = s.index("=")
      raise Error, "#{where}:#{i + 1}: not a key = value line: #{s}" unless eq
      key = s[0, eq].strip
      out[key] = value(s[(eq + 1)..].strip, where, i + 1)
    end
    out
  end

  # The value without a trailing comment: a # outside every string starts
  # one. Walked character by character, because a comment may hold quotes of
  # its own (stage = "dev"  # see "Apps still being made") and a string may
  # hold a # (app_source = "https://...#readme").
  def self.strip_comment(raw)
    in_str = false
    esc = false
    raw.each_char.with_index do |c, i|
      if in_str
        if esc then esc = false
        elsif c == "\\" then esc = true
        elsif c == '"' then in_str = false
        end
      elsif c == '"'
        in_str = true
      elsif c == "#"
        return raw[0, i].rstrip
      end
    end
    raw
  end

  def self.value(raw, where, lineno)
    raw = strip_comment(raw)
    case raw
    when /\A"(.*)"\z/       then Regexp.last_match(1)
    when /\A-?\d+\z/        then raw.to_i
    when "true"             then true
    when "false"            then false
    when /\A\{(.*)\}\z/ then inline_table(Regexp.last_match(1).strip, where, lineno)
    when /\A\[(.*)\]\z/
      inner = Regexp.last_match(1).strip
      return [] if inner.empty?
      inner.split(",").map do |e|
        e = e.strip
        unless e =~ /\A"(.*)"\z/
          raise Error, "#{where}:#{lineno}: array elements must be quoted strings: #{e}"
        end
        Regexp.last_match(1)
      end
    else
      raise Error, "#{where}:#{lineno}: unsupported value: #{raw}"
    end
  end

  # { key = "value", other = "value" } with bare keys and string values only:
  # the one use is app_requires_min, whose keys are app ids and whose values
  # are versions. A comma or a brace inside a value is not expected and not
  # handled.
  def self.inline_table(inner, where, lineno)
    out = {}
    return out if inner.empty?
    inner.split(",").each do |pair|
      unless pair.strip =~ /\A([A-Za-z0-9_-]+)\s*=\s*"(.*)"\z/
        raise Error, "#{where}:#{lineno}: inline table entries must be key = \"string\": #{pair.strip}"
      end
      key = Regexp.last_match(1)
      raise Error, "#{where}:#{lineno}: inline table names #{key} twice" if out.key?(key)
      out[key] = Regexp.last_match(2)
    end
    out
  end
end
