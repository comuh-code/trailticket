# frozen_string_literal: true

module Trailticket::LimitedBody
  extend ActiveSupport::Concern

  included do
    validates :body, presence: true
    validates :body, length: { maximum: ->(_record) { Trailticket.config.max_body_length } },
                     if: :will_save_change_to_body?
    normalizes :body, with: Trailticket::STRIP_NULL_BYTES
  end
end
