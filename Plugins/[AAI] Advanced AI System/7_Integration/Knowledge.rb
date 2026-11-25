module AdvancedAI
  HIDE_UNSEEN_INFO = false
  FULL_KNOWLEDGE_MODES = [4]
  ASSUME_STAB_FOR_UNKNOWN_MOVES = true

  module Knowledge
    STAB_GUESSES = {
      NORMAL:   [:BODYSLAM, :HYPERVOICE],
      FIRE:     [:FIREPUNCH, :FLAMETHROWER],
      WATER:    [:WATERFALL, :SURF],
      GRASS:    [:SEEDBOMB, :ENERGYBALL],
      ELECTRIC: [:THUNDERPUNCH, :THUNDERBOLT],
      ICE:      [:ICEPUNCH, :ICEBEAM],
      FIGHTING: [:BRICKBREAK, :AURASPHERE],
      POISON:   [:POISONJAB, :SLUDGEBOMB],
      GROUND:   [:EARTHQUAKE, :EARTHPOWER],
      FLYING:   [:DRILLPECK, :AIRSLASH],
      PSYCHIC:  [:ZENHEADBUTT, :PSYCHIC],
      BUG:      [:XSCISSOR, :BUGBUZZ],
      ROCK:     [:ROCKSLIDE, :POWERGEM],
      GHOST:    [:SHADOWCLAW, :SHADOWBALL],
      DRAGON:   [:DRAGONCLAW, :DRAGONPULSE],
      DARK:     [:CRUNCH, :DARKPULSE],
      STEEL:    [:IRONHEAD, :FLASHCANNON],
      FAIRY:    [:PLAYROUGH, :DAZZLINGGLEAM]
    }

    @depth = 0
    @hiding = false
    @battle = nil
    @memo = {}
    @disclosed_items = {}

    class << self
      attr_reader :battle

      def hiding?
        @hiding
      end

      def with_scope(battle, full_knowledge)
        if @depth > 0
          @depth += 1
          begin
            return yield
          ensure
            @depth -= 1
          end
        end
        @depth = 1
        @hiding = !full_knowledge
        @battle = battle
        @memo = {}
        begin
          yield
        ensure
          @depth = 0
          @hiding = false
          @battle = nil
          @memo = {}
        end
      end

      def full_knowledge_for?(ai, idx_battler)
        return true unless HIDE_UNSEEN_INFO
        var = AdvancedAI::AI_MODE_VARIABLE
        mode = (var && defined?($game_variables) && $game_variables) ? $game_variables[var] : nil
        return true if FULL_KNOWLEDGE_MODES.include?(mode)
        battle = ai.battle
        side = battle.opposes?(idx_battler) ? 1 : 0
        trainers = ai.instance_variable_get(:@trainers)
        trainer = trainers && trainers[side] && trainers[side][battle.pbGetOwnerIndexFromBattlerIndex(idx_battler)]
        trainer.respond_to?(:has_skill_flag?) && trainer.has_skill_flag?("Omniscient") ? true : false
      rescue StandardError
        false
      end

      def hidden_battler?(battler)
        return false unless @hiding
        battler.index && battler.battle.pbOwnedByPlayer?(battler.index)
      rescue StandardError
        false
      end

      def hidden_pokemon?(pkmn)
        return false unless @hiding && @battle
        return false unless defined?($player) && $player
        $player.party.any? { |p| p.equal?(pkmn) }
      end

      def known_move_ids(battle, personal_id)
        memo([:known, battle.object_id, personal_id]) do
          store = AdvancedAI::MoveMemory.instance_variable_get(:@battle_memory)
          mem = store && store[battle.object_id]
          ids = []
          mem&.each { |key, val| ids.concat(val[:moves] || []) if key.end_with?("_#{personal_id}") }
          ids.uniq
        end
      end

      def memo(key)
        return yield unless @depth > 0
        return @memo[key] if @memo.key?(key)
        @memo[key] = yield
      end

      def stab_guesses(types, physical, known_damaging_types, known_count)
        return [] unless ASSUME_STAB_FOR_UNKNOWN_MOVES
        free = 4 - known_count
        return [] if free <= 0
        ids = []
        types.compact.uniq.each do |type|
          next if known_damaging_types.include?(type)
          pair = STAB_GUESSES[type]
          next unless pair
          id = physical ? pair[0] : pair[1]
          ids << id if GameData::Move.exists?(id)
        end
        ids.first(free)
      end

      def slot_aligned(list, known, fillers)
        result = []
        pending = fillers.dup
        fallback = list.find { |m| m && known.include?(m.id) }
        list.each do |m|
          if m && known.include?(m.id)
            result << m
          elsif (filler = pending.shift)
            result << filler
          elsif fallback
            result << fallback
          else
            break
          end
        end
        result.concat(pending)
        result
      end

      def disclose_item(battle, battler_or_pkmn, item_id)
        return unless battle && battler_or_pkmn && item_id
        pkmn = battler_or_pkmn.respond_to?(:pokemon) ? battler_or_pkmn.pokemon : battler_or_pkmn
        return unless pkmn.respond_to?(:personalID)
        (@disclosed_items[battle.object_id] ||= {})[pkmn.personalID] = item_id
      end

      def item_disclosed?(battle, pkmn, item_id)
        return false unless battle && pkmn && item_id
        store = @disclosed_items[battle.object_id]
        store ? store[pkmn.personalID] == item_id : false
      end

      def scan_message(battle, msg)
        return unless msg.is_a?(String)
        battle.allBattlers.each do |b|
          next unless b.pbOwnedByPlayer?
          id = b.instance_variable_get(:@item_id)
          next unless id
          name = GameData::Item.try_get(id)&.name
          disclose_item(battle, b, id) if name && !name.empty? && msg.include?(name)
        end
      rescue StandardError
        nil
      end

      def cleanup(battle)
        @disclosed_items.delete(battle.object_id)
      end
    end
  end

  module KnowledgeAIScope
    def pbDefaultChooseEnemyCommand(idx_battler)
      full = AdvancedAI::Knowledge.full_knowledge_for?(self, idx_battler)
      AdvancedAI::Knowledge.with_scope(@battle, full) { super }
    end

    def pbDefaultChooseNewEnemy(idx_battler, *args)
      full = AdvancedAI::Knowledge.full_knowledge_for?(self, idx_battler)
      AdvancedAI::Knowledge.with_scope(@battle, full) { super }
    end
  end

  module KnowledgeBattler
    def moves
      list = super
      return list unless AdvancedAI::Knowledge.hidden_battler?(self)
      AdvancedAI::Knowledge.memo([:battler_moves, object_id, list.object_id]) do
        known = AdvancedAI::Knowledge.known_move_ids(AdvancedAI::Knowledge.battle || @battle, @pokemon.personalID)
        visible = list.select { |m| m && known.include?(m.id) }
        damaging_types = visible.select(&:damagingMove?).map(&:type)
        guesses = AdvancedAI::Knowledge.stab_guesses(pbTypes(true), attack >= spatk, damaging_types, visible.length)
        fillers = guesses.map { |id| Battle::Move.from_pokemon_move(@battle, Pokemon::Move.new(id)) }
        AdvancedAI::Knowledge.slot_aligned(list, known, fillers)
      end
    end

    def eachMove
      return super unless AdvancedAI::Knowledge.hidden_battler?(self)
      known = AdvancedAI::Knowledge.known_move_ids(AdvancedAI::Knowledge.battle || @battle, @pokemon.personalID)
      @moves.each_with_index { |m, i| yield m, i if m && known.include?(m.id) }
    end

    def item_id
      id = super
      return id unless id && AdvancedAI::Knowledge.hidden_battler?(self)
      AdvancedAI::Knowledge.item_disclosed?(AdvancedAI::Knowledge.battle || @battle, @pokemon, id) ? id : nil
    end

    def item
      return super unless AdvancedAI::Knowledge.hidden_battler?(self)
      id = item_id
      id ? GameData::Item.try_get(id) : nil
    end

    def hasActiveItem?(check_item, ignore_fainted = false)
      return false if AdvancedAI::Knowledge.hidden_battler?(self) && item_id.nil?
      super
    end

    def pbHeldItemTriggered(item_to_use, own_item = true, fling = false)
      AdvancedAI::Knowledge.disclose_item(@battle, self, item_to_use) if own_item
      super
    end
  end

  module KnowledgePokemon
    def moves
      list = super
      return list unless AdvancedAI::Knowledge.hidden_pokemon?(self)
      AdvancedAI::Knowledge.memo([:pokemon_moves, object_id, list.object_id]) do
        known = AdvancedAI::Knowledge.known_move_ids(AdvancedAI::Knowledge.battle, personalID)
        visible = list.select { |m| m && known.include?(m.id) }
        damaging_types = visible.map { |m| GameData::Move.try_get(m.id) }.compact
                                .select { |d| d.power.to_i > 0 }.map(&:type)
        guesses = AdvancedAI::Knowledge.stab_guesses(types, attack >= spatk, damaging_types, visible.length)
        AdvancedAI::Knowledge.slot_aligned(list, known, guesses.map { |id| Pokemon::Move.new(id) })
      end
    end

    def item_id
      id = super
      return id unless id && AdvancedAI::Knowledge.hidden_pokemon?(self)
      AdvancedAI::Knowledge.item_disclosed?(AdvancedAI::Knowledge.battle, self, id) ? id : nil
    end

    def item
      return super unless AdvancedAI::Knowledge.hidden_pokemon?(self)
      id = item_id
      id ? GameData::Item.try_get(id) : nil
    end
  end

  module KnowledgeBattle
    def pbCommonAnimation(name, user = nil, targets = nil)
      if user && ["UseItem", "EatBerry"].include?(name)
        AdvancedAI::Knowledge.disclose_item(self, user, user.instance_variable_get(:@item_id))
      end
      super
    end

    def pbDisplay(msg, &block)
      AdvancedAI::Knowledge.scan_message(self, msg)
      super
    end

    def pbDisplayBrief(msg)
      AdvancedAI::Knowledge.scan_message(self, msg)
      super
    end

    def pbDisplayPaused(msg, &block)
      AdvancedAI::Knowledge.scan_message(self, msg)
      super
    end
  end
end

module AdvancedAI
  module KnowledgeCleanup
    def cleanup_battle(battle)
      AdvancedAI::Knowledge.cleanup(battle) if battle
      super
    end
  end
end

AdvancedAI::MoveMemory.singleton_class.prepend(AdvancedAI::KnowledgeCleanup) unless
  AdvancedAI::MoveMemory.singleton_class.ancestors.include?(AdvancedAI::KnowledgeCleanup)
Battle::AI.prepend(AdvancedAI::KnowledgeAIScope) unless Battle::AI.ancestors.include?(AdvancedAI::KnowledgeAIScope)
Battle::Battler.prepend(AdvancedAI::KnowledgeBattler) unless Battle::Battler.ancestors.include?(AdvancedAI::KnowledgeBattler)
Pokemon.prepend(AdvancedAI::KnowledgePokemon) unless Pokemon.ancestors.include?(AdvancedAI::KnowledgePokemon)
Battle.prepend(AdvancedAI::KnowledgeBattle) unless Battle.ancestors.include?(AdvancedAI::KnowledgeBattle)
