require "test_helper"

class PhoneAccess::WindowTest < ActiveSupport::TestCase
  setup do
    @now = 0
    @wall = 0
    @window = PhoneAccess::Window.new(clock: -> { @now }, wall_clock: -> { @wall })
  end

  test "a visit expires without a sign-in or a final browser request" do
    @now = 599
    assert @window.active?
    @now = 600
    @window.wait
    refute @window.active?
    refute @window.authorize(1)
  end

  test "activity at 9:59 moves expiry to 19:59 and the exact boundary is final" do
    assert @window.authorize(1)
    @now = 599
    assert @window.activity(1)
    @now = 600
    assert @window.authorized?(1)
    @now = 1198
    assert @window.authorized?(1)
    @now = 1199
    refute @window.activity(1)
    refute @window.authorized?(1)
  end

  test "only explicit activity by a currently authorized session extends the window" do
    assert_raises(ArgumentError) { @window.authorize(nil) }
    @window.authorize(1)
    @window.authorize(2)
    @window.revoke(1)
    @now = 590
    refute @window.activity(nil)
    refute @window.activity(1)
    refute @window.activity(3)
    assert @window.authorized?(2)
    @now = 600
    refute @window.authorized?(2)
  end

  test "renewals allow an active visit to last more than twenty minutes" do
    @window.authorize(1)
    3.times do
      @wall += 500
      @now += 500
      assert @window.activity(1)
    end
    assert @window.active?
  end

  test "sleep expires the window even if the monotonic clock was suspended" do
    @window.authorize(1)
    @wall = 601
    refute @window.activity(1)
    @wall = 0
    refute @window.active?
  end

  test "moving the wall clock backwards cannot extend a visit" do
    @wall = -3600
    @now = 600
    refute @window.active?
  end

  test "a stop racing with activity cannot reopen the visit" do
    @window.authorize(1)
    @now = 599
    start = Queue.new
    renewal = Thread.new { start.pop; @window.activity(1) }
    stop = Thread.new { start.pop; @window.stop }
    start.close
    [ renewal, stop ].each(&:value)

    refute @window.authorized?(1)
    refute @window.activity(1)
  end

  test "the host checks permission without blocking a concurrent stop" do
    @window.authorize(1)
    checking = Queue.new
    resume = Queue.new
    waiter = Thread.new { @window.wait { checking << true; resume.pop } }
    Timeout.timeout(2) do
      checking.pop
      @window.stop
      resume << true
      waiter.value
    end
    refute @window.activity(1)
  ensure
    resume.close
    waiter.join
  end

  test "withdrawn permission and failed status checks shut down the window" do
    @window.wait { false }
    refute @window.active?
    other = PhoneAccess::Window.new
    assert_raises(IOError) { other.wait { raise IOError } }
    refute other.active?
  end

  test "manual stop wakes a sleeping host and a new activation rejects old sessions" do
    @window.authorize(1)
    waiter = Thread.new { @window.wait }
    Timeout.timeout(2) { Thread.pass until waiter.status == "sleep" }
    @window.stop
    assert waiter.join(0.5)
    refute @window.active?
    refute @window.authorize(2)
    refute PhoneAccess::Window.new.activity(1)
  ensure
    @window.stop
    waiter.join
  end

  test "a timed wakeup checks the clock again without any phone traffic" do
    @now = 599.99
    checks = 0
    Timeout.timeout(2) do
      @window.wait do
        checks += 1
        @now = 600 if checks == 2
        true
      end
    end
    assert_equal 2, checks
    refute @window.active?
  end
end
