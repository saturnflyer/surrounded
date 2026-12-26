require "triad"
require "forwardable"
module Surrounded
  module Context
    class RoleMap
      extend Forwardable

      class << self
        # Build a role map class which stores its roles in the given container class.
        # Ex: RoleMap.from_base(SomeCustomContainer)
        def from_base(klass = ::Triad)
          Class.new(self).tap do |role_mapper|
            # Name the class to make debugging easier. Ruby 3.2 and earlier can't.
            if role_mapper.respond_to?(:set_temporary_name)
              role_mapper.set_temporary_name("#{self}::Container(#{klass})")
            end
            role_mapper.container_class = klass
          end
        end

        attr_writer :container_class
      end

      def_delegators :container, :each, :values, :keys

      def container
        @container ||= self.class.instance_variable_get(:@container_class).new
      end

      # Assign an object to a role in the container. The object is also kept
      # here by role because a container may index its values by equality, where
      # role players which are equal to each other look like a single object.
      def update(role, behavior_name, object)
        container.update(role, behavior_name, object).tap { assigned[role] = object }
      end

      # Check if a role exists in the map
      def role?(role)
        assigned.key?(role)
      end

      # Record the behaviored player applied to a role for the duration of a
      # trigger. The assigned domain object stays in the container; the player
      # (a wrapper, or the same object for cast roles) is tracked here.
      def apply(role, player)
        applied[role] = player
      end

      # The player a role currently presents: the applied player while a trigger
      # is running, otherwise the assigned domain object.
      def current_player(role)
        applied.fetch(role) { assigned_player(role) }
      end

      # Forget all applied players, e.g. after a trigger removes behaviors.
      def reset_applied
        applied.clear
      end

      # Check if an object is playing a role in this map, by identity — whether
      # it is the assigned domain object or the applied player wrapping it.
      def role_player?(object)
        assigned.each_value { |player| return true if player.equal?(object) }
        applied.each_value { |player| return true if player.equal?(object) }
        false
      end

      # Get the domain object assigned to the given role
      def assigned_player(role)
        assigned.fetch(role) { values(role).first }
      end

      private

      def assigned
        @assigned ||= {}
      end

      def applied
        @applied ||= {}
      end
    end
  end
end
