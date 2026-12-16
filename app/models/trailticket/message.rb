# frozen_string_literal: true

class Trailticket::Message < Trailticket::ApplicationRecord
  include Trailticket::LimitedBody
  include Rating

  belongs_to :ticket, touch: true, inverse_of: :messages
  belongs_to :author, polymorphic: true

  validate :closing_is_public

  scope :public_only, -> { where(internal: false) }

  after_create_commit :notify_created

  private

  def closing_is_public
    errors.add(:internal, 'must be false for a closing answer') if closing && internal
  end

  def notify_created
    Trailticket.config.on_message_created&.call(self)
  end
end
