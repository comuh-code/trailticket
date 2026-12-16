# frozen_string_literal: true

RSpec.describe 'Text limits' do # rubocop:disable RSpec/DescribeClass
  let(:ticket) { create(:ticket) }
  let(:answer) do
    ticket.messages.create!(body: 'Done', author: ticket.author, closing: true)
  end

  before { allow(Trailticket.config).to receive(:max_body_length).and_return(20) }

  it 'limits the text of tickets and messages' do
    records = [build(:ticket, body: 'x' * 21),
               ticket.messages.new(body: 'x' * 21, author: ticket.author)]

    expect(records.map(&:valid?)).to eq([false, false])
    expect(records.map { |record| record.errors.of_kind?(:body, :too_long) }).to all(be(true))
  end

  it 'still saves a ticket that was already longer' do
    ticket.update_columns(body: 'x' * 50) # rubocop:disable Rails/SkipsModelValidations

    expect(ticket.reload.update(title: 'New title')).to be(true)
  end

  it 'explains that the closing answer is too long' do
    ticket.assign_attributes(status: 'closed', closed_by: ticket.author,
                             closing_message: 'x' * 21)

    expect(ticket.save).to be(false)
    expect(ticket.errors.full_messages)
      .to eq(['Closing message is too long (maximum is 20 characters)'])
  end

  it 'limits the rating comment' do
    expect(answer.update(rating: 5, rating_comment: 'x' * 2_001)).to be(false)
    expect(answer.update(rating: 5, rating_comment: 'x' * 2_000)).to be(true)
  end

  it 'refuses a rating comment outside a closing answer' do
    note = ticket.messages.create!(body: 'Note', author: ticket.author)

    expect(note.update(rating_comment: 'x')).to be(false)
  end

  it 'limits the page URL' do
    opened = Trailticket.open_ticket(author: ticket.author, title: 'a', body: 'b',
                                     page_url: "https://a.test/#{'x' * 5_000}")

    expect(opened.page_url.length).to eq(2_048)
  end
end
