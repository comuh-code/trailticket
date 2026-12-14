# frozen_string_literal: true

RSpec.describe 'Trailticket web interface: SLA' do
  let(:agent) { create(:admin, :agent, name: 'Sergio') }
  let(:member) { create(:admin, :member, name: 'Olivia') }

  def page
    response.parsed_body
  end

  def open_at(text, title: 'Login broken')
    travel_to(local(text)) { create(:ticket, author: member, title: title, urgency: 'medium') }
  end

  def triage_at(ticket, text, impact)
    travel_to(local(text)) { Trailticket.with_actor(agent) { ticket.update!(impact: impact) } }
    ticket.reload
  end

  def visit(path, at:, params: {})
    travel_to(local(at)) { get path, params: params, headers: auth(agent) }
  end

  def sla_rows(ticket, at: '2026-12-07 11:00')
    visit "/chamados/tickets/#{ticket.id}", at: at
    page.css('[data-tt-sla] dt').map { |label| [label.text, label.next_element.text.squish] }
  end

  describe 'without config.sla' do
    it 'shows no deadline anywhere' do
      ticket = create(:ticket, author: member)

      get "/chamados/tickets/#{ticket.id}", headers: auth(agent)
      expect(page.at_css('[data-tt-sla]')).to be_nil

      get '/chamados/list', headers: auth(agent)
      expect(page.css('th').map(&:text)).not_to include('Deadline')
      expect(page.at_css('select[name="due"]')).to be_nil
    end
  end

  describe 'with config.sla' do
    before { use_sla }

    describe 'ticket page' do
      it 'shows the deadline and the time to triage within the target' do
        ticket = triage_at(open_at('2026-12-07 09:48'), '2026-12-07 10:00', 'medium')

        expect(sla_rows(ticket)).to eq([['Deadline', '2026-12-08 10:00'],
                                        ['Time to triage', '12 min · within the 30 min target']])
      end

      it 'marks a slow triage and an overdue ticket' do
        ticket = triage_at(open_at('2026-12-04 17:00'), '2026-12-07 10:10', 'high')

        expect(sla_rows(ticket, at: '2026-12-07 13:30')).to eq(
          [['Deadline', '2026-12-07 13:10 Overdue'],
           ['Time to triage', '2h10 · over the 30 min target']]
        )
        expect(page.at_css('.tt-ticket-head [data-tt-due="overdue"]')).to be_present
      end

      it 'says whether a closed ticket met its deadline' do
        ticket = triage_at(open_at('2026-12-07 09:00'), '2026-12-07 10:00', 'medium')
        travel_to(local('2026-12-07 16:00')) { ticket.close!(by: agent) }

        expect(sla_rows(ticket, at: '2026-12-09 10:00').first)
          .to eq(['Deadline', '2026-12-08 10:00 Met'])
      end

      it 'explains why there is no deadline' do
        untriaged = open_at('2026-12-07 09:00')
        closed = open_at('2026-12-07 09:00')
        closed.close!(by: agent)
        allow(Trailticket.config).to receive_messages(triage: false, priority_matrix: nil)
        before_triage = create(:ticket, author: member)
        use_sla(sla: { 'high' => { minutes: 180 } })
        no_sla = triage_at(open_at('2026-12-07 09:00'), '2026-12-07 10:00', 'low')

        expect(sla_rows(untriaged)).to eq([['Deadline', 'Starts counting at triage']])
        expect(sla_rows(closed)).to eq([['Deadline', 'Closed without triage']])
        expect(sla_rows(before_triage)).to eq([['Deadline', 'Ticket from before triage']])
        expect(sla_rows(no_sla).first).to eq(['Deadline', 'No deadline for this priority'])
      end

      it 'tells apart a ticket triaged before the SLA' do
        allow(Trailticket.config).to receive(:sla).and_return(nil)
        ticket = triage_at(open_at('2026-12-07 09:00'), '2026-12-07 10:00', 'medium')
        use_sla

        expect(sla_rows(ticket).first).to eq(['Deadline', 'Triaged before the SLA'])
      end
    end

    describe 'board' do
      it 'flags overdue and soon-due cards' do
        overdue = triage_at(open_at('2026-12-07 09:00', title: 'Late'), '2026-12-07 09:00', 'high')
        soon = triage_at(open_at('2026-12-07 09:00', title: 'Soon'), '2026-12-07 09:45', 'high')
        calm = triage_at(open_at('2026-12-07 09:00', title: 'Calm'), '2026-12-07 10:00', 'medium')

        visit '/chamados', at: '2026-12-07 12:10'

        badges = [overdue, soon, calm].map do |ticket|
          page.at_css(%([data-tt-card][data-id="#{ticket.id}"] [data-tt-due]))&.text&.squish
        end
        expect(badges).to eq(['Overdue', 'Due soon', nil])
      end
    end

    describe 'list' do
      before do
        triage_at(open_at('2026-12-07 09:00', title: 'Late'), '2026-12-07 09:00', 'high')
        triage_at(open_at('2026-12-07 09:00', title: 'Tomorrow'), '2026-12-07 10:00', 'medium')
        open_at('2026-12-07 09:00', title: 'Untriaged')
      end

      def titles
        page.css('[data-tt-row] [data-tt-title]').map(&:text)
      end

      it 'shows the deadline column' do
        visit '/chamados/list', at: '2026-12-07 12:10'

        cells = page.css('[data-tt-row]').to_h do |row|
          [row.at_css('[data-tt-title]').text, row.at_css('td[data-tt-due-at]').text.squish]
        end
        expect(cells).to eq('Late' => '2026-12-07 12:00 Overdue', 'Tomorrow' => '2026-12-08 10:00',
                            'Untriaged' => '—')
        expect(page.css('th').map(&:text)).to include('Deadline')
      end

      it 'filters overdue tickets and sorts by deadline' do
        visit '/chamados/list', at: '2026-12-07 12:10', params: { due: 'overdue' }
        expect(titles).to eq(['Late'])
        expect(page.at_css('select[name="due"] option[selected]')['value']).to eq('overdue')

        visit '/chamados/list', at: '2026-12-07 12:10', params: { sort: 'due' }
        expect(titles).to eq(%w[Late Tomorrow Untriaged])
      end

      it 'keeps the filters in the pagination links' do
        stub_const('Trailticket::Panel::TicketsController::PER_PAGE', 1)

        visit '/chamados/list', at: '2026-12-07 12:10', params: { sort: 'due' }

        expect(page.at_css('a[rel="next"]')['href']).to eq('/chamados/list?page=2&sort=due')
      end

      it 'ignores unknown values' do
        visit '/chamados/list', at: '2026-12-07 12:10', params: { due: 'later', sort: 'title' }

        expect(titles.size).to eq(3)
      end
    end

    it 'shows the deadline badges on the design system page' do
      allow(Trailticket.config).to receive(:web_design_system).and_return(true)

      get '/chamados/design-system', headers: auth(agent)

      expect(page.css('.tt-due-overdue').first.text.squish).to eq('Overdue')
    end
  end
end
