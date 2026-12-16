# frozen_string_literal: true

module Trailticket::Ticket::Closing
  extend ActiveSupport::Concern

  included do
    attr_accessor :closing_message

    before_validation :discard_unsaved_closing_message
    before_validation :build_closing_message, if: :closing?
    validate :closing_message_given, if: :closing?
  end

  private

  def discard_unsaved_closing_message
    message = @built_closing_message
    @built_closing_message = nil
    return unless message&.new_record?

    messages.target.delete(message)
    self.closing_message = message.body if closing_message.blank?
  end

  def build_closing_message
    return if closing_message.blank?
    return self.closing_message = nil if pending_closing_message
    return if closing_author.nil? || closing_message_too_long?

    @built_closing_message = messages.build(body: closing_message, internal: false,
                                            closing: true, author: closing_author)
    self.closing_message = nil
  end

  def closing_message_too_long?
    closing_message.to_s.length > Trailticket.config.max_body_length
  end

  def closing_message_given
    if closing_message_too_long?
      errors.add(:closing_message, :too_long, count: Trailticket.config.max_body_length)
    elsif closing_message.present?
      errors.add(:closing_message, :no_author,
                 message: 'needs an author: close!(by:) or Trailticket::Current.actor')
    elsif Trailticket.config.require_closing_message && pending_closing_message.nil?
      errors.add(:closing_message, :blank, message: "can't be blank when closing the ticket")
    end
  end

  def closing_author
    closed_by || Trailticket::Current.actor
  end

  def pending_closing_message
    messages.target.find { |message| message.new_record? && message.closing? }
  end
end
