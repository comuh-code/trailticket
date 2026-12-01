# frozen_string_literal: true

module Trailticket::Ticket::Closing
  extend ActiveSupport::Concern

  included do
    attr_accessor :closing_message

    before_validation :build_closing_message, if: :closing?
    validate :closing_message_given, if: :closing?
  end

  private

  def build_closing_message
    text = closing_message
    self.closing_message = nil
    return if text.blank? || pending_closing_message

    messages.build(body: text, internal: false, closing: true,
                   author: closed_by || Trailticket::Current.actor)
  end

  def closing_message_given
    return unless Trailticket.config.require_closing_message && pending_closing_message.nil?

    errors.add(:closing_message, :blank, message: "can't be blank when closing the ticket")
  end

  def pending_closing_message
    messages.target.find { |message| message.new_record? && message.closing? }
  end
end
