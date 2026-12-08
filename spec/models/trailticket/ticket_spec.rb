# frozen_string_literal: true

RSpec.describe Trailticket::Ticket do
  let(:member) { create(:admin, :member) }

  describe 'defaults' do
    subject(:ticket) { create(:ticket, author: member) }

    it { is_expected.to be_status_open }
    it { is_expected.to be_priority_normal }
    it { expect(ticket.context).to eq({}) }
  end

  describe 'validations' do
    subject(:ticket) { described_class.new(author: member, status: 'nope') }

    it 'requires title and body and a known status' do
      expect(ticket).not_to be_valid
      expect(ticket.errors).to include(:title, :body, :status)
    end
  end

  describe 'config.statuses' do
    it 'needs an initial and a final status' do
      config = Trailticket::Configuration.new

      expect { config.statuses = %w[only] }.to raise_error(ArgumentError, /at least two/)
      config.statuses = %i[new done]
      expect(config.statuses).to eq(%w[new done])
    end
  end

  describe 'initial and final statuses' do
    let(:agent) { create(:admin, :agent) }

    before do
      allow(Trailticket.config).to receive_messages(
        statuses: %w[triage open resolved cancelled],
        initial_status: 'open',
        final_statuses: %w[resolved cancelled]
      )
    end

    it 'starts new tickets in initial_status' do
      expect(create(:ticket, author: member).status).to eq('open')
    end

    it 'treats every final status as closed and keeps closed_at between finals' do
      ticket = create(:ticket, author: member)
      ticket.close!(by: agent)
      expect(ticket.status).to eq('resolved')
      closed_at = ticket.closed_at

      ticket.update!(status: 'cancelled')
      expect(ticket.reload).to have_attributes(closed_at: closed_at, closed_by: agent)
      expect(described_class.active).to be_empty

      ticket.reopen!
      expect(ticket).to have_attributes(status: 'open', closed_at: nil, closed_by: nil)
    end
  end

  describe 'triage' do
    let(:agent) { create(:admin, :agent) }

    before { allow(Trailticket.config).to receive(:triage).and_return(true) }

    it 'opens tickets without a priority, keeping what the user picked as a suggestion' do
      ticket = Trailticket.open_ticket(author: member, title: 'Bug', body: 'x', priority: 'high')

      expect(ticket).to have_attributes(priority: nil, suggested_priority: 'high', status: 'open')
      expect(ticket).to be_needs_triage
    end

    it 'drops an unknown suggestion instead of refusing the ticket' do
      ticket = Trailticket.open_ticket(author: member, title: 'Bug', body: 'x', priority: 'asap')

      expect(ticket).to be_persisted
      expect(ticket.suggested_priority).to be_nil
    end

    it 'only leaves the initial status for a non-final one after it has a priority' do
      ticket = create(:ticket, author: member)

      expect(ticket.update(status: 'in_progress')).to be(false)
      expect(ticket.errors.of_kind?(:priority, :required_for_triage)).to be(true)

      ticket.reload.update!(priority: 'high')
      ticket.update!(status: 'in_progress')
      expect(ticket.reload.status).to eq('in_progress')
    end

    it 'lets an unprioritized ticket go straight to a final status' do
      ticket = create(:ticket, author: member)

      ticket.close!(by: agent)

      expect(ticket.reload.status).to eq('closed')
    end
  end

  describe 'without triage' do
    it 'keeps normal as the default priority and the one the user picked' do
      expect(create(:ticket, author: member).priority).to eq('normal')

      ticket = Trailticket.open_ticket(author: member, title: 'Bug', body: 'x', priority: 'high')
      expect(ticket).to have_attributes(priority: 'high', suggested_priority: nil)
    end
  end

  describe 'config validation' do
    it 'rejects unknown or conflicting initial/final statuses' do
      config = Trailticket::Configuration.new
      expect(config.validate!).to be(config)
      expect([config.initial_status, config.final_statuses]).to eq(['open', ['closed']])

      config.final_statuses = %w[closed done]
      expect { config.validate! }.to raise_error(ArgumentError, /unknown status done/)

      config.final_statuses = %w[open]
      expect { config.validate! }.to raise_error(ArgumentError, /initial_status cannot be final/)
    end

    it 'turns categories off with nil and rejects an empty list' do
      config = Trailticket::Configuration.new
      expect(config.categories).to be_nil

      config.categories = %i[incident service_request incident]
      expect(config.categories).to eq(%w[incident service_request])
      expect(config.validate!).to be(config)

      config.categories = []
      expect { config.validate! }.to raise_error(ArgumentError, /categories cannot be empty/)
    end

    it 'accepts the matrix setup and rejects an inconsistent one' do
      config = Trailticket::Configuration.new
      config.triage = true
      config.priorities = %w[high normal low]
      config.priority_matrix = TriageHelpers::COMUH_MATRIX
      config.default_urgency = 'medium'
      config.time_zone = 'America/Sao_Paulo'
      expect(config.validate!).to be(config)

      config.default_urgency = 'asap'
      expect { config.validate! }.to raise_error(ArgumentError, /default_urgency must be one of/)
      config.default_urgency = nil

      config.time_zone = 'Mars/Olympus'
      expect { config.validate! }.to raise_error(ArgumentError, /unknown time_zone/)
      config.time_zone = -> { 'America/Sao_Paulo' }
      expect(config.validate!).to be(config)

      config.triage = false
      expect { config.validate! }.to raise_error(ArgumentError, /needs triage = true/)
    end

    it 'rejects a matrix with a missing cell or a priority that is not offered' do
      config = Trailticket::Configuration.new
      config.triage = true
      config.priorities = %w[high normal low]

      config.priority_matrix = TriageHelpers::COMUH_MATRIX.merge('low' => { 'high' => 'normal' })
      expect { config.validate! }.to raise_error(ArgumentError, /\["low"\]\["low"\] .* \(got nil\)/)

      matrix = TriageHelpers::COMUH_MATRIX.deep_dup
      matrix['high']['high'] = 'urgent'
      config.priority_matrix = matrix
      expect { config.validate! }.to raise_error(ArgumentError, /got "urgent"/)
    end

    it 'rejects an empty or unknown list of priorities' do
      config = Trailticket::Configuration.new
      expect(config.priorities).to eq(%w[low normal high urgent])

      config.priorities = []
      expect { config.validate! }.to raise_error(ArgumentError, /priorities must be some of/)

      config.priorities = %w[high asap]
      expect { config.validate! }.to raise_error(ArgumentError, /priorities must be some of/)

      config.priorities = %w[high low]
      expect { config.validate! }.to raise_error(ArgumentError, /must include normal/)
      config.triage = true
      expect(config.validate!).to be(config)
    end
  end

  describe 'config.priorities' do
    def offer(*priorities)
      allow(Trailticket.config).to receive(:priorities).and_return(priorities)
    end

    it 'lists the offered priorities in the default order' do
      offer('low', 'high', 'normal')

      expect(described_class.available_priorities).to eq(%w[low normal high])
    end

    it 'refuses a priority that is not offered, but keeps old tickets that have one' do
      old = create(:ticket, author: member, priority: 'urgent')
      offer('low', 'normal', 'high')

      expect(create(:ticket, author: member).update(priority: 'urgent')).to be(false)
      old.close!(by: member)
      expect(old.reload).to have_attributes(status: 'closed', priority: 'urgent')
    end
  end

  describe 'triage by matrix' do
    let(:agent) { create(:admin, :agent) }

    before { use_priority_matrix }

    def triage(ticket, impact, by: agent)
      Trailticket.with_actor(by) { ticket.update!(impact: impact) }
      ticket.reload
    end

    it 'computes the priority with the 9 combinations of the matrix' do
      expected = {
        %w[high high] => 'high', %w[high medium] => 'high', %w[high low] => 'normal',
        %w[medium high] => 'high', %w[medium medium] => 'normal', %w[medium low] => 'low',
        %w[low high] => 'normal', %w[low medium] => 'low', %w[low low] => 'low'
      }

      expected.each do |(impact, urgency), priority|
        ticket = create(:ticket, author: member, urgency: urgency)
        expect(triage(ticket, impact).priority).to eq(priority), "#{impact} x #{urgency}"
      end
    end

    it 'records who triaged and when, only the first time' do
      ticket = create(:ticket, author: member, urgency: 'low')

      triage(ticket, 'medium')
      expect(ticket).to have_attributes(priority: 'low', triaged_by: agent)
      triaged_at = ticket.triaged_at
      expect(triaged_at).to be_present

      triage(ticket, 'high', by: member)
      expect(ticket).to have_attributes(priority: 'normal', triaged_by: agent,
                                        triaged_at: triaged_at)
    end

    it 'uses the default urgency for tickets without one' do
      ticket = create(:ticket, author: member)

      expect(triage(ticket, 'high').priority).to eq('high')
    end

    it 'refuses to triage a ticket without urgency when there is no default' do
      use_priority_matrix(default_urgency: nil)
      ticket = create(:ticket, author: member)

      expect(ticket.update(impact: 'high')).to be(false)
      expect(ticket.errors.of_kind?(:impact, :urgency_required)).to be(true)
      expect(ticket.reload).to have_attributes(priority: nil, impact: nil, triaged_at: nil)
    end

    it 'refuses a priority set by hand' do
      ticket = create(:ticket, author: member, urgency: 'high')

      expect(ticket.update(priority: 'low')).to be(false)
      expect(ticket.errors.of_kind?(:priority, :computed)).to be(true)

      triage(ticket, 'low')
      expect(ticket.update(priority: 'high')).to be(false)
      expect(ticket.reload.priority).to eq('normal')
    end

    it 'records the impact and the computed priority in the history' do
      ticket = create(:ticket, author: member, urgency: 'high')

      triage(ticket, 'medium')

      expect(ticket.events.map { |e| [e.action, e.from, e.to, e.actor] })
        .to eq([['priority_changed', nil, 'high', agent], ['impact_changed', nil, 'medium', agent]])
    end

    it 'leaves old tickets alone: no recomputing, no triage date' do
      allow(Trailticket.config).to receive_messages(triage: false, priority_matrix: nil)
      old = create(:ticket, author: member)
      use_priority_matrix

      old.update!(assignee: agent)
      old.update!(status: 'in_progress')
      old.close!(by: agent)
      old.archive!
      old.reopen!

      expect(old.reload).to have_attributes(priority: 'normal', impact: nil, triaged_at: nil)
    end
  end

  describe 'on_triaged hook' do
    let(:agent) { create(:admin, :agent) }
    let(:calls) { [] }

    after { Trailticket.config.on_triaged = nil }

    it 'runs once, after commit, with who triaged' do
      use_priority_matrix
      Trailticket.config.on_triaged = ->(ticket, actor) { calls << [ticket.priority, actor] }
      ticket = create(:ticket, author: member, urgency: 'high')

      described_class.transaction do
        Trailticket.with_actor(agent) { ticket.update!(impact: 'high') }
        expect(calls).to be_empty
      end
      ticket.update!(impact: 'low')

      expect(calls).to eq([['high', agent]])
    end

    it 'accepts a lambda with only the ticket, and runs for a ticket created with a priority' do
      allow(Trailticket.config).to receive(:triage).and_return(true)
      Trailticket.config.on_triaged = ->(ticket) { calls << ticket.title }

      create(:ticket, author: member, title: 'Born triaged', priority: 'high')

      expect(calls).to eq(['Born triaged'])
    end

    it 'runs only once, even when the priority is cleared and set again' do
      allow(Trailticket.config).to receive(:triage).and_return(true)
      Trailticket.config.on_triaged = ->(ticket) { calls << ticket.priority }
      ticket = create(:ticket, author: member)

      ticket.update!(priority: 'high')
      triaged_at = ticket.reload.triaged_at
      ticket.update!(priority: nil)
      ticket.update!(priority: 'low')

      expect(calls).to eq(['high'])
      expect(ticket.reload.triaged_at).to eq(triaged_at)
    end

    it 'runs when the ticket is saved again in the same transaction, and not after a rollback' do
      use_priority_matrix
      Trailticket.config.on_triaged = ->(ticket, actor) { calls << [ticket.priority, actor] }
      ticket = create(:ticket, author: member, urgency: 'high')
      rolled_back = create(:ticket, author: member, urgency: 'high')

      described_class.transaction do
        rolled_back.update!(impact: 'low')
        raise ActiveRecord::Rollback
      end
      described_class.transaction do
        Trailticket.with_actor(agent) { ticket.update!(impact: 'high') }
        ticket.update!(assignee: agent)
      end

      expect(calls).to eq([['high', agent]])
    end

    it 'runs when the ticket is reloaded and triaged again after a rollback' do
      use_priority_matrix
      Trailticket.config.on_triaged = ->(ticket, actor) { calls << [ticket.priority, actor] }
      ticket = create(:ticket, author: member, urgency: 'high')

      described_class.transaction do
        ticket.update!(impact: 'low')
        raise ActiveRecord::Rollback
      end
      ticket.reload
      expect(ticket.triaged_at).to be_nil

      Trailticket.with_actor(agent) { ticket.update!(impact: 'low') }

      expect(calls).to eq([['normal', agent]])
      expect(ticket.reload.triaged_at).to be_present
    end

    it 'does not run without triage' do
      Trailticket.config.on_triaged = ->(ticket) { calls << ticket.title }

      create(:ticket, author: member, priority: 'high').update!(priority: 'low')

      expect(calls).to be_empty
    end

    it 'does not run for old tickets that already had a priority' do
      old = create(:ticket, author: member)
      use_priority_matrix
      Trailticket.config.on_triaged = ->(ticket) { calls << ticket.title }

      old.update!(assignee: agent)
      old.close!(by: agent)
      old.reopen!

      expect(calls).to be_empty
    end
  end

  describe 'urgency' do
    it 'accepts low, medium, high or none' do
      expect(build(:ticket, author: member, urgency: 'high')).to be_valid
      expect(build(:ticket, author: member)).to be_valid
      expect(build(:ticket, author: member, urgency: 'asap')).not_to be_valid
    end

    it 'is stored by open_ticket without touching the priority' do
      ticket = Trailticket.open_ticket(author: member, title: 'Bug', body: 'x', urgency: 'high')

      expect(ticket.reload).to have_attributes(urgency: 'high', priority: 'normal',
                                               suggested_priority: nil)
    end

    it 'is neither the priority nor the suggestion with triage on' do
      allow(Trailticket.config).to receive(:triage).and_return(true)

      ticket = Trailticket.open_ticket(author: member, title: 'Bug', body: 'x', urgency: 'high')

      expect(ticket.reload).to have_attributes(urgency: 'high', priority: nil,
                                               suggested_priority: nil)
    end
  end

  describe 'categories' do
    it 'refuses any category while they are off' do
      expect(build(:ticket, author: member)).to be_valid
      expect(build(:ticket, author: member, category: 'incident')).not_to be_valid
    end

    context 'when they are on' do
      before do
        allow(Trailticket.config).to receive(:categories).and_return(%w[incident service_request])
      end

      it 'accepts a known category or none, and refuses an unknown one' do
        expect(build(:ticket, author: member, category: 'incident')).to be_valid
        expect(build(:ticket, author: member)).to be_valid

        ticket = build(:ticket, author: member, category: 'other')
        expect(ticket).not_to be_valid
        expect(ticket.errors).to include(:category)
      end

      it 'stores the category given to open_ticket, and a blank one as none' do
        ticket = Trailticket.open_ticket(author: member, title: 'Bug', body: 'x',
                                         category: 'service_request')
        expect(ticket.reload.category).to eq('service_request')

        blank = Trailticket.open_ticket(author: member, title: 'Bug', body: 'x', category: '')
        expect(blank).to be_persisted
        expect(blank.category).to be_nil
      end

      it 'keeps saving tickets whose category was removed or turned off later' do
        ticket = create(:ticket, author: member, category: 'service_request')

        allow(Trailticket.config).to receive(:categories).and_return(%w[incident])
        expect(ticket.update(status: 'in_progress')).to be(true)

        allow(Trailticket.config).to receive(:categories).and_return(nil)
        ticket.close!(by: member)
        expect(ticket.reload).to have_attributes(status: 'closed', category: 'service_request')
        expect(ticket.update(category: 'other')).to be(false)
      end
    end

    it 'ignores the category given to open_ticket while they are off' do
      ticket = Trailticket.open_ticket(author: member, title: 'Bug', body: 'x',
                                       category: 'incident')

      expect(ticket).to be_persisted
      expect(ticket.category).to be_nil
    end
  end

  describe 'archiving' do
    let(:agent) { create(:admin, :agent) }
    let(:ticket) { create(:ticket, author: member) }

    it 'only archives tickets in a final status' do
      expect { ticket.archive! }.to raise_error(ActiveRecord::RecordInvalid, /final status/)

      ticket.close!(by: agent)
      ticket.archive!
      expect(ticket).to be_archived
      expect(described_class.archived).to eq([ticket])
      expect(described_class.unarchived).to be_empty
    end

    it 'records archive and unarchive in the history, and reopening unarchives' do
      Trailticket.with_actor(agent) do
        ticket.close!(by: agent)
        ticket.archive!
        ticket.unarchive!
        ticket.archive!
        ticket.reopen!
      end

      expect(ticket.reload.archived_at).to be_nil
      expect(ticket.events.map(&:action)).to eq(
        %w[status_changed archived unarchived archived status_changed]
      )
    end
  end

  describe 'on_status_changed actor' do
    let(:agent) { create(:admin, :agent) }
    let(:ticket) { create(:ticket, author: member) }

    it 'passes who made the change as a 4th argument' do
      calls = []
      allow(Trailticket.config).to receive(:on_status_changed)
        .and_return(->(_t, from, to, actor) { calls << [from, to, actor] })

      Trailticket.with_actor(agent) { ticket.update!(status: 'waiting') }

      expect(calls).to eq([['open', 'waiting', agent]])
    end

    it 'still accepts hooks with three arguments' do
      calls = []
      allow(Trailticket.config).to receive(:on_status_changed)
        .and_return(->(_t, from, to) { calls << [from, to] })

      ticket.update!(status: 'waiting')

      expect(calls).to eq([%w[open waiting]])
    end
  end

  describe 'history' do
    let(:agent) { create(:admin, :agent, name: 'Sergio') }
    let(:ticket) { create(:ticket, author: member) }

    it 'records status, priority and assignee changes with the current actor' do
      Trailticket.with_actor(agent) do
        ticket.update!(status: 'in_progress', priority: 'high')
        ticket.update!(assignee: agent)
        ticket.close!(by: agent)
      end

      expected = [
        ['status_changed', 'open', 'in_progress', agent],
        ['priority_changed', 'normal', 'high', agent],
        ['assignee_changed', nil, { 'type' => 'Admin', 'id' => agent.id }, agent],
        ['status_changed', 'in_progress', 'closed', agent]
      ]
      expect(ticket.events.map { |e| [e.action, e.from, e.to, e.actor] }).to eq(expected)
    end

    it 'records impact changes' do
      use_priority_matrix
      ticket.update!(urgency: 'high')
      Trailticket.with_actor(agent) do
        ticket.update!(impact: 'low')
        ticket.update!(impact: 'medium')
      end

      impacts = ticket.events.where(action: 'impact_changed').map { |e| [e.from, e.to, e.actor] }
      expect(impacts).to eq([[nil, 'low', agent], ['low', 'medium', agent]])
    end

    it 'records changes without a known actor as nil' do
      ticket.update!(status: 'waiting')

      expect(ticket.events.sole.actor).to be_nil
    end

    it 'records nothing for other changes, replies or touches' do
      ticket.update!(title: 'New title', body: 'New body')
      ticket.messages.create!(author: member, body: 'Hi')
      ticket.touch # rubocop:disable Rails/SkipsModelValidations

      expect(ticket.events).to be_empty
    end

    it 'restores the previous actor after with_actor' do
      Trailticket.with_actor(agent) { nil }

      expect(Trailticket::Current.actor).to be_nil
    end
  end

  describe '#close! and #reopen!' do
    let(:agent) { create(:admin, :agent) }
    let(:ticket) { create(:ticket, author: member) }

    it 'keeps closed_at and closed_by in sync' do
      ticket.close!(by: agent)
      expect(ticket).to be_status_closed
      expect(ticket.closed_at).not_to be_nil
      expect(ticket.closed_by).to eq(agent)

      ticket.reopen!
      expect(ticket).to be_status_open
      expect(ticket.closed_at).to be_nil
      expect(ticket.closed_by).to be_nil
    end
  end

  describe 'closing answer' do
    let(:agent) { create(:admin, :agent) }
    let(:ticket) { create(:ticket, author: member) }

    def closing_messages
      ticket.messages.reload.select(&:closing)
    end

    it 'is optional while require_closing_message is off' do
      ticket.close!(by: agent)
      expect(ticket.reload).to be_status_closed
      expect(ticket.messages).to be_empty

      ticket.reopen!
      ticket.close!(by: agent, message: 'Fixed the import')
      expect(closing_messages.map(&:body)).to eq(['Fixed the import'])
    end

    context 'when it is required' do
      before { allow(Trailticket.config).to receive(:require_closing_message).and_return(true) }

      it 'refuses to close without it' do
        expect { ticket.close!(by: agent) }.to raise_error(ActiveRecord::RecordInvalid)
        expect(ticket.errors.of_kind?(:closing_message, :blank)).to be(true)
        expect(ticket.reload).to be_status_open
        expect(ticket.update(status: 'closed', closing_message: '  ')).to be(false)
      end

      it 'saves it as a public closing message by whoever closed, with the status' do
        ticket.close!(by: agent, message: 'Fixed the import')

        expect(ticket.reload).to be_status_closed
        expect(closing_messages.map { |m| [m.body, m.internal, m.author] })
          .to eq([['Fixed the import', false, agent]])
      end

      it 'does not close the ticket when the message cannot be saved' do
        expect(ticket.update(status: 'closed', closing_message: 'Nobody wrote this')).to be(false)

        expect(ticket.reload).to be_status_open
        expect(Trailticket::Message.count).to eq(0)
      end

      it 'only asks when entering a final status' do
        ticket.update!(status: 'in_progress')

        expect(ticket.reload.status).to eq('in_progress')
      end

      it 'asks for a new answer after reopening, and keeps the old one' do
        ticket.close!(by: agent, message: 'First fix')
        ticket.reopen!

        expect { ticket.close!(by: agent) }.to raise_error(ActiveRecord::RecordInvalid)
        ticket.close!(by: agent, message: 'Second fix')
        expect(closing_messages.map(&:body)).to eq(['First fix', 'Second fix'])
      end

      it 'runs on_message_created after commit, with the ticket already closed' do
        statuses = []
        Trailticket.config.on_message_created = lambda do |message|
          statuses << [message.closing, described_class.find(message.ticket_id).status]
        end
        Trailticket.config.on_status_changed = ->(_ticket, _from, to) { statuses << to }

        ticket.close!(by: agent, message: 'Fixed')

        expect(statuses).to contain_exactly([true, 'closed'], 'closed')
      ensure
        Trailticket.config.on_message_created = nil
        Trailticket.config.on_status_changed = nil
      end
    end

    it 'explains that the answer needs an author, and keeps it to try again' do
      expect(ticket.update(status: 'closed', closing_message: 'Fixed')).to be(false)

      expect(ticket.errors.of_kind?(:closing_message, :no_author)).to be(true)
      expect(ticket.closing_message).to eq('Fixed')
      expect(ticket.reload).to be_status_open
      expect(Trailticket::Message.count).to eq(0)

      Trailticket.with_actor(agent) { ticket.update!(status: 'closed', closing_message: 'Fixed') }
      expect(closing_messages.map { |m| [m.body, m.author] }).to eq([['Fixed', agent]])
    end

    it 'does not post a leftover answer on a later close' do
      ticket.messages.build(body: 'A', closing: true, author: agent)
      ticket.closing_message = 'B'
      ticket.update!(status: 'closed', closed_by: agent)
      ticket.reopen!
      ticket.close!(by: agent)

      expect(closing_messages.map(&:body)).to eq(['A'])
    end

    it 'accepts an authored answer already built, without an actor' do
      ticket.messages.build(body: 'x', closing: true, author: agent)

      expect(ticket.update(status: 'closed', closing_message: 'y')).to be(true)
      expect(closing_messages.map(&:body)).to eq(['x'])
    end

    it 'drops the answer of a failed close, and offers it again on the next close' do
      ticket.title = ''
      closed = ticket.update(status: 'closed', closed_by: agent, closing_message: 'Fixed')
      expect(closed).to be(false)

      ticket.update!(title: 'ok', status: 'in_progress')
      expect(ticket.messages.reload).to be_empty
      expect(ticket.closing_message).to eq('Fixed')

      ticket.close!(by: agent)
      expect(closing_messages.map(&:body)).to eq(['Fixed'])
    end

    it 'never saves an internal closing message' do
      message = ticket.messages.build(body: 'x', author: agent, closing: true, internal: true)

      expect(message).not_to be_valid
      expect(message.errors).to include(:internal)
    end
  end

  describe 'on_status_changed hook' do
    let(:calls) { [] }

    before { Trailticket.config.on_status_changed = ->(_t, from, to) { calls << [from, to] } }
    after { Trailticket.config.on_status_changed = nil }

    it 'is called with the old and new status' do
      create(:ticket, author: member).update!(status: 'in_progress')
      expect(calls).to eq([%w[open in_progress]])
    end

    it 'accepts an object that only responds to call' do
      received = calls
      hook = Object.new
      hook.define_singleton_method(:call) { |_t, from, to, _actor| received << [from, to] }
      Trailticket.config.on_status_changed = hook

      create(:ticket, author: member).update!(status: 'waiting')
      expect(calls).to eq([%w[open waiting]])
    end
  end

  describe 'Trailticket.open_ticket' do
    it 'stores sanitized context, page_url and screenshot' do
      ticket = Trailticket.open_ticket(
        author: member, title: 'Bug', body: 'Broken',
        context: { page: { url: 'https://app.test/x?token=abc&step=2' } },
        screenshot: png_data_url, user_agent: 'Test/1.0'
      )

      expect(ticket).to be_persisted
      expect(ticket.page_url).to eq('https://app.test/x?token=%5BFILTERED%5D&step=2')
      expect(ticket.context.dig('page', 'user_agent')).to eq('Test/1.0')
      expect(ticket).to be_screenshot
    end

    it 'rejects a bad screenshot without saving' do
      ticket = Trailticket.open_ticket(author: member, title: 'Bug', body: 'Broken',
                                       screenshot: data_url('image/png', 'not a png'))

      expect(ticket).not_to be_persisted
      expect(ticket.errors).to include(:screenshot)
    end

    it 'stores metadata in the context with string keys, without sanitizing it' do
      ticket = Trailticket.open_ticket(
        author: member, title: 'Bug', body: 'Broken',
        context: { page: { url: 'https://app.test/x' } },
        metadata: { comuhub: { admin: 1, comunidade: 'Centro', token: 'kept' } }
      )

      expect(ticket).to be_persisted
      expect(ticket.reload.context).to include(
        'page' => { 'url' => 'https://app.test/x' },
        'comuhub' => { 'admin' => 1, 'comunidade' => 'Centro', 'token' => 'kept' }
      )
    end

    it 'raises when metadata uses a reserved context key' do
      %i[page trail fields errors].each do |key|
        expect do
          Trailticket.open_ticket(author: member, title: 'Bug', body: 'Broken',
                                  metadata: { key => {} })
        end.to raise_error(ArgumentError, /#{key}/)
      end
      expect(described_class.count).to eq(0)
    end

    it 'uses the given page_url, cleaned, instead of the context one' do
      ticket = Trailticket.open_ticket(
        author: member, title: 'Bug', body: 'Broken',
        context: { page: { url: 'https://app.test/from-context' } },
        page_url: 'https://app.test/given?password=abc&step=2'
      )

      expect(ticket.page_url).to eq('https://app.test/given?password=%5BFILTERED%5D&step=2')
      expect(ticket.context.dig('page', 'url')).to eq('https://app.test/from-context')
    end

    it 'keeps the previous behavior without page_url and metadata' do
      ticket = Trailticket.open_ticket(
        author: member, title: 'Bug', body: 'Broken',
        context: { page: { url: 'https://app.test/x' }, extra: 'dropped' }
      )

      expect(ticket.page_url).to eq('https://app.test/x')
      expect(ticket.context).to eq('page' => { 'url' => 'https://app.test/x' })
    end
  end
end
