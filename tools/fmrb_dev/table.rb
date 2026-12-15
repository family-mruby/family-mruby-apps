# frozen_string_literal: true

# Plain-text tables for what a board (GET /app/list, GET /sys/info) and the
# runtime (the debug server's ps) say about their apps and themselves.
#
# Every column is optional: a firmware older than the one that added the
# numbers gives pid, name and state only, and the other cells stay empty.

module FmrbDev
  module Table
    # The debug server's vm numbers (fmrb_vm_type_t), for a runtime that
    # does not name the engine.
    ENGINES = %w[mruby lua basic spinel micropython wasm].freeze

    module_function

    # One line per app: pid, name, state, engine, pool used/peak/total (KB)
    # and the lowest the task's stack has had free (bytes). stack_free is
    # bytes on a board; the runtime's stack_hw is not a stack figure there (a
    # Linux thread does not use the FreeRTOS stack), so it is left out.
    def ps(apps)
      rows = apps.map do |a|
        [a["pid"].to_s, a["name"].to_s, state(a["state"]), (a["engine"] || (a["vm"].is_a?(Integer) ? ENGINES[a["vm"]] : nil)).to_s,
         pool(a), a.key?("stack_free") ? a["stack_free"].to_s : ""]
      end
      grid(%w[pid name state engine used/peak/total(KB) stack_free], rows)
    end

    # The board as a whole (GET /sys/info) in a few lines; nil (an older
    # firmware) says so instead.
    def info(doc)
      return "this firmware does not answer /sys/info (a newer Family mruby release does)" unless doc

      lines = []
      lines << "os #{doc['os']} (build #{doc['build']}, link v#{doc['link']}), board #{doc['board']} #{doc['chip']}"
      lines << "up #{duration(doc['uptime_ms'])}" if doc["uptime_ms"]
      %w[internal psram].each do |k|
        h = doc[k] or next
        next if h["total"].to_i.zero?

        lines << format("%-8s free %s of %s, lowest free %s, largest block %s", k,
                        kb(h["free"]), kb(h["total"]), kb(h["min_free"]), kb(h["largest"]))
      end
      lines << "apps     #{doc.dig('apps', 'running')} running of #{doc.dig('apps', 'max')}" if doc["apps"]
      %w[storage sd].each do |k|
        h = doc[k] or next
        lines << format("%-8s free %s of %s", k, kb(h["free"]), kb(h["total"]))
      end
      if (g = doc["gfx"])
        lines << "gfx      " + g.map { |k, (u, m)| "#{k} #{u}/#{m}" }.join(", ")
      end
      lines << "wifi     rssi #{doc.dig('wifi', 'rssi')} dBm" if doc["wifi"]
      t = "answered in #{doc['took_us']} us"
      t += " (filesystems #{doc['fs_took_us']} us)" if doc["fs_took_us"]
      lines << t if doc["took_us"]
      lines.join("\n")
    end

    def state(s) = s.is_a?(Integer) ? %w[FREE INIT RUNNING SUSPENDED STOPPING][s] || s.to_s : s.to_s

    def pool(a)
      return "" unless a["mem_total"]

      peak = a["mem_peak"].to_i.positive? ? kb_n(a["mem_peak"]) : "-"
      "#{kb_n(a['mem_used'])}/#{peak}/#{kb_n(a['mem_total'])}"
    end

    def kb_n(v) = (v.to_i / 1024.0).round.to_s
    def kb(v) = v.nil? ? "?" : "#{kb_n(v)} KB"

    def duration(ms)
      s = ms.to_i / 1000
      format("%dh%02dm%02ds", s / 3600, s / 60 % 60, s % 60)
    end

    def grid(head, rows)
      widths = head.each_index.map { |i| ([head[i]] + rows.map { |r| r[i] }).map(&:length).max }
      ([head] + rows).map { |r| r.each_with_index.map { |c, i| c.ljust(widths[i]) }.join("  ").rstrip }.join("\n")
    end
  end
end
