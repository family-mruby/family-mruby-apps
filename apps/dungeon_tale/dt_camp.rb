# dungeon_tale engine: the camp -- casting healing spells between
# battles. The same menu as DtBattle's (see dt_battle.rb): who casts,
# which spell, on whom. Cancelling at the first question leaves the camp.
class DtCamp
  ASK_WHO = 0
  ASK_SPELL = 1
  ASK_ALLY = 2

  attr_reader :labels

  def initialize(game)
    @game = game
    @sc = game.scenario
    @members = game.party.members
    @closed = false
    ask(ASK_WHO)
  end

  def closed? = @closed

  def actor
    @ask == ASK_WHO ? nil : @caster
  end

  def enabled?(i)
    @enabled[i]
  end

  def cancellable? = true

  def choose(i)
    return unless i < @labels.length && @enabled[i]
    case @ask
    when ASK_WHO
      @caster = i
      ask(ASK_SPELL)
    when ASK_SPELL
      @spell = @spells[i]
      if @sc.spell(@spell)["target"] == "party"
        cast(nil)
      else
        ask(ASK_ALLY)
      end
    when ASK_ALLY then cast(@members[i])
    end
  end

  def cancel
    if @ask == ASK_WHO
      @closed = true
    else
      ask(@ask - 1)
    end
  end

  private

  # Cast the chosen spell on target (nil: the whole party).
  def cast(target)
    m = @members[@caster]
    spell = @sc.spell(@spell)
    m.mp -= spell["mp"]
    @game.line("cast", m.name, spell["name"])
    @game.heal(target, spell)
    ask(ASK_WHO)
  end

  def ask(what)
    @ask = what
    @labels = []
    @enabled = []
    case what
    when ASK_WHO
      @members.each do |m|
        @labels << m.name
        @enabled << (m.alive? && !heal_spells(m).empty?)
      end
    when ASK_SPELL
      m = @members[@caster]
      @spells = heal_spells(m)
      @spells.each do |id|
        spell = @sc.spell(id)
        @labels << "#{spell["name"]} #{spell["mp"]}"
        @enabled << (m.mp >= spell["mp"])
      end
    when ASK_ALLY
      @members.each do |t|
        @labels << t.name
        @enabled << (t.alive? && t.hp < t.max_hp)
      end
    end
  end

  # The spells m knows that work outside battle.
  def heal_spells(m)
    m.spells.select { |id| @sc.spell(id)["kind"] == "heal" }
  end
end
