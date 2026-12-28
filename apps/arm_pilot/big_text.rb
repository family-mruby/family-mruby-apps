# The words of the full screen in the font of 16 dots, instead of the small
# one drawn twice as large. FmrbUI draws and measures with the small font at a
# scale, so it gets this in place of the app and of its FmrbGfx: the same
# calls, in the font that is set. Its widgets are made for the scale 2, as
# high as this font.
class ArmBigText
  FONT = [:ja, 16]

  # Whether this machine has it.
  def self.there?
    FmrbGfx.resolve_font(FONT) == FONT
  end

  def initialize(app)
    @app = app
    @gfx = app.gfx
  end

  # What FmrbUI asks the app.
  def gfx = self
  def user_area_width = @app.user_area_width
  def user_area_height = @app.user_area_height
  def resize_corner = @app.resize_corner
  def attach_ui(ui) = @app.attach_ui(ui)

  # And what it asks its FmrbGfx.
  def current_text_size = 2
  def set_text_size(size) = nil
  def text_width(str, family = nil) = @gfx.text_width(str)
  def fit_text(str, width, mark = "", mark_w = nil, family = nil) = @gfx.fit_text(str, width, mark)
  def draw_text_mixed(x, y, str, color) = @gfx.draw_text(x, y, str, color)
  def fill_rect(x, y, w, h, color) = @gfx.fill_rect(x, y, w, h, color)
  def fill_round_rect(x, y, w, h, r, color) = @gfx.fill_round_rect(x, y, w, h, r, color)
  def draw_round_rect(x, y, w, h, r, color) = @gfx.draw_round_rect(x, y, w, h, r, color)
  def present = @gfx.present
end
