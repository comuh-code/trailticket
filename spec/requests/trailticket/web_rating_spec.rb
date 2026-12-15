# frozen_string_literal: true

RSpec.describe 'Trailticket web interface: ratings' do
  let(:agent) { create(:admin, :agent, name: 'Sergio') }
  let(:ticket) { create(:ticket) }

  def page
    response.parsed_body
  end

  def visit_ticket
    get "/chamados/tickets/#{ticket.id}", headers: auth(agent)
  end

  def close_with(answer, **rating)
    ticket.close!(by: agent, message: answer)
    ticket.messages.reload.last.update!(rating) if rating.any?
  end

  def last_rating
    page.at_css('[data-tt-last-rating]')&.text&.squish
  end

  it 'shows nothing without config.ratings' do
    close_with('Fixed.', rating: 4)

    visit_ticket

    expect(last_rating).to be_nil
    expect(page.at_css('[data-tt-rating]')).to be_nil
  end

  describe 'with config.ratings' do
    before { allow(Trailticket.config).to receive(:ratings).and_return(true) }

    it 'shows nothing before the ticket is closed' do
      visit_ticket

      expect(last_rating).to be_nil
    end

    it 'says the closing answer was not rated yet' do
      close_with('Fixed.')

      visit_ticket

      expect(last_rating).to eq('Not rated')
      expect(page.at_css('[data-tt-rating]')).to be_nil
    end

    it 'shows the score and the escaped comment' do
      close_with('Fixed.', rating: 4, rating_comment: '<b>Quick</b>')

      visit_ticket

      expect(last_rating).to eq('4 of 5')
      expect(page.at_css('[data-tt-rating]').text.squish)
        .to match(%r{Rating: 4 of 5 .* <b>Quick</b>})
    end

    it 'keeps the old scores in the history when the ticket is closed again' do
      close_with('First.', rating: 1)
      ticket.reopen!
      close_with('Second.')

      visit_ticket

      expect(last_rating).to eq('Not rated')
      expect(page.css('[data-tt-rating] .tt-badge').map(&:text)).to eq(['Rating: 1 of 5'])
    end

    it 'uses the labels of the app' do
      I18n.backend.store_translations(:en, trailticket: { ratings: { '5': 'Great' } })
      close_with('Fixed.', rating: 5)

      visit_ticket

      expect(last_rating).to eq('Great of 5')
    ensure
      I18n.reload!
    end
  end
end
