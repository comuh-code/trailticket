# frozen_string_literal: true

RSpec.describe Trailticket::Message::Rating do
  let(:agent) { create(:admin, :agent) }
  let(:ticket) { create(:ticket) }
  let(:answer) { ticket.messages.create!(author: agent, body: 'Fixed.', closing: true) }

  it 'stores the score, the comment and when it was given' do
    freeze_time do
      answer.update!(rating: 4, rating_comment: 'Quick')

      expect(answer.reload).to have_attributes(rating: 4, rating_comment: 'Quick',
                                               rated_at: Time.current)
    end
  end

  it 'refuses to change the score or the comment once given' do
    answer.update!(rating: 2, rating_comment: 'Slow')

    expect([answer.update(rating: 5), answer.reload.update(rating_comment: 'Fine'),
            answer.reload.update(rating: nil)]).to all(be(false))
    expect(answer.errors).to be_of_kind(:rating, :already_rated)
    expect(answer.reload).to have_attributes(rating: 2, rating_comment: 'Slow')
  end

  it 'keeps the first of two scores sent at the same time' do
    first, second = Array.new(2) { Trailticket::Message.find(answer.id) }

    expect([first.update(rating: 5), second.update(rating: 1)]).to eq([true, false])
    expect(second.errors).to be_of_kind(:rating, :already_rated)
    expect(answer.reload.rating).to eq(5)
  end

  it 'is rated only after the score is saved' do
    answer.rating = 4
    expect(answer).not_to be_rated

    answer.save!
    expect(answer).to be_rated
    expect(answer.update(body: 'Fixed for good.')).to be(true)
  end

  it 'accepts only scores from 1 to 5' do
    results = [nil, 1, 5, 0, 6, 'abc'].map { |score| answer.tap { |a| a.rating = score }.valid? }

    expect(results).to eq([true, true, true, false, false, false])
  end

  it 'refuses to rate a message that is not a closing answer' do
    reply = ticket.messages.create!(author: agent, body: 'Looking.')

    expect(reply.update(rating: 5)).to be(false)
    expect(reply.errors).to be_of_kind(:rating, :not_closing)
  end

  it 'lets a rated ticket be destroyed' do
    answer.update!(rating: 5)

    expect { ticket.reload.destroy! }.to change(Trailticket::Message, :count).by(-1)
  end

  describe '.from_rating_token' do
    it 'finds the answer by its token' do
      expect(Trailticket::Message.from_rating_token(answer.rating_token)).to eq(answer)
    end

    it 'expires 30 days after the answer, even for a token asked later' do
      answer
      late = travel_to(29.days.from_now) { answer.rating_token }

      travel_to(answer.created_at + 30.days - 1.minute) do
        expect(Trailticket::Message.from_rating_token(late)).to eq(answer)
      end
      travel_to(answer.created_at + 30.days + 1.minute) do
        expect(Trailticket::Message.from_rating_token(late)).to be_nil
      end
    end

    it 'uses config.rating_expires_in' do
      allow(Trailticket.config).to receive(:rating_expires_in).and_return(2.days)
      token = answer.rating_token

      travel_to(3.days.from_now) do
        expect(Trailticket::Message.from_rating_token(token)).to be_nil
      end
    end

    it 'is nil for a changed, missing or other purpose token, and for other messages' do
      reply = ticket.messages.create!(author: agent, body: 'Looking.')
      tokens = ["#{answer.rating_token}x", nil, answer.signed_id(purpose: :other),
                reply.rating_token]

      expect(tokens.map { |token| Trailticket::Message.from_rating_token(token) }).to all(be_nil)
    end
  end
end
