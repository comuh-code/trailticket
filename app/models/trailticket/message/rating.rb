# frozen_string_literal: true

module Trailticket::Message::Rating
  extend ActiveSupport::Concern

  SCORES = (1..5)
  TOKEN_PURPOSE = :trailticket_rating
  DEFAULT_EXPIRATION = 30.days

  included do
    validates :rating, inclusion: { in: SCORES }, allow_nil: true
    validate :only_closing_is_rated, if: :rating
    validate :rated_only_once, if: -> { rated? && rating_changing? }

    before_update :keep_first_rating, if: :rating_changing?
    before_save :stamp_rating, if: :will_save_change_to_rating?
  end

  class_methods do
    def from_rating_token(token)
      where(closing: true).find_signed(token, purpose: TOKEN_PURPOSE)
    end
  end

  # Counted from the answer, so asking for the token again never extends it.
  def rating_token
    signed_id(purpose: TOKEN_PURPOSE, expires_at: created_at + rating_expiration)
  end

  def rated?
    rating_in_database.present?
  end

  private

  def rating_expiration
    Trailticket.config.rating_expires_in || DEFAULT_EXPIRATION
  end

  def rating_changing?
    will_save_change_to_rating? || will_save_change_to_rating_comment?
  end

  def rated_only_once
    errors.add(:rating, :already_rated, message: 'was already given and cannot change')
  end

  # Locks the row, so of two scores sent at the same time only the first is kept.
  def keep_first_rating
    return if self.class.lock.where(id: id).pick(:rating).nil?

    rated_only_once
    throw :abort
  end

  def only_closing_is_rated
    errors.add(:rating, :not_closing, message: 'is only for a closing answer') unless closing
  end

  def stamp_rating
    self.rated_at = rating && Time.current
  end
end
