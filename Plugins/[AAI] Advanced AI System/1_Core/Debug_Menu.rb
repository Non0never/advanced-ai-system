
module AdvancedAI

  class DebugMenu
    def self.open(battle)
      return unless $DEBUG || Input.press?(Input::F9)

      loop do
        commands = [
          _INTL("Change AI Skill Level (Current: {1})", get_current_skill(battle)),
          _INTL("Toggle Wild Pokemon AI ({1})", AdvancedAI::ENABLE_WILD_POKEMON_AI ? "ON" : "OFF"),
          _INTL("Toggle Move Explanations ({1})", AdvancedAI.show_move_explanations? ? "ON" : "OFF"),
          _INTL("Toggle Logging ({1})", AdvancedAI::DEBUG_MODE ? "ON" : "OFF"),
          _INTL("Reset Learning System"),
          _INTL("Show AI Stats"),
          _INTL("Force AI Personality"),

          _INTL("Close Menu")
        ]

        choice = pbShowCommands(nil, commands, -1)

        case choice
        when 0
          change_skill_level(battle)
        when 1
          toggle_wild_ai
        when 2
          toggle_move_explanations
        when 3
          toggle_logging
        when 4
          reset_learning_system
        when 5
          show_ai_stats(battle)
        when 6
          force_personality(battle)
        else
          break
        end
      end
    end

    def self.get_current_skill(battle)
      battle.battlers.each do |b|
        next unless b && b.opposes?
        owner = battle.pbGetOwnerFromBattlerIndex(b.index) rescue nil
        next unless owner
        override = owner.instance_variable_get(:@aai_skill_override) rescue nil
        return override if override
        return owner&.skill_level || 50
      end
      return 50
    end

    def self.change_skill_level(battle)
      params = ChooseNumberParams.new
      params.setRange(0, 100)
      params.setDefaultValue(get_current_skill(battle))
      new_skill = pbMessageChooseNumber(_INTL("Set AI skill level (0-100):"), params)

      battle.battlers.each do |b|
        next unless b && b.opposes?
        owner = battle.pbGetOwnerFromBattlerIndex(b.index) rescue nil
        next unless owner
        if owner.respond_to?(:skill_level=)
          owner.skill_level = new_skill
        else
          owner.instance_variable_set(:@aai_skill_override, new_skill)
        end
      end

      pbMessage(_INTL("AI skill set to {1}!", new_skill))
      AdvancedAI.log("Skill level changed to #{new_skill} via debug menu", "Debug")
    end

    def self.toggle_wild_ai
      current = AdvancedAI::ENABLE_WILD_POKEMON_AI
      AdvancedAI.send(:remove_const, :ENABLE_WILD_POKEMON_AI)
      AdvancedAI.const_set(:ENABLE_WILD_POKEMON_AI, !current)
      pbMessage(_INTL("Wild Pokemon AI: {1}", !current ? "ON" : "OFF"))
    end

    def self.toggle_move_explanations
      current = AdvancedAI.show_move_explanations?
      AdvancedAI.send(:remove_const, :SHOW_MOVE_EXPLANATIONS)
      AdvancedAI.const_set(:SHOW_MOVE_EXPLANATIONS, !current)
      pbMessage(_INTL("Move Explanations: {1}", !current ? "ON" : "OFF"))
    end

    def self.toggle_logging
      current = AdvancedAI::DEBUG_MODE
      AdvancedAI.send(:remove_const, :DEBUG_MODE)
      AdvancedAI.const_set(:DEBUG_MODE, !current)
      pbMessage(_INTL("Debug Logging: {1}", !current ? "ON" : "OFF"))
    end

    def self.reset_learning_system
      if defined?(Battle::AI::LearningSystem)
        Battle::AI::LearningSystem.reset_all_patterns
        pbMessage(_INTL("Learning system reset! All patterns cleared."))
        AdvancedAI.log("Learning system reset via debug menu", "Debug")
      else
        pbMessage(_INTL("Learning system not loaded."))
      end
    end

    def self.show_ai_stats(battle)
      stats = []
      stats << "=== AI PERFORMANCE STATS ==="

      if defined?(Battle::AI::LearningSystem) && battle.ai
        learning = Battle::AI::LearningSystem
        stats << "Battles Analyzed: #{learning.total_battles || 0}"
        stats << "Patterns Learned: #{learning.pattern_count || 0}"
        stats << "Prediction Accuracy: #{learning.prediction_accuracy || 0}%"
      end

      if battle.respond_to?(:ai_switch_count)
        stats << "Switches Made: #{battle.ai_switch_count || 0}"
        stats << "Successful Switches: #{battle.ai_switch_success || 0}"
      end

      if battle.respond_to?(:move_history)
        stats << "Moves Tracked: #{battle.move_history.length}"
      end

      stats << "Current Skill: #{get_current_skill(battle)}"
      stats << "=========================="

      pbMessage(stats.join("\n"))
    end

    def self.force_personality(battle)
      personalities = ["Aggressive", "Defensive", "Balanced", "Hyper Offensive"]
      choice = pbMessage(_INTL("Choose AI personality:"), personalities, -1)
      return if choice < 0

      personality = personalities[choice].downcase.gsub(" ", "_").to_sym

      battle.battlers.each do |b|
        next unless b && b.opposes?
        b.battle_personality = personality if b.respond_to?(:battle_personality=)
      end

      pbMessage(_INTL("{1} personality activated!", personalities[choice]))
    end
  end

  class MoveExplanation
    @current_explanations = {}

    def self.set_explanation(battler, move, reason)
      return unless AdvancedAI.show_move_explanations?
      @current_explanations ||= {}
      @current_explanations[battler.index] = {
        move: move.name,
        reason: reason
      }
    end

    def self.get_explanation(battler)
      @current_explanations ||= {}
      return @current_explanations[battler.index]
    end

    def self.clear_explanation(battler)
      @current_explanations ||= {}
      @current_explanations.delete(battler.index)
    end

    def self.clear_all
      @current_explanations = {}
    end

    def self.generate_reason(move, user, target, score, battle)
      reasons = []

      if move.damagingMove? && target
        resolved_type = AdvancedAI::CombatUtilities.resolve_move_type(user, move)
        target_types = (target.pbTypes(true) rescue nil)
        if target_types
          type_mod = Effectiveness.calculate(resolved_type, *target_types)
          if Effectiveness.super_effective?(type_mod)
            reasons << "Super effective"
          elsif Effectiveness.not_very_effective?(type_mod)
            reasons << "Coverage"
          end
        end
      end

      if move.statusMove?
        case move.function_code
        when "RaiseUserAtk1", "RaiseUserSpAtk1"
          reasons << "Setup sweep"
        when "ParalyzeTarget", "ParalyzeTargetIfNotTypeImmune"
          reasons << "Paralyze fast threat"
        when "BurnTarget"
          reasons << "Burn physical attacker"
        when "PoisonTarget", "BadPoisonTarget"
          reasons << "Toxic stall"
        when "SleepTarget"
          reasons << "Remove threat"
        end
      end

      if move.healingMove?
        hp_percent = user.hp.to_f / user.totalhp
        if hp_percent < 0.3
          reasons << "Emergency recovery"
        else
          reasons << "Sustain bulk"
        end
      end

      if move.priority > 0
        if target.hp < target.totalhp * 0.3
          reasons << "Revenge kill"
        else
          reasons << "Priority strike"
        end
      end

      fc = move.function_code.to_s
      if fc.include?("SwitchOutUser") || [:BATONPASS, :UTURN, :VOLTSWITCH, :FLIPTURN].include?(move.id)
        reasons << "Gain momentum"
      end

      if score >= 120
        reasons << "KO threat"
      elsif score >= 100
        reasons << "High damage"
      end

      reasons << "Best option" if reasons.empty?

      return reasons.join(" + ")
    end
  end
