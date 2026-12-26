require "test_helper"

class InterfaceRolePlayerContext
  extend Surrounded::Context

  initialize :admin, :task

  interface :admin do
    def task_name
      task.name
    end
  end

  trigger :read_task do
    admin.task_name
  end

  trigger :nested_read do
    [read_task, admin.task_name]
  end

  trigger :fail_after_read do
    admin.task_name
    raise "failed"
  end
end

describe Surrounded::Context, "interface role players" do
  let(:admin) { User.new("Jim") }
  let(:task) { User.new("GTD") }
  let(:context) { InterfaceRolePlayerContext.new(admin: admin, task: task) }

  it "cannot reach other roles after a trigger finishes" do
    expect(context.read_task).must_equal "GTD"

    expect { admin.task }.must_raise NoMethodError
  end

  it "cannot reach other roles after a trigger raises" do
    expect { context.fail_after_read }.must_raise RuntimeError

    expect { admin.task }.must_raise NoMethodError
  end

  it "reach other roles until the outermost trigger finishes" do
    expect(context.nested_read).must_equal ["GTD", "GTD"]

    expect { admin.task }.must_raise NoMethodError
  end

  it "reach other roles each time a trigger runs" do
    expect(3.times.map { context.read_task }).must_equal ["GTD", "GTD", "GTD"]

    expect { admin.task }.must_raise NoMethodError
  end
end

describe Surrounded::Context, "interface method names" do
  let(:context_class) {
    Class.new do
      extend Surrounded::Context

      initialize :account

      interface :account do
        def open? = true

        def close! = "#{name} closed"

        def +(other) = "#{name} and #{other}"

        def [](key) = "#{name} #{key}"

        def nickname=(value)
          instance_variable_set(:@nickname, value)
        end

        def -@ = "negative #{name}"

        def transfer(amount, to:, &block) = block.call(name, amount, to)
      end

      trigger(:predicate) { account.open? }
      trigger(:bang) { account.close! }
      trigger(:operator) { account + "Savings" }
      trigger(:index) { account[:history] }
      trigger(:writer) { account.nickname = "Main" }
      trigger(:unary) { -account }
      trigger(:arguments) { account.transfer(5, to: "Savings") { |*values| values } }
    end
  }
  let(:account) { User.new("Checking") }
  let(:context) { context_class.new(account: account) }

  it "may end with a question mark or an exclamation point" do
    expect(context.predicate).must_equal true
    expect(context.bang).must_equal "Checking closed"
  end

  it "may be operators" do
    expect(context.operator).must_equal "Checking and Savings"
    expect(context.index).must_equal "Checking history"
    expect(context.unary).must_equal "negative Checking"
  end

  it "may be writers which run as the role player" do
    context.writer

    expect(account.instance_variable_get(:@nickname)).must_equal "Main"
  end

  it "receive positional arguments, keywords, and blocks" do
    expect(context.arguments).must_equal ["Checking", 5, "Savings"]
  end
end
