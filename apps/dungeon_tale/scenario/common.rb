# Scenes any floor's event may play (play :spring). Named in
# scenario.json's "common"; kept in memory the whole game, so keep it short.

# A spring that heals the party, three times in all, wherever it is.
scene :spring do
  if count(:spring) >= 3
    say "泉は涸れていた。", en: "The spring has run dry."
  else
    ask "澄んだ泉がある。水を飲みますか？", en: "A clear spring. Drink from it?" do |yes|
      if yes
        say "冷たい水で力がよみがえった。", en: "The cold water restores you."
        recover
        add :spring
      else
        say :stay
      end
    end
  end
end
