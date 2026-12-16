# frozen_string_literal: true

RSpec.describe Trailticket::Ticket::Alerts do
  let(:agent) { create(:admin, :agent) }
  let(:calls) { [] }

  before do
    use_sla
    allow(Trailticket.config).to receive_messages(
      due_soon_notice: { minutes: 60 },
      on_triage_overdue: ->(ticket) { calls << [:triage, ticket.id] },
      on_due_soon: ->(ticket) { calls << [:due, ticket.id] }
    )
  end

  def open_ticket(at)
    travel_to(local(at)) { create(:ticket, urgency: 'medium') }
  end

  def triaged_ticket(opened_at, triaged_at, impact)
    open_ticket(opened_at).tap do |ticket|
      travel_to(local(triaged_at)) { ticket.update!(impact: impact) }
    end
  end

  def run_at(time)
    travel_to(local(time)) { Trailticket::Ticket.run_alerts }
  end

  describe 'on_triage_overdue' do
    it 'runs once, when the ticket completes the target without a priority' do
      ticket = open_ticket('2026-12-07 10:00')

      expect(run_at('2026-12-07 10:29')).to eq(0)
      expect(run_at('2026-12-07 10:30')).to eq(1)
      expect(run_at('2026-12-07 10:31')).to eq(0)
      expect(calls).to eq([[:triage, ticket.id]])
    end

    it 'counts only business time' do
      weekend = open_ticket('2026-12-11 17:50')
      christmas = open_ticket('2026-12-24 17:45')

      run_at('2026-12-14 09:19')
      expect(calls).to be_empty
      run_at('2026-12-14 09:20')
      expect(calls).to eq([[:triage, weekend.id]])
      run_at('2026-12-28 09:14')
      expect(calls.size).to eq(1)
      run_at('2026-12-28 09:15')
      expect(calls.last).to eq([:triage, christmas.id])
    end

    it 'skips tickets that were triaged or closed' do
      triaged_ticket('2026-12-07 10:00', '2026-12-07 10:10', 'low')
      closed = open_ticket('2026-12-07 10:00')
      travel_to(local('2026-12-07 10:05')) { closed.close!(by: agent) }

      run_at('2026-12-07 11:00')

      expect(calls).to be_empty
    end

    it 'skips tickets opened before triage was turned on' do
      allow(Trailticket.config).to receive_messages(triage: false, priority_matrix: nil)
      open_ticket('2026-12-07 10:00')
      use_priority_matrix

      run_at('2026-12-07 12:00')

      expect(calls).to be_empty
    end
  end

  describe 'on_due_soon' do
    it 'runs once, from the notice until the deadline' do
      ticket = triaged_ticket('2026-12-07 09:50', '2026-12-07 10:00', 'high')

      run_at('2026-12-07 11:59')
      expect(calls).to be_empty
      2.times { run_at('2026-12-07 12:00') }
      expect(calls).to eq([[:due, ticket.id]])
    end

    it 'counts the notice in business time, on Friday for a Monday deadline' do
      ticket = triaged_ticket('2026-12-11 09:00', '2026-12-11 09:30', 'medium')

      run_at('2026-12-11 17:29')
      expect(calls).to be_empty
      run_at('2026-12-11 17:30')
      expect(calls).to eq([[:due, ticket.id]])
    end

    it 'skips deadlines that have passed and closed tickets' do
      triaged_ticket('2026-12-07 09:50', '2026-12-07 10:00', 'high')
      run_at('2026-12-07 13:00')

      closed = triaged_ticket('2026-12-08 09:50', '2026-12-08 10:00', 'high')
      travel_to(local('2026-12-08 11:00')) { closed.close!(by: agent) }
      run_at('2026-12-08 12:30')

      expect(calls).to be_empty
    end

    it 'does not run again when the deadline changes' do
      ticket = triaged_ticket('2026-12-07 09:50', '2026-12-07 10:00', 'high')
      run_at('2026-12-07 12:00')
      travel_to(local('2026-12-07 12:10')) { ticket.update!(impact: 'low') }

      expect(ticket.due_at).to eq(local('2026-12-09 10:00'))
      run_at('2026-12-09 09:30')

      expect(calls.size).to eq(1)
    end
  end

  it 'records each alert in the history, without an actor' do
    ticket = open_ticket('2026-12-07 10:00')
    run_at('2026-12-07 10:30')
    travel_to(local('2026-12-07 10:40')) { ticket.update!(impact: 'high') }
    run_at('2026-12-07 12:45')

    alerts = ticket.events.where(action: %w[triage_overdue due_soon_alerted])
    expect(alerts.map { |event| [event.action, event.actor] })
      .to eq([['triage_overdue', nil], ['due_soon_alerted', nil]])
  end

  it 'keeps running the others when a hook fails, raises at the end and tries again' do
    failing = open_ticket('2026-12-07 10:00')
    other = open_ticket('2026-12-07 10:01')
    broken = true
    allow(Trailticket.config).to receive(:on_triage_overdue).and_return(
      lambda { |ticket|
        raise 'queue is down' if broken && ticket == failing

        calls << ticket.id
      }
    )

    expect { run_at('2026-12-07 11:00') }.to raise_error('queue is down')
    expect(calls).to eq([other.id])
    expect(failing.events).to be_empty

    broken = false
    expect(run_at('2026-12-07 11:01')).to eq(1)
    expect(calls).to eq([other.id, failing.id])
  end

  it 'checks the ticket again under the lock, for runs at the same time' do
    ticket = open_ticket('2026-12-07 10:00')
    stale = Trailticket::Ticket.find(ticket.id)

    travel_to(local('2026-12-07 10:30')) do
      expect([ticket.run_alert('triage_overdue'), stale.run_alert('triage_overdue')])
        .to eq([true, false])
    end
    expect(calls.size).to eq(1)
  end

  it 'records nothing without a hook, so turning it on later still alerts' do
    ticket = open_ticket('2026-12-07 10:00')
    hook = Trailticket.config.on_triage_overdue
    allow(Trailticket.config).to receive(:on_triage_overdue).and_return(nil)
    expect(run_at('2026-12-07 10:30')).to eq(0)

    allow(Trailticket.config).to receive(:on_triage_overdue).and_return(hook)
    expect(run_at('2026-12-07 10:31')).to eq(1)
    expect(calls).to eq([[:triage, ticket.id]])
  end

  it 'runs as a rake task' do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
    open_ticket('2026-12-07 10:00')

    travel_to(local('2026-12-07 10:30')) do
      expect { Rake::Task['trailticket:run_alerts'].execute }
        .to output("Trailticket: 1 alert(s)\n").to_stdout
    end
  end

  describe 'configuration' do
    let(:config) { Trailticket::Configuration.new }
    let(:hook) { ->(_ticket) {} }

    it 'is off and valid by default' do
      expect(config.validate!.due_soon_notice).to be_nil
    end

    it 'refuses on_triage_overdue without a triage target' do
      config.on_triage_overdue = hook
      expect { config.validate! }.to raise_error(ArgumentError, /needs triage = true and triage_t/)
    end

    it 'refuses on_due_soon without the SLA and the notice' do
      config.on_due_soon = hook
      expect { config.validate! }.to raise_error(ArgumentError, /needs sla and due_soon_notice/)
    end

    it 'refuses a malformed notice and accepts string keys' do
      config.due_soon_notice = { minutes: 60, hours: 1 }
      expect { config.validate! }.to raise_error(ArgumentError, /due_soon_notice must be one of/)

      config.due_soon_notice = { 'minutes' => 60 }
      expect(config.validate!.due_soon_notice).to eq(minutes: 60)
    end

    it 'accepts both alerts when everything they need is set' do
      config.triage = true
      config.business_hours = SlaHelpers::WORKWEEK
      config.sla = { 'high' => { minutes: 180 } }
      config.triage_target = { minutes: 30 }
      config.due_soon_notice = { minutes: 60 }
      config.on_triage_overdue = config.on_due_soon = hook

      expect { config.validate! }.not_to raise_error
    end
  end
end
