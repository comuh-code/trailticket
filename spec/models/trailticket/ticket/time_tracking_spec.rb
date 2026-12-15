# frozen_string_literal: true

RSpec.describe Trailticket::Ticket::TimeTracking do
  let(:agent) { create(:admin, :agent) }
  let!(:ticket) { travel_to(local('2026-12-07 09:00')) { create(:ticket) } }

  def move(status, at:)
    travel_to(local(at)) { ticket.update!(status: status) }
  end

  describe '#time_spent_seconds' do
    it 'is nil when time tracking is off' do
      expect(ticket.time_spent_seconds).to be_nil
    end

    context 'with config.time_tracking_statuses' do
      before { use_time_tracking }

      it 'is zero before the work starts' do
        expect(ticket.time_spent_seconds(local('2026-12-07 17:00'))).to eq(0)
      end

      it 'counts an open period until the given time' do
        move('in_progress', at: '2026-12-07 10:00')

        expect(ticket.time_spent_seconds(local('2026-12-07 10:45'))).to eq(45.minutes)
      end

      it 'adds up the periods of a ticket that waited and was reopened' do
        move('in_progress', at: '2026-12-07 10:00')
        move('waiting', at: '2026-12-07 11:00')
        move('in_progress', at: '2026-12-07 14:00')
        move('closed', at: '2026-12-07 14:30')
        move('open', at: '2026-12-08 09:00')
        move('in_progress', at: '2026-12-08 10:00')
        move('closed', at: '2026-12-08 10:15')

        expect(ticket.time_spent_seconds(local('2026-12-09 12:00'))).to eq(105.minutes)
      end

      it 'skips nights, weekends and holidays' do
        use_time_tracking(holidays: ['2026-12-14'])
        move('in_progress', at: '2026-12-11 17:00')
        move('closed', at: '2026-12-15 10:00')

        expect(ticket.time_spent_seconds).to eq(2.hours)
      end

      it 'ignores the other events of the history' do
        move('in_progress', at: '2026-12-07 10:00')
        travel_to(local('2026-12-07 10:30')) { ticket.update!(assignee: agent) }
        move('closed', at: '2026-12-07 11:00')

        expect(ticket.time_spent_seconds).to eq(1.hour)
      end

      it 'counts from the opening when the initial status is tracked' do
        use_time_tracking(statuses: %w[open in_progress])
        move('in_progress', at: '2026-12-07 10:00')
        move('closed', at: '2026-12-07 11:00')

        expect(ticket.time_spent_seconds).to eq(2.hours)
      end
    end
  end

  describe '#adjusted_minutes' do
    it 'records each change in the history with its author' do
      Trailticket.with_actor(agent) do
        ticket.update!(adjusted_minutes: 180)
        ticket.update!(adjusted_minutes: 90)
      end

      expect(ticket.events.map { |event| [event.action, event.from, event.to, event.actor] })
        .to eq([['time_adjusted', nil, 180, agent], ['time_adjusted', 180, 90, agent]])
    end

    it 'accepts only positive whole minutes up to 999h59' do
      valid = [nil, 1, 59_999].map { |value| ticket.tap { |t| t.adjusted_minutes = value }.valid? }
      invalid = [0, -5, 1.5, 60_000].map do |value|
        ticket.tap { |t| t.adjusted_minutes = value }.valid?
      end

      expect([valid, invalid]).to eq([[true] * 3, [false] * 4])
    end
  end

  describe 'config validation' do
    let(:config) do
      Trailticket::Configuration.new.tap do |config|
        config.business_hours = SlaHelpers::WORKWEEK
        config.time_tracking_statuses = %i[in_progress]
      end
    end

    it 'works without the SLA and is off by default' do
      expect(config.validate!.time_tracking_statuses).to eq(%w[in_progress])
      expect(Trailticket::Configuration.new.time_tracking_statuses).to be_nil
    end

    it 'needs business_hours' do
      config.business_hours = nil

      expect { config.validate! }
        .to raise_error(ArgumentError, /time_tracking_statuses needs business_hours/)
    end

    it 'rejects unknown, final and empty statuses' do
      [%w[doing], %w[closed], []].each do |statuses|
        config.time_tracking_statuses = statuses
        expect { config.validate! }.to raise_error(ArgumentError, /must be some of open, in_pro/)
      end
    end
  end
end
