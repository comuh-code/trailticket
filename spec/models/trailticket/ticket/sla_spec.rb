# frozen_string_literal: true

RSpec.describe Trailticket::Ticket::Sla do
  let(:member) { create(:admin, :member) }
  let(:agent) { create(:admin, :agent) }

  def open_at(text, urgency: 'medium')
    travel_to(local(text)) { create(:ticket, author: member, urgency: urgency) }
  end

  def triage_at(ticket, text, impact)
    travel_to(local(text)) { Trailticket.with_actor(agent) { ticket.update!(impact: impact) } }
    ticket.reload
  end

  describe 'without config.sla' do
    it 'never sets a deadline' do
      use_priority_matrix
      ticket = triage_at(open_at('2026-12-07 09:48'), '2026-12-07 10:00', 'medium')

      expect(ticket).to have_attributes(priority: 'normal', due_at: nil)
      expect(ticket.overdue?).to be(false)
      expect(ticket.triage_business_seconds).to be_nil
    end
  end

  describe 'with config.sla' do
    before { use_sla }

    it 'stores the deadline when the ticket is triaged, per priority' do
      normal = triage_at(open_at('2026-12-07 09:48'), '2026-12-07 10:00', 'medium')
      high = triage_at(open_at('2026-12-07 16:00'), '2026-12-07 16:30', 'high')
      low = triage_at(open_at('2026-12-10 11:00'), '2026-12-10 11:15', 'low')

      expect(normal.due_at).to eq(local('2026-12-08 10:00'))
      expect(high.due_at).to eq(local('2026-12-08 10:30'))
      expect(low.due_at).to eq(local('2026-12-14 11:15'))
    end

    it 'skips holidays' do
      ticket = triage_at(open_at('2026-12-24 14:00'), '2026-12-24 15:00', 'medium')

      expect(ticket.due_at).to eq(local('2026-12-28 15:00'))
    end

    it 'recomputes from the original triage when the priority changes' do
      ticket = triage_at(open_at('2026-12-07 09:48'), '2026-12-07 10:00', 'medium')

      ticket = triage_at(ticket, '2026-12-07 15:00', 'high')

      expect(ticket).to have_attributes(priority: 'high', triaged_at: local('2026-12-07 10:00'),
                                        due_at: local('2026-12-07 13:00'))
    end

    it 'leaves the deadline alone on other changes' do
      ticket = triage_at(open_at('2026-12-07 09:48'), '2026-12-07 10:00', 'medium')

      travel_to(local('2026-12-09 10:00')) do
        ticket.update!(status: 'in_progress', assignee: agent)
      end

      expect(ticket.reload.due_at).to eq(local('2026-12-08 10:00'))
    end

    it 'gives no deadline to a priority without SLA, and clears it when the priority moves there' do
      use_sla(sla: { 'high' => { minutes: 180 } })
      ticket = triage_at(open_at('2026-12-07 09:00'), '2026-12-07 10:00', 'medium')
      expect(ticket.due_at).to be_nil

      ticket = triage_at(ticket, '2026-12-07 10:05', 'high')
      expect(ticket.due_at).to eq(local('2026-12-07 13:00'))

      ticket = triage_at(ticket, '2026-12-07 10:10', 'low')
      expect(ticket).to have_attributes(priority: 'low', due_at: nil)
    end

    it 'measures the business time until triage against the target' do
      quick = triage_at(open_at('2026-12-07 09:48'), '2026-12-07 10:00', 'medium')
      slow = triage_at(open_at('2026-12-04 17:50'), '2026-12-07 09:30', 'medium')

      expect([quick.triage_business_seconds, quick.triage_on_target?]).to eq([12 * 60, true])
      expect([slow.triage_business_seconds, slow.triage_on_target?]).to eq([40 * 60, false])
    end

    it 'passes the ticket to a holidays callable that takes it' do
      seen = []
      allow(Trailticket.config).to receive(:holidays).and_return(lambda { |date, ticket|
        seen << ticket
        date == Date.new(2026, 12, 8)
      })

      ticket = triage_at(open_at('2026-12-07 09:48'), '2026-12-07 10:00', 'medium')

      expect(ticket.due_at).to eq(local('2026-12-09 10:00'))
      expect(seen.uniq).to eq([ticket])
    end

    describe 'overdue and due soon' do
      let!(:ticket) { triage_at(open_at('2026-12-07 09:00'), '2026-12-07 10:00', 'high') }

      it 'is due soon in the last quarter of the window and overdue after the deadline' do
        expect(ticket.due_soon?(local('2026-12-07 12:00'))).to be(false)
        expect(ticket.due_soon?(local('2026-12-07 12:15'))).to be(true)
        expect(ticket.overdue?(local('2026-12-07 13:00'))).to be(false)
        expect(ticket.overdue?(local('2026-12-07 13:01'))).to be(true)
        expect(ticket.due_soon?(local('2026-12-07 13:01'))).to be(false)
      end

      it 'stops being overdue once the ticket is in a final status' do
        travel_to(local('2026-12-07 14:00')) { ticket.close!(by: agent) }

        expect(ticket.overdue?(local('2026-12-08 10:00'))).to be(false)
        expect(ticket.due_met?).to be(false)
      end

      it 'finds overdue tickets and sorts by deadline, tickets without one last' do
        later = triage_at(open_at('2026-12-07 09:00'), '2026-12-07 10:00', 'medium')
        untriaged = open_at('2026-12-07 09:00')
        closed = triage_at(open_at('2026-12-07 09:00'), '2026-12-07 09:30', 'high')
        closed.close!(by: agent)

        expect(Trailticket::Ticket.overdue(local('2026-12-07 15:00'))).to eq([ticket])
        expect(Trailticket::Ticket.by_due.to_a).to eq([closed, ticket, later, untriaged])
      end
    end

    describe '.backfill_due_at' do
      it 'fills tickets triaged before the SLA, only once' do
        allow(Trailticket.config).to receive(:sla).and_return(nil)
        old = triage_at(open_at('2026-12-07 09:00'), '2026-12-07 10:00', 'medium')
        allow(Trailticket.config).to receive(:sla).and_call_original
        use_sla
        untriaged = open_at('2026-12-07 09:00')

        expect(Trailticket::Ticket.backfill_due_at).to eq(1)
        expect(Trailticket::Ticket.backfill_due_at).to eq(0)
        expect(old.reload.due_at).to eq(local('2026-12-08 10:00'))
        expect(untriaged.reload.due_at).to be_nil
      end

      it 'keeps updated_at and runs as a rake task' do
        allow(Trailticket.config).to receive(:sla).and_return(nil)
        old = triage_at(open_at('2026-12-07 09:00'), '2026-12-07 10:00', 'medium')
        use_sla
        Rails.application.load_tasks if Rake::Task.tasks.empty?

        expect { Rake::Task['trailticket:backfill_due_at'].execute }
          .to output(/due_at filled on 1 ticket/).to_stdout
        expect(old.reload).to have_attributes(due_at: local('2026-12-08 10:00'),
                                              updated_at: local('2026-12-07 10:00'))
      end
    end
  end

  describe 'config validation' do
    let(:config) do
      Trailticket::Configuration.new.tap do |config|
        config.triage = true
        config.priorities = %w[high normal low]
        config.business_hours = SlaHelpers::WORKWEEK
        config.sla = SlaHelpers::COMUH_SLA
        config.triage_target = { 'minutes' => 30 }
      end
    end

    it 'accepts the SLA setup and is off by default' do
      expect(config.validate!).to be(config)
      expect(config.sla['high']).to eq(minutes: 180)
      expect(Trailticket::Configuration.new).to have_attributes(
        business_hours: nil, holidays: nil, sla: nil, triage_target: nil
      )
    end

    it 'needs business_hours and triage' do
      config.business_hours = nil
      expect { config.validate! }.to raise_error(ArgumentError, /need business_hours/)

      config.business_hours = SlaHelpers::WORKWEEK.merge(closes: '25:00')
      expect { config.validate! }.to raise_error(ArgumentError, /closes must be HH:MM/)

      config.business_hours = SlaHelpers::WORKWEEK
      config.triage = false
      expect { config.validate! }.to raise_error(ArgumentError, /sla needs triage = true/)
    end

    it 'rejects unknown priorities and ambiguous spans' do
      config.sla = { 'urgent' => { minutes: 60 } }
      expect { config.validate! }.to raise_error(ArgumentError, /"urgent", which is not one of/)

      config.sla = { 'high' => 180 }
      expect { config.validate! }.to raise_error(ArgumentError, /sla\["high"\] must be one of/)

      config.sla = SlaHelpers::COMUH_SLA
      config.triage_target = { minutes: 30, hours: 1 }
      expect { config.validate! }.to raise_error(ArgumentError, /triage_target must be one of/)
    end

    it 'checks the holidays list at boot' do
      config.holidays = ['2026-02-30']
      expect { config.validate! }.to raise_error(ArgumentError, /YYYY-MM-DD/)
    end
  end
end
