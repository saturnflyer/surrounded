require "test_helper"

# Implements only the methods which are required of a container.
class HashContainer
  def initialize
    @roles = {}
  end

  def update(role, behavior_name, object)
    @roles[role] = [behavior_name, object]
  end

  def each
    @roles.each { |role, (behavior_name, object)| yield role, behavior_name, object }
  end

  def values(role = nil)
    role ? [@roles.fetch(role).last] : @roles.values.map(&:last)
  end

  def keys
    @roles.keys
  end
end

class SpecialTriad < Triad
end

class SpecialRoleMap < Surrounded::Context::RoleMap
end

describe Surrounded::Context, "role map containers" do
  def context_class(**options)
    Class.new do
      extend Surrounded::Context

      role_mapper_class(**options) if options.any?

      initialize :user, :other_user

      role :user do
        def greet
          "Hello, #{other_user.name}"
        end
      end

      trigger(:greeting) { user.greet }
    end
  end

  def context_with(**options)
    context_class(**options).new(user: User.new("Jim"), other_user: User.new("Amy"))
  end

  def container_of(context)
    context.send(:role_map).container
  end

  it "is a Triad unless another is given" do
    expect(container_of(context_with)).must_be_instance_of Triad
  end

  it "may be chosen by a context after others use the default" do
    context_with
    context = context_with(base: HashContainer)

    expect(container_of(context)).must_be_instance_of HashContainer
    expect(context.greeting).must_equal "Hello, Amy"
  end

  it "does not change the container of other contexts" do
    context_with(base: HashContainer)

    expect(container_of(context_with(base: SpecialTriad))).must_be_instance_of SpecialTriad
    expect(container_of(context_with)).must_be_instance_of Triad
  end

  it "keeps the container when the context is given new players" do
    context = context_with(base: HashContainer)
    context.rebind(user: User.new("Amy"), other_user: User.new("Jim"))

    expect(container_of(context)).must_be_instance_of HashContainer
    expect(context.greeting).must_equal "Hello, Jim"
  end

  it "may be used with another role map" do
    context_with
    context = context_with(mapper: SpecialRoleMap)

    expect(context.send(:role_map)).must_be_kind_of SpecialRoleMap
    expect(context.greeting).must_equal "Hello, Amy"
  end

  it "may be chosen by each context object" do
    hash_role_map = Surrounded::Context::RoleMap.from_base(HashContainer)
    special_role_map = Surrounded::Context::RoleMap.from_base(SpecialTriad)
    choosing_class = context_class
    choosing_class.class_eval do
      define_method(:role_map) do
        @container ||= ((initializer_arguments[:user].name == "Jim") ? hash_role_map : special_role_map).new
      end
      private :role_map
    end

    jim = choosing_class.new(user: User.new("Jim"), other_user: User.new("Amy"))
    amy = choosing_class.new(user: User.new("Amy"), other_user: User.new("Jim"))

    expect(container_of(jim)).must_be_instance_of HashContainer
    expect(jim.greeting).must_equal "Hello, Amy"
    expect(container_of(amy)).must_be_instance_of SpecialTriad
    expect(amy.greeting).must_equal "Hello, Jim"

    jim.rebind(user: User.new("Amy"), other_user: User.new("Jim"))

    expect(container_of(jim)).must_be_instance_of SpecialTriad
    expect(jim.greeting).must_equal "Hello, Jim"
  end

  it "does not build the default role map when a context object has its own" do
    hash_role_map = Surrounded::Context::RoleMap.from_base(HashContainer)
    own_class = context_class
    own_class.class_eval do
      define_method(:role_map) { @container ||= hash_role_map.new }
      define_method(:role_mapper_class) { raise "built the default role map" }
      private :role_map, :role_mapper_class
    end

    context = own_class.new(user: User.new("Jim"), other_user: User.new("Amy"))

    expect(context.greeting).must_equal "Hello, Amy"
  end

  it "is named in the role map class" do
    role_map = context_with(base: HashContainer).send(:role_map)

    expect(role_map.class.name).must_equal "Surrounded::Context::RoleMap::Container(HashContainer)"
    expect(role_map.inspect).must_match(/RoleMap::Container\(HashContainer\)/)
  end
end
