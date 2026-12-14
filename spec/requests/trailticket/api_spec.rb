# frozen_string_literal: true

RSpec.describe 'Trailticket API' do
  let(:member) { create(:admin, :member, name: 'Olivia') }
  let(:agent) { create(:admin, :agent, name: 'Sergio') }
  let(:guest) { create(:admin, :guest, name: 'Vera') }

  describe 'GET /trailticket/me' do
    it 'reports permissions for an author' do
      get '/trailticket/me', headers: auth(member)

      expect(json['permissions']).to eq('open' => true, 'manage' => false)
      expect(json['assignees']).to be_nil
    end

    it 'reports permissions and assignees for agent' do
      get '/trailticket/me', headers: auth(agent)

      expect(json.dig('permissions', 'manage')).to be(true)
      expect(json['assignees'].pluck('name')).to eq(['Sergio'])
    end

    it 'reports the priorities and categories that are offered' do
      get '/trailticket/me', headers: auth(member)
      expect(json).to include('priorities' => %w[low normal high urgent], 'categories' => nil)

      allow(Trailticket.config).to receive_messages(priorities: %w[normal high],
                                                    categories: %w[incident request])
      get '/trailticket/me', headers: auth(member)
      expect(json).to include('priorities' => %w[normal high],
                              'categories' => %w[incident request])
    end
  end

  describe 'POST /trailticket/tickets' do
    it 'opens a ticket with context and screenshot' do
      post '/trailticket/tickets', as: :json, headers: auth(member), params: {
        ticket: {
          title: 'Checkout fails', body: 'Button does nothing', priority: 'high',
          context: {
            page: { url: 'https://app.test/checkout', title: 'Checkout' },
            trail: [{ type: 'click', label: 'button #buy' }],
            fields: [{ name: 'card_number', value: '4111' }, { name: 'plan', value: 'pro' }]
          },
          screenshot: png_data_url
        }
      }

      expect(response).to have_http_status(:created)
      expect(json['page_url']).to eq('https://app.test/checkout')
      expect(json['priority']).to eq('high')
      expect(json.dig('context', 'fields', 0, 'value')).to eq('[FILTERED]')
      expect(json.dig('context', 'fields', 1, 'value')).to eq('pro')
      expect(json['screenshot_url']).to eq("/trailticket/tickets/#{json['id']}/screenshot")

      get json['screenshot_url'], headers: auth(member)
      expect(response).to have_http_status(:success)
      expect(response.media_type).to eq('image/png')
    end

    it 'returns errors for an invalid ticket' do
      post '/trailticket/tickets', as: :json, headers: auth(member),
                                   params: { ticket: { title: '' } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(json.dig('errors', 'title')).to be_present
    end

    it 'opens a ticket with the urgency the user gave' do
      post '/trailticket/tickets', as: :json, headers: auth(member),
                                   params: { ticket: { title: 'Bug', body: 'x', urgency: 'low' } }

      expect(response).to have_http_status(:created)
      expect(json).to include('urgency' => 'low', 'priority' => 'normal')
    end

    it 'opens a ticket with a category when categories are on' do
      allow(Trailticket.config).to receive(:categories).and_return(%w[incident service_request])

      ticket = { title: 'Bug', body: 'x', category: 'incident' }
      post '/trailticket/tickets', as: :json, headers: auth(member), params: { ticket: ticket }
      expect(response).to have_http_status(:created)
      expect(json['category']).to eq('incident')

      ticket[:category] = 'other'
      post '/trailticket/tickets', as: :json, headers: auth(member), params: { ticket: ticket }
      expect(response).to have_http_status(:unprocessable_content)
      expect(json.dig('errors', 'category')).to be_present
    end

    it 'ignores the category while categories are off' do
      ticket = { title: 'Bug', body: 'x', category: 'incident' }
      post '/trailticket/tickets', as: :json, headers: auth(member), params: { ticket: ticket }

      expect(response).to have_http_status(:created)
      expect(json['category']).to be_nil
    end
  end

  describe 'GET /trailticket/tickets' do
    it 'forbids a guest' do
      get '/trailticket/tickets', headers: auth(guest)

      expect(response).to have_http_status(:forbidden)
      expect(json['error']).to eq('forbidden')
    end

    it 'lists only own tickets and hides others and their screenshots' do
      mine = create(:ticket, author: member)
      other = Trailticket.open_ticket(author: create(:admin, :member), title: 'X', body: 'Y',
                                      screenshot: png_data_url)

      get '/trailticket/tickets', headers: auth(member)
      expect(json['tickets'].pluck('id')).to eq([mine.id])
      expect(json.dig('meta', 'total')).to eq(1)

      get "/trailticket/tickets/#{other.id}", headers: auth(member)
      expect(response).to have_http_status(:forbidden)
      get "/trailticket/tickets/#{other.id}/screenshot", headers: auth(member)
      expect(response).to have_http_status(:forbidden)
    end

    it 'filters by status and paginates' do
      create_list(:ticket, 3, author: member)
      create(:ticket, author: member).close!(by: agent)

      get '/trailticket/tickets', headers: auth(agent)
      expect(json.dig('meta', 'total')).to eq(3)

      get '/trailticket/tickets?status=all&per=2&page=2', headers: auth(agent)
      expect(json.dig('meta', 'total')).to eq(4)
      expect(json['tickets'].size).to eq(2)

      get '/trailticket/tickets?status=closed', headers: auth(agent)
      expect(json.dig('meta', 'total')).to eq(1)
    end

    it 'filters by category only when categories are on' do
      allow(Trailticket.config).to receive(:categories).and_return(%w[incident request])
      create(:ticket, author: member, category: 'incident')
      create(:ticket, author: member, category: 'request')

      get '/trailticket/tickets?category=incident', headers: auth(agent)
      expect(json['tickets'].pluck('category')).to eq(%w[incident])
      expect(json.dig('meta', 'category')).to eq('incident')

      get '/trailticket/tickets?category=other', headers: auth(agent)
      expect(json.dig('meta', 'total')).to eq(2)

      allow(Trailticket.config).to receive(:categories).and_return(nil)
      get '/trailticket/tickets?category=incident', headers: auth(agent)
      expect(json.dig('meta', 'total')).to eq(2)
    end
  end

  describe 'managing a ticket' do
    let(:ticket) { create(:ticket, author: member) }
    let(:ticket_path) { "/trailticket/tickets/#{ticket.id}" }

    it 'ignores the impact without the matrix' do
      patch ticket_path, as: :json, headers: auth(agent), params: { ticket: { impact: 'high' } }

      expect(response).to have_http_status(:ok)
      expect(ticket.reload.impact).to be_nil
    end

    it 'does not let the author close or update' do
      post "#{ticket_path}/close", headers: auth(member)
      expect(response).to have_http_status(:forbidden)

      patch ticket_path, as: :json, headers: auth(member), params: { ticket: { status: 'closed' } }
      expect(response).to have_http_status(:forbidden)
      expect(ticket.reload).to be_status_open
    end

    it 'lets agent reply, write internal notes, assign and close' do
      post "#{ticket_path}/messages", as: :json, headers: auth(agent),
                                      params: { message: { body: 'Looking' } }
      expect(response).to have_http_status(:created)

      post "#{ticket_path}/messages", as: :json, headers: auth(agent),
                                      params: { message: { body: 'Secret', internal: true } }
      expect(json['internal']).to be(true)

      patch ticket_path, as: :json, headers: auth(agent),
                         params: { ticket: { status: 'in_progress', assignee_id: agent.id } }
      expect(response).to have_http_status(:success)
      expect(json.dig('assignee', 'name')).to eq('Sergio')

      get ticket_path, headers: auth(member)
      expect(json['messages'].pluck('body')).to eq(['Looking'])

      post "#{ticket_path}/close", headers: auth(agent)
      expect(json['status']).to eq('closed')
      expect(json.dig('closed_by', 'name')).to eq('Sergio')
    end

    it 'does not let authors post internal notes' do
      post "#{ticket_path}/messages", as: :json, headers: auth(member),
                                      params: { message: { body: 'Hi', internal: true } }
      expect(json['internal']).to be(false)
    end

    it 'does not assign someone outside the assignee list' do
      patch ticket_path, as: :json, headers: auth(agent),
                         params: { ticket: { assignee_id: guest.id } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(ticket.reload.assignee).to be_nil
    end

    context 'when a closing answer is required' do
      before { allow(Trailticket.config).to receive(:require_closing_message).and_return(true) }

      it 'refuses to close without it' do
        post "#{ticket_path}/close", headers: auth(agent)
        expect(response).to have_http_status(:unprocessable_content)
        expect(json.dig('errors', 'closing_message')).to be_present

        patch ticket_path, as: :json, headers: auth(agent), params: { ticket: { status: 'closed' } }
        expect(response).to have_http_status(:unprocessable_content)
        expect(ticket.reload).to be_status_open
      end

      it 'closes with it, from close and from update' do
        post "#{ticket_path}/close", as: :json, headers: auth(agent), params: { message: 'Fixed' }
        expect(response).to have_http_status(:ok)
        expect(json['status']).to eq('closed')
        expect(json['messages'].map { |m| m.slice('body', 'closing', 'internal') })
          .to eq([{ 'body' => 'Fixed', 'closing' => true, 'internal' => false }])

        post "#{ticket_path}/reopen", headers: auth(agent)
        patch ticket_path, as: :json, headers: auth(agent),
                           params: { ticket: { status: 'closed', closing_message: 'Again' } }
        expect(response).to have_http_status(:ok)
        expect(json['messages'].pluck('body')).to eq(%w[Fixed Again])
      end
    end

    context 'with triage by matrix' do
      let(:ticket) do
        Trailticket.open_ticket(author: member, title: 'Bug', body: 'x', urgency: 'high')
      end

      before { use_priority_matrix }

      it 'refuses a priority set by hand' do
        patch ticket_path, as: :json, headers: auth(agent), params: { ticket: { priority: 'low' } }

        expect(response).to have_http_status(:unprocessable_content)
        expect(json.dig('errors', 'priority')).to be_present
        expect(ticket.reload.priority).to be_nil
      end

      it 'triages by the impact and moves the ticket on' do
        patch ticket_path, as: :json, headers: auth(agent), params: { ticket: { impact: 'high' } }

        expect(response).to have_http_status(:ok)
        expect(json).to include('impact' => 'high', 'priority' => 'high')
        expect(json['triaged_by']).to eq('id' => agent.id, 'name' => 'Sergio')

        patch ticket_path, as: :json, headers: auth(agent),
                           params: { ticket: { status: 'in_progress' } }
        expect(response).to have_http_status(:ok)
      end

      it 'shows the impact and who triaged, and when' do
        Trailticket.with_actor(agent) { ticket.update!(impact: 'low') }

        get ticket_path, headers: auth(agent)

        expect(json).to include('impact' => 'low', 'urgency' => 'high', 'priority' => 'normal')
        expect(json['triaged_by']).to eq('id' => agent.id, 'name' => 'Sergio')
        expect(json['triaged_at']).to eq(ticket.reload.triaged_at.iso8601)
      end

      it 'returns the SLA deadline' do
        get ticket_path, headers: auth(agent)
        expect(json['due_at']).to be_nil

        use_sla
        travel_to(local('2026-12-07 10:00')) { ticket.update!(impact: 'low') }
        get ticket_path, headers: auth(agent)

        expect(json).to include('priority' => 'normal',
                                'due_at' => local('2026-12-08 10:00').utc.iso8601)
      end
    end
  end
end