end

class Battle
  alias_method :aai_debug_pbCommandPhase, :pbCommandPhase unless method_defined?(:aai_debug_pbCommandPhase) || private_method_defined?(:aai_debug_pbCommandPhase)
  def pbCommandPhase
    if Input.trigger?(Input::F9) && ($DEBUG || AdvancedAI::DEBUG_MODE)
      AdvancedAI::DebugMenu.open(self)
    end
    aai_debug_pbCommandPhase
  end
end

class Battle::Battler
  alias_method :aai_explain_pbUseMove, :pbUseMove unless method_defined?(:aai_explain_pbUseMove) || private_method_defined?(:aai_explain_pbUseMove)
  def pbUseMove(choice, specialUsage = false)
    if !pbOwnedByPlayer? && AdvancedAI.show_move_explanations?
      explanation = AdvancedAI::MoveExplanation.get_explanation(self)
      if explanation
        @battle.pbDisplayPaused(_INTL("{1} ({2})", explanation[:move], explanation[:reason]))
        AdvancedAI::MoveExplanation.clear_explanation(self)
      end
    end

    aai_explain_pbUseMove(choice, specialUsage)
  end
end

if defined?(AdvancedAI) && AdvancedAI::DEBUG_MODE
  echoln "[AAI Debug] Debug Menu & Move Explanations loaded"
  echoln "[AAI Debug] Note: AI explanation integration will be loaded after Move_Scorer"
end
