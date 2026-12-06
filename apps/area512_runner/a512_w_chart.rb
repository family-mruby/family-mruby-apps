# Widget: bar_chart, line_chart (AREA512 draw/chart.c).

Area512.need("a512_w_base")

class Widget
  def self._chart_max(values, max)
    return max if max > 0
    m = 0
    i = 0
    while i < values.size
      m = values[i] if values[i] > m
      i += 1
    end
    m
  end

  def self._chart_y(y, h, v, max)
    v = 0 if v < 0
    v = max if v > max
    y + h - 1 - (h - 1) * v / max
  end

  def self.bar_chart(sp, x, y, w, h, values, max)
    n = values.size
    n = 64 if n > 64
    max = _chart_max(values, max)
    return nil if max <= 0 || n <= 0 || w <= 0 || h <= 0
    sp.line(x, y + h - 1, x + w - 1, y + h - 1, theme_border)
    slot = w / n
    bw = slot - 2
    bw = 2 if bw < 2
    i = 0
    while i < n
      by = _chart_y(y, h, values[i], max)
      sp.fill_rect(x + i * slot, by, bw, y + h - by, theme_emphasis)
      i += 1
    end
    nil
  end

  def self.line_chart(sp, x, y, w, h, values, max)
    n = values.size
    n = 64 if n > 64
    max = _chart_max(values, max)
    return nil if max <= 0 || n <= 1 || w <= 0 || h <= 0
    sp.line(x, y + h - 1, x + w - 1, y + h - 1, theme_border)
    px = x
    py = _chart_y(y, h, values[0], max)
    sp.fill_circle(px, py, 1, theme_emphasis)
    i = 1
    while i < n
      qx = x + i * (w - 1) / (n - 1)
      qy = _chart_y(y, h, values[i], max)
      sp.line(px, py, qx, qy, theme_emphasis)
      sp.fill_circle(qx, qy, 1, theme_emphasis)
      px = qx
      py = qy
      i += 1
    end
    nil
  end
end
