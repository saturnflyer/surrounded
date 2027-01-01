module Surrounded
  # Triggers which run as refined procs. Requires Proc#refined from Ruby 4.1.
  #
  #   class MoneyTransfer
  #     extend Surrounded::Context
  #     refined_triggers
  #
  # Role methods are never added to the players. They are refinements of the
  # players' classes, active only inside trigger and role bodies. Each refinement
  # method checks which role its receiver plays, so two players of the same class
  # may play different roles.
  module RefinedTriggers
    # Triggers and disallow blocks which already exist can't be refined, and
    # would not find the role methods.
    def self.extend_object(base)
      if base.triggers.any? || base.instance_methods.any? { |name| name.match?(/\Adisallow_.+\?\z/) }
        raise ArgumentError, "use refined_triggers before defining triggers or disallow blocks"
      end

      super
    end

    def self.extended(base)
      base.include(InstanceMethods)
      # protect_triggers may be used before or after refined_triggers.
      base.extend(Guards) if base.singleton_class.include?(::Surrounded::AccessControl)
    end

    # The block is run with instance_exec because define_method refuses a refined
    # proc. That is why it can't take a block, and must use next and not return.
    def trigger(*names, &block)
      if block.nil?
        raise ArgumentError, "a method can't be refined after it is defined; define #{names.join(", ")} inside `refined_triggers do`"
      elsif block.parameters.any? { |type, _| type == :block }
        raise ArgumentError, "a refined trigger block can't take a block; define #{names.first} inside `refined_triggers do`"
      end

      super { |*args, **kwargs| instance_exec(*args, **kwargs, &refined_cast.refine(block)) }
    end

    # Methods defined in the block see the role methods. Public methods become
    # triggers and private methods are helpers for them. These are real methods:
    # return, blocks, and checked arguments all work.
    #
    # The block is evaluated now to find the names, and again for each new
    # combination of player classes, so it should only define methods.
    def define_refined_triggers(&block)
      names = Module.new(&block)
      define = ->(name) {
        ->(*args, **kwargs, &blk) { refined_cast.methods_in(block).instance_method(name).bind_call(self, *args, **kwargs, &blk) }
      }
      names.private_instance_methods(false).each do |name|
        define_method(name, &define[name])
        private name
      end
      names.instance_methods(false).each do |name|
        define_trigger_action(name, &define[name])
        define_trigger(name)
        store_trigger(name)
      end
    end
    private :define_refined_triggers

    SEND = proc { |player, message, args, kwargs, block| player.public_send(message, *args, **kwargs, &block) }

    def forward_trigger(receiver, message, alternate = message)
      if %w[__id__ __send__].include?(message.to_s)
        raise ArgumentError, "you may not forward '#{message}`"
      end

      define_trigger_action(alternate) do |*args, **kwargs, &block|
        refined_cast.refine(SEND).call(send(receiver), message, args, kwargs, block)
      end
      define_trigger(alternate)
      store_trigger(alternate)
    end
    alias_method :forward, :forward_trigger

    def protect_triggers
      super
      extend(Guards)
    end
    private :protect_triggers

    module Guards
      private

      def disallow(*names, &block)
        super { instance_exec(&refined_cast.refine(block)) }
      end
      alias_method :guard, :disallow
    end

    # Roles written as modules become refinements. Other types of role (wrap,
    # delegate_class, interface) are left to Surrounded.
    def refined_roles
      role_blocks
    end

    # One Refinements for each combination of roles, behaviors, and player classes.
    def refinements_for(cast)
      key = cast.map { |role, behavior, player| [role, behavior, player.class] }
      (@refinements ||= {})[key] ||= Refinements.new(self, refined_roles, cast)
    end

    # Contexts whose triggers are running, newest first. Fiber storage is copied
    # to new fibers and threads, so blocks run in either still find their context.
    def running
      Fiber[running_key] || []
    end

    def running=(contexts)
      Fiber[running_key] = contexts
    end

    def running_key
      @running_key ||= :"surrounded_running_#{object_id}"
    end

    module InstanceMethods
      private

      # Does this object play a role with this behavior in this context?
      def refined_player?(object, behavior)
        behaviors = refined_players[object]
        behavior ? !!behaviors&.include?(behavior) : !!behaviors
      end

      def refined_role(name)
        role_map.current_player(name)
      end

      def refined_players
        @__refined_players__ ||= refined_casting.each_with_object({}.compare_by_identity) { |(_, behavior, player), players|
          (players[player] ||= []) << behavior
        }
      end

      def refined_cast
        @__refined_cast__ ||= self.class.refinements_for(refined_casting)
      end

      # The role map can only be read with a block.
      def refined_casting
        [].tap { |cast| role_map.each { |role, behavior, player| cast << [role, behavior.to_s, player] } }
      end

      def map_role(...)
        @__refined_players__ = nil if @__refined_players__
        @__refined_cast__ = nil if @__refined_cast__
        super
      end

      def apply_behaviors
        self.class.running = [self, *self.class.running]
        super
      end

      def remove_behaviors
        super
      ensure
        self.class.running = self.class.running.drop(1)
      end

      # The role is a refinement, so there is nothing to put on the player.
      def apply_behavior(role, behavior, object)
        self.class.refined_roles.key?(behavior.to_s) ? object : super
      end

      def remove_behavior(role, behavior, object)
        self.class.refined_roles.key?(behavior.to_s) ? object : super
      end
    end

    # Stands in for the method of a role which uses super.
    SuperGuard = Struct.new(:name, :method) do
      def running?(player)
        (Fiber[:surrounded_super] || []).any? { |running, object| running == name && object.equal?(player) }
      end

      def bind_call(player, ...)
        before = Fiber[:surrounded_super]
        Fiber[:surrounded_super] = [[name, player], *before]
        method.bind_call(player, ...)
      ensure
        Fiber[:surrounded_super] = before
      end
    end

    # The refinements for one combination of player classes, and the triggers
    # refined with them. Shared by every context object with that combination.
    class Refinements
      def initialize(context_class, role_blocks, cast)
        @context_class = context_class
        @procs = {}.compare_by_identity
        @method_modules = {}.compare_by_identity

        classes = cast.group_by { |_, _, player| player.class }
        # Blocks may only be refined by refinements which already exist, but
        # methods may be added to those later. Creating them empty lets each role
        # body see the methods of every other role.
        @refinements = Module.new { classes.each_key { |klass| refine(klass) {} } }
        behaviors = cast.map { |_, behavior, _| behavior }.uniq
          .select { |behavior| role_blocks.key?(behavior) }
          .to_h { |behavior| [behavior, Module.new(&role_blocks[behavior].refined(@refinements))] }
        roles = cast.map(&:first)

        classes.each do |klass, players|
          played = players.map { |_, behavior, _| behavior }.uniq & behaviors.keys
          add_role_readers(klass, roles)
          add_role_methods(klass, behaviors.slice(*played))
        end
      end

      def refine(block)
        @procs[block] ||= block.refined(@refinements)
      end

      def methods_in(block)
        @method_modules[block] ||= Module.new(&block.refined(@refinements))
      end

      private

      # Lets a role method name another role, without the player including
      # Surrounded. The player's own methods win, as they do with method_missing.
      def add_role_readers(klass, roles)
        context_class = @context_class
        roles = roles.reject { |role| klass.method_defined?(role) || klass.private_method_defined?(role) }
        refining(klass) do
          roles.each do |role|
            define_method(role) do
              context = context_class.running.find { |running| running.__send__(:refined_player?, self, nil) }
              context ? context.__send__(:refined_role, role) : super()
            end
            private role
          end
        end
      end

      def add_role_methods(klass, behaviors)
        context_class = @context_class
        # The last role applied wins, as it does with extend.
        candidates = Hash.new { |hash, name| hash[name] = [] }
        behaviors.to_a.reverse_each do |behavior, mod|
          (mod.instance_methods(false) + mod.private_instance_methods(false)).each do |name|
            method = mod.instance_method(name)
            candidates[name] << [behavior, uses_super?(method) ? guard_super(name, method) : method, mod.private_method_defined?(name)]
          end
        end

        refining(klass) do
          candidates.each do |name, owners|
            define_method(name) do |*args, **kwargs, &block|
              found = nil
              context_class.running.each do |context|
                break if (found = owners.find { |behavior, _, _| context.__send__(:refined_player?, self, behavior) })
              end
              found = nil if found && SuperGuard === found[1] && found[1].running?(self)
              found ? found[1].bind_call(self, *args, **kwargs, &block) : super(*args, **kwargs, &block)
            end
            private name if owners.all? { |_, _, hidden| hidden }
          end
        end
      end

      # Ruby skips a refinement for super only when the running method belongs to
      # it. A role method is run by the method which chose it, so its super would
      # find that same method and never end. While a role method which uses super
      # is running, calls to the same name on the same player go to the player.
      #
      # So a role method which uses super can't also call itself.
      def guard_super(name, method)
        SuperGuard.new(name, method)
      end

      def uses_super?(method)
        iseq = RubyVM::InstructionSequence.of(method)
        !!iseq&.disasm&.match?(/\binvokesuper(forward)?\b/)
      end

      def refining(klass, &block)
        @refinements.module_eval { refine(klass, &block) }
      end
    end
  end
end
