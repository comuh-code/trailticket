# frozen_string_literal: true

RSpec.describe 'Trailticket API security' do
  let(:member) { create(:admin, :member) }
  let(:agent) { create(:admin, :agent) }
  let(:stranger) { create(:admin, :member) }
  let(:ticket) do
    Trailticket.open_ticket(author: member, title: 'Broken', body: 'private text',
                            context: { page: { title: 'Home' } }, metadata: { plan: 'internal' })
  end

  context 'when access_denied renders nothing' do
    before { allow(Trailticket.config).to receive(:access_denied).and_return(-> {}) }

    it 'does not show the ticket' do
      get "/trailticket/tickets/#{ticket.id}", headers: auth(stranger)

      expect(response).to have_http_status(:forbidden)
      expect(response.body).not_to include('private text')
    end

    it 'does not close the ticket' do
      post "/trailticket/tickets/#{ticket.id}/close", headers: auth(stranger)

      expect(response).to have_http_status(:forbidden)
      expect(ticket.reload.status).to eq('open')
    end

    it 'stops who has no access at all' do
      get '/trailticket/tickets', headers: auth(create(:admin, :guest))

      expect(response).to have_http_status(:forbidden)
    end
  end

  it 'keeps the response of an access_denied that renders' do
    handler = -> { render json: { mine: true }, status: :not_found }
    allow(Trailticket.config).to receive(:access_denied).and_return(handler)
    get "/trailticket/tickets/#{ticket.id}", headers: auth(stranger)

    expect([response.status, json]).to eq([404, { 'mine' => true }])
  end

  it 'shows the metadata to managers only' do
    contexts = [member, agent].map do |user|
      get "/trailticket/tickets/#{ticket.id}", headers: auth(user)
      json['context']
    end

    expect(contexts).to eq([{ 'page' => { 'title' => 'Home' } },
                            { 'page' => { 'title' => 'Home' }, 'plan' => 'internal' }])
  end

  it 'answers 400 to malformed objects' do
    statuses = [
      ['/trailticket/tickets', { ticket: 'x' }],
      ['/trailticket/tickets', {}],
      ["/trailticket/tickets/#{ticket.id}/messages", { message: 'x' }],
      ["/trailticket/tickets/#{ticket.id}/messages", {}]
    ].map { |path, params| post(path, params: params, headers: auth(member), as: :json) }

    expect(statuses).to all(eq(400))
  end

  it 'ignores malformed pages' do
    statuses = [{ page: { a: 1 } }, { page: '9' * 30 }, { per: { a: 1 } }].map do |params|
      get '/trailticket/tickets', params: params, headers: auth(member)
    end

    expect(statuses).to all(eq(200))
  end

  it 'removes null bytes from the texts' do
    attrs = { title: "a\u0000b", body: "c\u0000d", context: { page: { title: "e\u0000f" } } }
    post '/trailticket/tickets', params: { ticket: attrs }, headers: auth(member), as: :json

    expect([json['title'], json['body'], json.dig('context', 'page', 'title')])
      .to eq(%w[ab cd ef])
  end
end
