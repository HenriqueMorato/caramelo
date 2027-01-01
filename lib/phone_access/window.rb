module PhoneAccess
  # One foreground host process owns one visit. Never restore a window on boot.
  class Window
    IDLE_SECONDS = 10 * 60

    def initialize(clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }, wall_clock: -> { Time.now.to_f })
      @clock = clock
      @wall_clock = wall_clock
      @lock = Mutex.new
      @changed = ConditionVariable.new
      @sessions = Set.new
      @last_activity = @clock.call
      @last_wall_activity = @wall_clock.call
    end

    # Only the successful phone sign-in path may authorize a session.
    def authorize(session_id)
      raise ArgumentError, "A persisted session is required" unless session_id

      while_active do
        @sessions.add(session_id)
        true
      end
    end

    def authorized?(session_id)
      while_active { @sessions.include?(session_id) }
    end

    def active?
      while_active { true }
    end

    def revoke(session_id)
      @lock.synchronize { @sessions.delete(session_id) }
      nil
    end

    def activity(session_id)
      while_active do |now, wall_now|
        next false unless @sessions.include?(session_id)

        @last_activity = now
        @last_wall_activity = wall_now
        true
      end
    end

    def stop
      @lock.synchronize { close }
    end

    # The listener owner waits independently of requests and checks the desktop
    # grant outside the lock so a stalled check cannot block a manual stop.
    def wait
      while active?
        break if block_given? && !yield

        while_active do |_, _, remaining|
          @changed.wait(@lock, [ remaining, 1 ].min)
        end
      end
    ensure
      stop
    end

    private

      def while_active
        @lock.synchronize do
          return false if @stopped

          # Wall time catches suspend. Monotonic time bounds a clock rollback.
          now = @clock.call
          wall_now = @wall_clock.call
          elapsed = [ now - @last_activity, wall_now - @last_wall_activity ].max
          if elapsed >= IDLE_SECONDS
            close
            return false
          end

          yield now, wall_now, IDLE_SECONDS - elapsed
        end
      end

      def close
        @stopped = true
        @sessions.clear
        @changed.broadcast
      end
  end
end
