# The field's people, its chest, its sign and its monsters. The language is
# in the engine (apps/rd_engine/engine/event.rb).
music :field

encounter every: 24, foes: [:jelly, :bat]

person :elder, look: "Soldier-Blue", at: [13, 5], dir: :down do
  say "長老「ようこそ。\nここから先は、\nあなたが作る物語だ。」"
end

chest at: [19, 12], item: "薬草"

search at: [4, 11] do
  say "立て札「はじまりの野」"
end
