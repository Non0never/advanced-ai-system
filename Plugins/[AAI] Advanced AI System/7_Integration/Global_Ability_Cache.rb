module AdvancedAI
  module GlobalAbilityCache
    module BattleExt
      def pbCheckGlobalAbility(abil, check_mold_breaker = false)
        cache = @aai_global_ability_cache
        return super if !cache || check_mold_breaker || !@aai_global_ability_cache_owner.equal?(self)
        return cache[abil] if cache.key?(abil)
        cache[abil] = super
      end

      def aai_with_global_ability_cache
        return yield if @aai_global_ability_cache && @aai_global_ability_cache_owner.equal?(self)
        @aai_global_ability_cache = {}
        @aai_global_ability_cache_owner = self
        begin
          yield
        ensure
          @aai_global_ability_cache = nil
          @aai_global_ability_cache_owner = nil
        end
      end
    end

    module AIExt
      def pbDefaultChooseEnemyCommand(*args, &block)
        @battle.aai_with_global_ability_cache { super }
      end

      def pbDefaultChooseNewEnemy(*args, &block)
        @battle.aai_with_global_ability_cache { super }
      end
    end
  end
end

Battle.prepend(AdvancedAI::GlobalAbilityCache::BattleExt) unless
  Battle.ancestors.include?(AdvancedAI::GlobalAbilityCache::BattleExt)
Battle::AI.prepend(AdvancedAI::GlobalAbilityCache::AIExt) unless
  Battle::AI.ancestors.include?(AdvancedAI::GlobalAbilityCache::AIExt)
