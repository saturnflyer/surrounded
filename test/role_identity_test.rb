require "test_helper"

# Refuses value-equality so resolution must use object identity.
class IdentityResistant
  include Surrounded

  def initialize(name)
    @name = name
  end
  attr_reader :name

  def ==(other) = false
  def eql?(other) = false
  def hash = object_id
end

EqualPlayer = Struct.new(:name) do
  include Surrounded
end

class SpeakerContext
  extend Surrounded::Context

  initialize :speaker, :listener

  interface :speaker do
    def greet
      listener.name
    end
  end

  trigger :speak do
    speaker.greet
  end
end

describe "role identity independent of equality" do
  it "resolves a sibling role by object identity, not ==" do
    a = IdentityResistant.new("A")
    b = IdentityResistant.new("B")
    expect(SpeakerContext.new(speaker: a, listener: b).speak).must_equal "B"
  end
end

describe "role players which are equal to each other" do
  let(:speaker) { EqualPlayer.new("Same") }
  let(:listener) { EqualPlayer.new("Same") }
  let(:context) { SpeakerContext.new(speaker: speaker, listener: listener) }

  it "are each a role player" do
    expect(speaker).must_equal listener
    expect(context.role_player?(speaker)).must_equal true
    expect(context.role_player?(listener)).must_equal true
  end

  it "does not make an equal object outside the context a role player" do
    expect(context.role_player?(EqualPlayer.new("Same"))).must_equal false
  end

  it "stop being role players when the context is given new players" do
    context.rebind(speaker: EqualPlayer.new("New"), listener: EqualPlayer.new("New"))

    expect(context.role_player?(speaker)).must_equal false
    expect(context.role_player?(listener)).must_equal false
  end
end

describe Surrounded::Context::RoleMap do
  let(:role_map) { Surrounded::Context::RoleMap.from_base.new }

  it "presents the last object assigned to a role" do
    role_map.update(:speaker, "Speaker", "first")
    role_map.update(:speaker, "Speaker", "second")

    expect(role_map.assigned_player(:speaker)).must_equal "second"
    expect(role_map.role_player?("first")).must_equal false
  end

  it "has roles which are assigned to nil" do
    role_map.update(:speaker, "Speaker", nil)

    expect(role_map.role?(:speaker)).must_equal true
    expect(role_map.assigned_player(:speaker)).must_be_nil
  end

  it "raises an error for the player of an unknown role" do
    expect(role_map.role?(:unknown)).must_equal false
    expect { role_map.assigned_player(:unknown) }.must_raise Triad::ItemNotPresent
  end
end
