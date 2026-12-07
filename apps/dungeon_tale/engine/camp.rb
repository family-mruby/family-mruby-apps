# dungeon_tale engine: the camp -- healing and curing between battles,
# with spells or items. The same menu as DtBattle's (see battle.rb): who casts (or the
# bag), which spell (or item), on whom. Cancelling at the first question
# leaves the camp.
class DtCamp
  ASK_WHO = 0
  ASK_SPELL = 1
  ASK_ITEM = 2
  ASK_ALLY = 3

  BAG = 4                 # the slot after the members'

  attr_reader :labels

  def initialize(game)
    @game = game
    @sc = game.scenario
    @party = game.party
    @members = @party.members
    @closed = false
    ask(ASK_WHO)
  end

  def closed? = @closed

  def actor
    @ask == ASK_WHO || @item ? nil : @caster
  end

  def enabled?(i)
    @enabled[i]
  end

  def cancellable? = true

  def choose(i)
    return unless i < @labels.length && @enabled[i]
    case @ask
    when ASK_WHO
      if i == BAG
        ask(ASK_ITEM)
      else
        @caster = i
        ask(ASK_SPELL)
      end
    when ASK_SPELL
      @spell = @spells[i]
      if @sc.spell(@spell)["target"] == "party"
        cast(nil)
      else
        ask(ASK_ALLY)
      end
    when ASK_ITEM
      @item = @items[i]
      ask(ASK_ALLY)
    when ASK_ALLY
      if @item
        @game.use_item(nil, @item, @members[i])
        if @party.count(@item) > 0 then ask(ASK_ALLY)
        elsif @party.items.empty? then ask(ASK_WHO)
        else ask(ASK_ITEM)
        end
      else
        cast(@members[i])
      end
    end
  end

  def cancel
    case @ask
    when ASK_WHO then @closed = true
    when ASK_ALLY then ask(@item ? ASK_ITEM : ASK_SPELL)
    else ask(ASK_WHO)
    end
  end

  private

  # Cast the chosen spell on target (nil: the whole party).
  def cast(target)
    m = @members[@caster]
    spell = @sc.spell(@spell)
    m.mp -= spell["mp"]
    @game.line("cast", m.name, spell["name"])
    if spell["kind"] == "cure"
      @game.cure(target)
    else
      @game.heal(target, spell)
    end
    ask(ASK_WHO)
  end

  def ask(what)
    @ask = what
    @labels = []
    @enabled = []
    case what
    when ASK_WHO
      @item = nil
      @members.each do |m|
        @labels << m.name
        @enabled << (m.alive? && !@game.quiet? && !heal_spells(m).empty?)
      end
      @labels << @sc.text("cmd_item")
      @enabled << !@party.items.empty?
    when ASK_SPELL
      m = @members[@caster]
      @spells = heal_spells(m)
      @spells.each do |id|
        spell = @sc.spell(id)
        @labels << "#{spell["name"]} #{spell["mp"]}"
        @enabled << (m.mp >= spell["mp"])
      end
    when ASK_ITEM
      @item = nil
      @items = @party.items
      @items.each do |id|
        @labels << "#{@sc.item(id)["name"]} #{@party.count(id)}"
        @enabled << true
      end
    when ASK_ALLY
      kind = (@item ? @sc.item(@item) : @sc.spell(@spell))["kind"]
      @members.each do |t|
        @labels << t.name
        @enabled << @game.helps?(kind, t)
      end
    end
  end

  # The spells m knows that work outside battle.
  def heal_spells(m)
    m.spells.select do |id|
      kind = @sc.spell(id)["kind"]
      kind == "heal" || kind == "cure"
    end
  end
end
