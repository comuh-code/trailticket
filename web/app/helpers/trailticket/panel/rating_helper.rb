# frozen_string_literal: true

module Trailticket::Panel::RatingHelper
  def rating_label(rating)
    tt('rating.score', score: t("trailticket.ratings.#{rating}", default: rating.to_s),
                       max: Trailticket::Message::SCORES.max)
  end

  def last_closing_message(messages)
    messages.reverse_each.find(&:closing)
  end
end
