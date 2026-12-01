# frozen_string_literal: true

class Trailticket::Panel::DetailsController < Trailticket::Panel::ApplicationController
  before_action { @ticket = Trailticket::Ticket.find(params.fetch(:id)) }

  def update
    assign_triage
    if params.key?(:assignee)
      assignee = find_assignee(params.fetch(:assignee).to_s)
      return details_failed(I18n.t('trailticket.web.details.invalid_assignee')) if assignee == false

      @ticket.assignee = assignee
    end

    save_details
  end

  private

  def assign_triage
    field = Trailticket.config.priority_matrix ? :impact : :priority
    value = params.fetch(field, '').to_s
    @ticket.public_send(:"#{field}=", value) if value.present?
  end

  def find_assignee(key)
    return nil if key.empty?
    return @ticket.assignee if key == assignee_key(@ticket.assignee)

    assignee_options.find { |option| assignee_key(option) == key } || false
  end

  def save_details
    if @ticket.save
      redirect_to ticket_path(@ticket), status: :see_other
    else
      details_failed(details_error_message)
    end
  end

  def details_error_message
    if @ticket.errors.of_kind?(:impact, :urgency_required)
      return I18n.t('trailticket.web.details.urgency_required')
    end

    @ticket.errors.full_messages.to_sentence
  end

  def details_failed(message)
    @error = message
    @ticket.restore_attributes
    render_ticket_page(status: :unprocessable_content)
  end
end
