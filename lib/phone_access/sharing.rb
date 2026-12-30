module PhoneAccess
  # Desktop and host share one small record per installation. Only the process
  # that claimed this activation can renew it. A restart cannot resume a visit.
  class Sharing
    REQUEST_SECONDS = 30
    HEARTBEAT_SECONDS = 5
    Status = Data.define(:state, :activation_id, :url)

    def initialize(directory:, origin:, clock: -> { Time.now.to_f })
      FileUtils.mkdir_p(directory, mode: 0o700)
      @path = File.join(directory, "visit.json")
      @origin = origin
      @clock = clock
    end

    def request(session:)
      synchronize do |visit|
        next if visit || !session || !desktop_session?(session.id)

        id = SecureRandom.uuid
        write(id:, session_id: session.id, origin: @origin.url, state: "requested")
        id
      end
    end

    def status
      synchronize do |visit|
        next Status.new(state: "off", activation_id: nil, url: nil) unless visit

        Status.new(state: visit[:state], activation_id: visit[:id],
          url: visit[:state] == "active" ? @origin.url : nil)
      end
    end

    def stop(id, session:)
      synchronize do |visit|
        next false unless matches?(visit, id) && session && desktop_session?(session.id)

        if visit[:state] == "requested"
          File.delete(@path)
        elsif %w[starting active].include?(visit[:state])
          write(visit.merge(state: "stopping"))
        end
        true
      end
    end

    def claim(id)
      synchronize do |visit|
        next false unless matches?(visit, id) && visit[:state] == "requested"

        write(visit.merge(state: "starting"))
        @claimed_id = id
        true
      end
    end

    # The host reports active only after verifying the listener and route.
    def announce(id, state:)
      synchronize do |visit|
        next false unless matches?(visit, id) && id == @claimed_id
        next false unless %w[starting active].include?(visit[:state])
        next false unless %w[active failed].include?(state) || state == visit[:state]

        write(visit.merge(state:))
        true
      end
    end

    def active?(id)
      synchronize { |visit| matches?(visit, id) && id == @claimed_id && visit[:state] == "active" }
    end

    # Host-only, including recovery after a crash. Never clear an unknown
    # route just because an acknowledgement timed out.
    def confirm_removed(id)
      synchronize do |visit|
        next false unless matches?(visit, id)

        File.delete(@path)
        true
      end
    end

    private

      def desktop_session?(id)
        return false unless Caramelo::AccountMode.single? && Caramelo::AuthenticationMode.password?

        owner = User.owner_or_initialize
        owner.password_configured? && owner.sessions.exists?(id:, phone: false)
      end

      def matches?(visit, id)
        !visit.nil? && visit.fetch(:id) == id
      end

      def synchronize
        File.open("#{@path}.lock", File::RDWR | File::CREAT, 0o600) do |lock|
          lock.flock(File::LOCK_EX)
          yield read
        end
      end

      def read
        return unless File.exist?(@path)

        visit = JSON.parse(File.read(@path), symbolize_names: true)
        return visit if visit[:state] == "stale"

        lifetime = visit[:state] == "requested" ? REQUEST_SECONDS : HEARTBEAT_SECONDS
        age = @clock.call - visit.fetch(:at)
        return visit if age >= 0 && age < lifetime && visit[:origin] == @origin.url && desktop_session?(visit[:session_id])

        visit[:state] = "stale"
        write(visit)
        visit
      end

      def write(visit)
        File.atomic_write(@path) { |file| file.write(JSON.generate(visit.merge(at: @clock.call))) }
      end
  end
end
