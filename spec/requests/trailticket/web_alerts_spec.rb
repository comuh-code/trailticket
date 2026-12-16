# frozen_string_literal: true

RSpec.describe 'Trailticket web interface: alerts in the history' do
  let(:agent) { create(:admin, :agent) }
  let(:ticket) { create(:ticket) }

  def entry(action)
    get "/chamados/tickets/#{ticket.id}", headers: auth(agent)
    response.parsed_body.at_css("[data-tt-entry=\"#{action}\"] .tt-timeline-text").text.squish
  end

  before do
    %w[triage_overdue due_soon_alerted].each { |action| ticket.events.create!(action: action) }
  end

  it 'shows each alert' do
    expect([entry('triage_overdue'), entry('due_soon_alerted')])
      .to eq(['Alert: triage over the target', 'Alert: deadline coming up'])
  end

  it 'shows them in Portuguese' do
    I18n.with_locale(:'pt-BR') do
      expect([entry('triage_overdue'), entry('due_soon_alerted')])
        .to eq(['Alerta: triagem acima da meta', 'Alerta: prazo perto de vencer'])
    end
  end
end
