# frozen_string_literal: true

# The guide to writing events (doc/events.md of the game's engine) as a
# page the event screen opens: a small Markdown reader for what the guide
# uses (headings, tables, code fences, lists, inline code, links to other
# .md files shown as text), no gems.
require "cgi"
require_relative "engine_dir"

module RpgEditor
  module GuideHtml
    module_function

    # The guide's path: the game's engine's doc/events.md, else this
    # checkout's apps/rd_engine/doc/events.md; nil when neither is there.
    def path(app)
      [EngineDir.of(app), File.join(EngineDir::APPS, "rd_engine")].compact.each do |d|
        f = File.join(d, "doc", "events.md")
        return f if File.file?(f)
      end
      nil
    end

    def page(app)
      f = path(app)
      body = f ? render(File.read(f, encoding: Encoding::UTF_8)) : "<p>doc/events.md is not there</p>"
      <<~HTML
        <!DOCTYPE html>
        <html lang="ja"><head><meta charset="utf-8"><title>イベントの書き方</title>
        <link rel="stylesheet" href="/style.css"><style>
        html, body { background: #fffaf8; color: #2a2a2a; }
        body { overflow: auto; padding: 12px 24px; max-width: 1000px; line-height: 1.65; }
        table { border-collapse: collapse; margin: 8px 0; }
        td, th { border: 1px solid #e0a0b0; padding: 3px 8px; vertical-align: top; }
        th { background: #fbe6ec; }
        code { background: #f1ecee; color: #4a2030; padding: 0 3px; border-radius: 3px; }
        pre { background: #f1ecee; padding: 8px; border-radius: 4px; }
        h1, h2 { color: #b02050; }
        </style></head><body>
        #{body}
        </body></html>
      HTML
    end

    def render(md)
      out = []
      para = []
      list = false
      table = nil
      fence = nil
      text_end = lambda do
        out << "<p>#{inline(para.join("\n"))}</p>" unless para.empty?
        para = []
        out << "</ul>" if list
        list = false
      end
      flush = lambda do
        text_end.call
        if table
          out << "<table>#{table.join}</table>"
          table = nil
        end
      end
      md.each_line(chomp: true) do |l|
        if fence
          if l.start_with?("```")
            out << "<pre>#{CGI.escapeHTML(fence.join("\n"))}</pre>"
            fence = nil
          else
            fence << l
          end
          next
        end
        case l
        when /\A```/
          flush.call
          fence = []
        when /\A(#+) (.*)/
          flush.call
          n = Regexp.last_match(1).size
          out << "<h#{n}>#{inline(Regexp.last_match(2))}</h#{n}>"
        when /\A<!--/ then next
        when /\A\|/
          text_end.call
          next if l.match?(/\A\|\s*-/)

          cells = l.strip.delete_prefix("|").delete_suffix("|").split(/(?<!\\)\|/).map { |c| inline(c.strip.gsub("\\|", "|")) }
          tag = table ? "td" : "th"
          (table ||= []) << "<tr>#{cells.map { |c| "<#{tag}>#{c}</#{tag}>" }.join}</tr>"
        when /\A- (.*)/
          out << "<p>#{inline(para.join("\n"))}</p>" unless para.empty?
          para = []
          out << "<ul>" unless list
          list = true
          out << "<li>#{inline(Regexp.last_match(1))}</li>"
        when /\A\s+\S/
          if list then out[-1] = out[-1].sub("</li>", " #{inline(l.strip)}</li>")
          else para << l
          end
        when "" then flush.call
        else
          para << l
        end
      end
      flush.call
      out.join("\n")
    end

    # `code`, **strong**, [text](file.md) (the text).
    def inline(s)
      s.split(/(`[^`]*`)/).map do |part|
        if part.start_with?("`") && part.end_with?("`") && part.size > 1
          "<code>#{CGI.escapeHTML(part[1..-2])}</code>"
        else
          CGI.escapeHTML(part).gsub(/\*\*(.+?)\*\*/m, '<b>\1</b>').gsub(/\[([^\]]+)\]\([^)]+\)/, '\1')
        end
      end.join
    end
  end
end
