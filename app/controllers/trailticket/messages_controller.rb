# frozen_string_literal: true

class Trailticket::MessagesController < Trailticket::ApplicationController
  def create
    ticket = Trailticket::Ticket.find(params[:ticket_id])
    policy = ticket_policy(ticket)
    return trailticket_deny! unless policy.reply?

    message = build_message(ticket, policy)

    if message.save
      render json: Trailticket::TicketSerializer.message(message), status: :created
    else
      render json: { errors: message.errors.to_hash }, status: :unprocessable_content
    end
  end

  private

  def build_message(ticket, policy)
    attrs = required_object(:message)
    ticket.messages.new(body: attrs[:body], author: ticket_user,
                        internal: policy.manage? && internal?(attrs))
  end

  def internal?(attrs)
    ActiveModel::Type::Boolean.new.cast(attrs[:internal]) == true
  end
end
