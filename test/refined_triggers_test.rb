require "test_helper"

if Proc.method_defined?(:refined)
  # Role players know nothing about Surrounded.
  class RefinedAccount
    attr_reader :name
    attr_accessor :balance

    def initialize(name, balance)
      @name = name
      @balance = balance
    end

    def describe = "account #{name}"
  end

  class RefinedTransfer
    extend Surrounded::Context

    refined_triggers

    FEE = 1

    protect_triggers

    initialize :source, :destination

    role :source do
      def send_money(amount)
        withdraw(amount + FEE)
        destination.receive(amount)
      end

      def label = "from"

      def describe = "source #{super}"

      def countdown(n) = n.zero? ? [describe] : [n, *countdown(n - 1)]

      def name(depth = 2) = depth.zero? ? super() : name(depth - 1)

      private def withdraw(amount)
        self.balance -= amount
      end
    end

    role :destination do
      def receive(amount)
        self.balance += amount
        source.label
      end

      def label = "to"
    end

    trigger(:transfer) { |amount| source.send_money(amount) }
    trigger(:labels) { [source.label, destination.label] }
    trigger(:labels_after_nesting) { labels + [source.label] }
    trigger(:describe) { [source.describe, destination.describe] }
    trigger(:countdown) { source.countdown(3) }
    trigger(:own_name) { source.name }
    trigger(:wrong_role) { destination.send_money(1) }
    trigger(:symbol_procs) { [source, destination].map(&:label) }
    trigger(:asks) { [source.respond_to?(:send_money), source.public_send(:label), source.method(:label).call] }
    trigger(:in_thread) { Thread.new { source.label }.value }
    trigger(:stranger) { |other| other.label }
    trigger(:boom) { raise "boom" }
    trigger(:early) { return :never }
    trigger(:with_other) { |other| [other.labels, source.label] }

    disallow(:transfer) { |*| source.balance < 10 && source.label == "from" }

    trigger(:answers) { |other| [destination, other].map { |object| object.respond_to?(:send_money) } }
    trigger(:hand_off) { |jobs, results|
      jobs << -> { source.label }
      results.pop
    }

    def plain_helper = source.label
    trigger(:uses_plain_helper) { plain_helper }

    refined_triggers do
      def move(amount, times: 1)
        return :nothing if amount.zero?
        times.times { source.send_money(amount) }
        block_given? ? yield(source.label) : helper
      end

      private

      def helper = destination.label
    end

    forward_trigger :source, :label, :source_label
  end

  class RefinedTeam
    extend Surrounded::Context

    refined_triggers

    initialize :members

    role(:member) { def third = member_3.name }
    trigger(:third) { members.first.third }
  end

  describe Surrounded::Context, ".refined_triggers" do
    let(:a) { RefinedAccount.new("a", 100) }
    let(:b) { RefinedAccount.new("b", 0) }
    let(:transfer) { RefinedTransfer.new(source: a, destination: b) }

    it "runs role methods which use other roles, constants, and private methods" do
      expect(transfer.transfer(10)).must_equal "from"
      expect([a.balance, b.balance]).must_equal [89, 10]
    end

    it "gives players of the same class different roles" do
      expect(transfer.labels).must_equal %w[from to]
      expect { transfer.wrong_role }.must_raise NoMethodError
    end

    it "does not give role methods to objects outside the context" do
      expect { transfer.stranger(RefinedAccount.new("c", 0)) }.must_raise NoMethodError
    end

    it "adds no role methods to the players and accepts frozen players" do
      a.freeze
      b.freeze
      expect(transfer.labels).must_equal %w[from to]
      expect(a.instance_variables).must_equal %i[@name @balance]
      expect(a.singleton_class.ancestors - RefinedAccount.ancestors).must_equal [a.singleton_class]
      expect(a.respond_to?(:label)).must_equal false
    end

    it "reaches the player's own method with super" do
      expect(transfer.describe).must_equal ["source account a", "account b"]
    end

    it "lets a role method call itself, even when it uses super" do
      expect(transfer.countdown).must_equal [3, 2, 1, "source account a"]
      expect(transfer.own_name).must_equal "a"
    end

    it "honors send, method, respond_to?, and symbol procs" do
      expect(transfer.symbol_procs).must_equal %w[from to]
      expect(transfer.asks).must_equal [true, "from", "from"]
    end

    it "keeps roles through nested triggers, threads, and errors" do
      expect(transfer.labels_after_nesting).must_equal %w[from to from]
      expect(transfer.in_thread).must_equal "from"
      expect { transfer.boom }.must_raise RuntimeError
    end

    it "guards triggers with role methods" do
      a.balance = 5
      expect(transfer.allow?(:transfer)).must_equal false
      expect { transfer.transfer(1) }.must_raise RefinedTransfer::AccessError
    end

    it "forwards triggers to role methods" do
      expect(transfer.source_label).must_equal "from"
    end

    it "defines real methods with a block" do
      expect(transfer.move(0)).must_equal :nothing
      expect(transfer.move(1, times: 2)).must_equal "to"
      expect(transfer.move(1) { |label| label.upcase }).must_equal "FROM"
      expect { transfer.move }.must_raise ArgumentError
      expect { transfer.helper }.must_raise NoMethodError
      expect(transfer.triggers).must_include :move
      expect(transfer.triggers).wont_include :helper
    end

    it "lets the same objects play opposite roles in a nested context" do
      reversed = RefinedTransfer.new(source: b, destination: a)
      expect(transfer.with_other(reversed)).must_equal [%w[from to], "from"]
    end

    it "answers respond_to? for the role and not the class" do
      expect(transfer.answers(a)).must_equal [false, true]
      expect(transfer.answers(RefinedAccount.new("c", 0))).must_equal [false, false]
    end

    it "reaches a thread started before the trigger" do
      jobs = Queue.new
      results = Queue.new
      worker = Thread.new { results << jobs.pop.call }
      expect(transfer.hand_off(jobs, results)).must_equal "from"
      worker.join
    end

    it "uses the new players after rebinding" do
      expect(transfer.describe).must_equal ["source account a", "account b"]
      transfer.rebind(source: b, destination: a)
      expect(transfer.describe).must_equal ["source account b", "account a"]
    end

    it "lets one object play two roles, where the last role wins" do
      both = RefinedTransfer.new(source: a, destination: a)
      expect(both.labels).must_equal %w[to to]
      expect(both.transfer(1)).must_equal "to"
    end

    it "accepts players without a singleton class in roles without methods" do
      context = Class.new {
        extend Surrounded::Context

        refined_triggers
        initialize :one, :limit
        role(:one) { def over? = balance > limit }
        trigger(:run) { one.over? }
      }
      expect(context.new(one: a, limit: 5).run).must_equal true
    end

    it "finds every role in collections of different sizes" do
      team = ->(*names) { RefinedTeam.new(members: names.map { |name| RefinedAccount.new(name, 0) }) }
      expect { team.call("x").third }.must_raise NameError
      expect(team.call("x", "y", "z").third).must_equal "z"
    end

    it "works with protect_triggers used first" do
      context = Class.new {
        extend Surrounded::Context

        protect_triggers
        refined_triggers
        initialize :one
        role(:one) { def closed? = true }
        trigger(:run) { one.closed? }
        disallow(:run) { one.closed? }
      }
      expect(context.new(one: a).allow?(:run)).must_equal false
    end

    it "works with shortcut and east oriented triggers" do
      context = Class.new {
        extend Surrounded::Context

        refined_triggers
        shortcut_triggers
        east_oriented_triggers
        initialize :one
        role(:one) { def spend = self.balance -= 1 }
        trigger(:run) { one.spend }
        refined_triggers { def walk = one.spend }
      }
      expect(context.run(one: a)).must_be_instance_of context
      expect(context.walk(one: a)).must_be_instance_of context
      expect(a.balance).must_equal 98
    end

    it "may be used once, with a block, after the roles" do
      context = Class.new {
        extend Surrounded::Context

        initialize :one
        role(:one) { def spend = self.balance -= 1 }
        refined_triggers { def run = one.spend }
        trigger(:again) { one.spend }
      }
      a.freeze
      expect { context.new(one: a).run }.must_raise FrozenError
      expect(context.new(one: b).run).must_equal(-1)
      expect(context.new(one: b).again).must_equal(-2)
      expect(b.singleton_class.ancestors - RefinedAccount.ancestors).must_equal [b.singleton_class]
    end

    it "accepts a role without a block" do
      context = Class.new {
        extend Surrounded::Context

        refined_triggers
        initialize :one
        role(:one)
        trigger(:run) { one.name }
      }
      expect(context.new(one: a.freeze).run).must_equal "a"
    end

    it "refuses to start after a trigger or disallow block" do
      [
        -> { trigger(:run) { one } },
        -> {
          protect_triggers
          disallow(:run) { true }
        }
      ].each do |earlier|
        context = Class.new {
          extend Surrounded::Context

          initialize :one
        }
        context.class_exec(&earlier)
        expect { context.send(:refined_triggers) }.must_raise ArgumentError
      end
    end

    it "keeps its own methods private" do
      expect { transfer.refined_role(:source) }.must_raise NoMethodError
      expect { RefinedTransfer.refined_triggers }.must_raise NoMethodError
    end

    describe "limits" do
      it "leaves singleton_methods listing role methods named like the player's own" do
        transfer.labels
        expect(a.singleton_methods.sort).must_equal %i[describe name]
        expect(a.describe).must_equal "account a"
      end

      it "can't marshal a player with role methods" do
        transfer.labels
        expect { Marshal.dump(a) }.must_raise TypeError
      end

      it "can't add role methods to an object without a singleton class" do
        context = Class.new {
          extend Surrounded::Context

          refined_triggers
          initialize :one, :limit
          role(:one) { def more = self + limit }
          trigger(:run) { one.more }
        }
        expect { context.new(one: 1, limit: 2).run }.must_raise TypeError
      end

      it "does not refine ordinary methods called by a trigger" do
        expect { transfer.uses_plain_helper }.must_raise NoMethodError
      end

      it "can't return from a trigger block" do
        expect { transfer.early }.must_raise LocalJumpError
      end

      it "refuses an existing method or a block parameter" do
        expect { RefinedTransfer.trigger(:plain_helper) }.must_raise ArgumentError
        expect { RefinedTransfer.trigger(:x) { |&blk| blk } }.must_raise ArgumentError
      end
    end
  end
else
  describe Surrounded::Context, ".refined_triggers" do
    it "says which Ruby it needs" do
      error = expect {
        Class.new {
          extend Surrounded::Context

          refined_triggers
        }
      }.must_raise NotImplementedError
      expect(error.message).must_match(/Ruby 4\.1/)
    end
  end
end
