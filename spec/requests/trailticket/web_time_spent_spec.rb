# frozen_string_literal: true

RSpec.describe 'Trailticket web interface: time spent' do
  let(:agent) { create(:admin, :agent, name: 'Sergio') }
  let!(:ticket) { travel_to(local('2026-12-07 09:00')) { create(:ticket) } }

  def page
    response.parsed_body
  end

  def visit_ticket
    get "/chamados/tickets/#{ticket.id}", headers: auth(agent)
  end

  def adjust(hours: '', minutes: '', as: agent)
    patch "/chamados/tickets/#{ticket.id}/time",
          params: { hours: hours, minutes: minutes }, headers: auth(as)
  end

  def text(hook)
    page.at_css("[data-tt-#{hook}]").text.squish
  end

  describe 'without config.time_tracking_statuses' do
    it 'hides the panel and refuses adjustments' do
      visit_ticket
      expect(page.at_css('[data-tt-time]')).to be_nil

      adjust(hours: '3')
      expect(response).to have_http_status(:not_found)
      expect(ticket.reload.adjusted_minutes).to be_nil
    end
  end

  describe 'with config.time_tracking_statuses' do
    before { use_time_tracking }

    it 'shows the automatic time, without needing the SLA' do
      travel_to(local('2026-12-07 10:00')) { ticket.update!(status: 'in_progress') }
      travel_to(local('2026-12-07 12:30')) { ticket.update!(status: 'closed') }

      visit_ticket

      expect([text('time-spent'), text('time-adjustment')]).to eq(['2h30', 'No adjustment'])
      expect(text('time')).to include('Business time in: In progress.')
    end

    it 'saves the adjustment next to the automatic time, with who and when' do
      travel_to(local('2026-12-10 14:42')) { adjust(hours: '3') }
      expect(response).to redirect_to("/chamados/tickets/#{ticket.id}")

      visit_ticket

      expect([text('time-spent'), text('time-adjustment')])
        .to eq(['0 min', '3h00 set by Sergio · 2026-12-10 14:42'])
      expect(page.css('[data-tt-time] input[type="number"]').pluck('value')).to eq(%w[3 0])
      expect(page.at_css('[data-tt-entry="time_adjusted"]').text.squish)
        .to include('Sergio changed the time spent from — to 3h00')
    end

    it 'accepts minutes alone and replaces the previous adjustment' do
      adjust(hours: '3')
      adjust(minutes: '08')

      expect(ticket.reload.adjusted_minutes).to eq(8)
    end

    it 'refuses invalid times, keeping what was typed and the previous adjustment' do
      ticket.update!(adjusted_minutes: 30)

      [['', ''], %w[0 0], %w[1 60], %w[-1 30], %w[1000 0], %w[abc 10]].each do |hours, minutes|
        adjust(hours: hours, minutes: minutes)

        expect(response).to have_http_status(:unprocessable_content)
        expect(text('error')).to include('Enter a time greater than zero')
        expect(page.css('[data-tt-time] input[type="number"]').pluck('value'))
          .to eq([hours, minutes])
        expect(text('time-adjustment')).to start_with('30 min')
      end
      expect(ticket.reload.adjusted_minutes).to eq(30)
    end

    it 'denies whoever cannot use the panel' do
      adjust(hours: '3', as: create(:admin, :member))

      expect(response).to have_http_status(:forbidden)
      expect(ticket.reload.adjusted_minutes).to be_nil
    end
  end
end
