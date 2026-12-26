require "test_helper"

describe Surrounded::Context, "role behavior names" do
  let(:user) { User.new("Jim") }
  let(:members) { [User.new("Amy"), User.new("Guille")] }

  it "are found for roles which are mapped without a declared initializer" do
    context_class = Class.new do
      extend Surrounded::Context

      def initialize(user)
        map_roles(project_lead: user)
      end

      role :project_lead do
        def greet = "Hello from #{name}"
      end

      private_attr_reader :project_lead

      trigger(:greeting) { project_lead.greet }
    end

    expect(context_class.new(user).greeting).must_equal "Hello from Jim"
  end

  it "are not changed by a singularize_name method which changes its argument" do
    context_class = Class.new do
      extend Surrounded::Context

      initialize :members

      role(:members) { def names = map(&:name) }
      role(:member) { def greet = "Hello from #{name}" }

      trigger(:names) { members.names }
      trigger(:greeting) { member_1.greet }

      private

      def member_1 = role_map.current_player(:member_1)

      def singularize_name(name)
        # Symbol#to_s is frozen in Ruby 4.1, and + copies only a frozen string.
        (+name.to_s).tap { |string| string.sub!(/s\z/, "") }
      end
    end

    2.times do
      # Extended objects keep their role methods, so use a new collection.
      context = context_class.new(members: members.dup)

      expect(context.names).must_equal ["Amy", "Guille"]
      expect(context.greeting).must_equal "Hello from Amy"
    end
  end

  it "are only made singular for collections" do
    context_class = Class.new do
      extend Surrounded::Context

      initialize :user, :members

      attr_reader :singularized

      private

      def singularize_name(name)
        (@singularized ||= []) << name.to_s
        super
      end
    end

    expect(context_class.new(user: user, members: members).singularized).must_equal ["members", "Members"]
  end
end
