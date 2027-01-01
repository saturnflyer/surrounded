module Surrounded
  # Triggers which run as refined procs. Requires Proc#refined from Ruby 4.1.
  #
  #   class MoneyTransfer
  #     extend Surrounded::Context
  #     refined_triggers
  #
  # Role methods are never added to the players. They are refinements of each
  # player's singleton class, active only inside trigger and role bodies, so two
  # players of the same class may play different roles.
  #
  # Ruby leaves a mark in a refined singleton class. Marshal can't dump a player
  # after it has been refined, and nothing can undo that.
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
    # The block is evaluated now to find the names, and again for each
    # context object, so it should only define methods.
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

    module InstanceMethods
      private

      def refined_role(name)
        role_map.current_player(name)
      end

      def refined_cast
        @__refined_cast__ ||= Refinements.new(self, self.class.refined_roles, refined_casting)
      end

      # The role map can only be read with a block.
      def refined_casting
        [].tap { |cast| role_map.each { |role, behavior, player| cast << [role, behavior.to_s, player] } }
      end

      def map_role(...)
        @__refined_cast__ = nil if @__refined_cast__
        super
      end

      # The role is a refinement, so there is nothing to put on the player.
      def apply_behavior(role, behavior, object)
        self.class.refined_roles.key?(behavior.to_s) ? object : super
      end

      def remove_behavior(role, behavior, object)
        self.class.refined_roles.key?(behavior.to_s) ? object : super
      end
    end

    # The refinements for the players of one context object, and the triggers
    # refined with them.
    class Refinements
      def initialize(context, role_blocks, cast)
        @procs = {}.compare_by_identity
        @method_modules = {}.compare_by_identity
        bodies = bodies_by_player(role_blocks, cast)
        # Blocks may only be refined by refinements which already exist, but
        # methods may be added to those later. Creating them empty lets each role
        # body see the methods of every other role.
        @refinements = Module.new { bodies.each_key { |player| refine(player.singleton_class) {} } }
        roles = cast.map(&:first)

        bodies.each do |player, blocks|
          add_role_readers(player, context, roles)
          add_role_methods(player, blocks)
        end
      end

      def refine(block)
        @procs[block] ||= block.refined(@refinements)
      end

      def methods_in(block)
        @method_modules[block] ||= Module.new(&block.refined(@refinements))
      end

      private

      # Only players with role methods are refined. Others, such as integers, may
      # not have a singleton class.
      def bodies_by_player(role_blocks, cast)
        cast.each_with_object({}.compare_by_identity) do |(_, behavior, player), bodies|
          body = role_blocks[behavior]
          (bodies[player] ||= []) << body if body
        end
      end

      # Lets a role method name another role, without the player including
      # Surrounded. The player's own methods win, as they do with method_missing.
      def add_role_readers(player, context, roles)
        klass = player.singleton_class
        roles = roles.reject { |role| klass.method_defined?(role) || klass.private_method_defined?(role) }
        refining(player) do
          roles.each do |role|
            define_method(role) { context.__send__(:refined_role, role) }
            private role
          end
        end
      end

      # When one object plays several roles the last role applied wins, as it
      # does with extend.
      def add_role_methods(player, blocks)
        refinements = @refinements
        refining(player) do
          blocks.each { |block| module_eval(&block.refined(refinements)) }
        end
      end

      def refining(player, &block)
        @refinements.module_eval { refine(player.singleton_class, &block) }
      end
    end
  end
end
