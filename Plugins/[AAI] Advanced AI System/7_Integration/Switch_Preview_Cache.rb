module AdvancedAI
  module SwitchPreviewCache
    def pbDefaultChooseEnemyCommand(*args, &block)
      aai_with_switch_preview_cache { super }
    end

    def pbDefaultChooseNewEnemy(*args, &block)
      aai_with_switch_preview_cache { super }
    end

    def aai_with_switch_preview_cache
      return yield if @aai_switch_preview_cache
      @aai_switch_preview_cache = { preview: {}, incoming: {} }
      begin
        yield
      ensure
        @aai_switch_preview_cache = nil
      end
    end

    private

    def switch_entry_hp_preview(pkmn, index)
      cache = @aai_switch_preview_cache
      return super unless cache && pkmn
      key = [pkmn.object_id, index]
      entry = cache[:preview][key]
      return entry[1] if entry && entry[0].equal?(pkmn)
      probe = super
      cache[:preview][key] = [pkmn, probe]
      probe
    end

    def calculate_incoming_damage(switch_pkmn, move, attacker, current_user = nil)
      cache = @aai_switch_preview_cache
      return super unless cache && switch_pkmn && move && attacker
      key = [switch_pkmn.object_id, move.id, move.class, attacker.index, attacker.object_id,
             current_user ? get_battler_index(current_user) : nil]
      return cache[:incoming][key] if cache[:incoming].key?(key)
      cache[:incoming][key] = super
    end

    def calculate_party_speed(pkmn, current_user = nil)
      return super unless @aai_switch_preview_cache && pkmn && !pkmn.fainted? && !pkmn.egg?
      probe = switch_entry_hp_preview(pkmn, get_battler_index(current_user || @user || 1))
      speed_stage = probe.stages[:SPEED]
      item_id = probe.item_id
      unburden = probe.effects[PBEffects::Unburden]
      begin
        super
      ensure
        probe.stages[:SPEED] = speed_stage
        probe.item = item_id if probe.item_id != item_id
        probe.effects[PBEffects::Unburden] = unburden
      end
    end
  end
end

Battle::AI.prepend(AdvancedAI::SwitchPreviewCache) unless
  Battle::AI.ancestors.include?(AdvancedAI::SwitchPreviewCache)
