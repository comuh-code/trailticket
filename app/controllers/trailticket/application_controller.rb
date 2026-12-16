# frozen_string_literal: true

class Trailticket::ApplicationController < Trailticket.config.parent_controller.constantize
  before_action :trailticket_authenticate!
  before_action { Trailticket::Current.actor = ticket_user }

  rescue_from ActiveRecord::RecordNotFound do
    render json: { error: 'not_found' }, status: :not_found
  end

  rescue_from ActionController::BadRequest, ActionController::ParameterMissing do
    render json: { error: 'bad_request' }, status: :bad_request
  end

  private

  def ticket_user
    return @ticket_user if defined?(@ticket_user)

    @ticket_user = send(Trailticket.config.current_user_method)
  end

  def ticket_policy(ticket = nil)
    Trailticket::TicketPolicy.new(ticket_user, ticket)
  end

  def assignee_options
    @assignee_options ||= Trailticket.config.assignees&.call&.to_a || [ticket_user].compact
  end

  def serialize(ticket, details: false)
    Trailticket::TicketSerializer.new(
      ticket,
      policy: ticket_policy(ticket),
      screenshot_url: screenshot_ticket_path(ticket),
      details: details
    )
  end

  def trailticket_authenticate!
    if (auth = Trailticket.config.authenticate)
      instance_exec(&auth)
      return if performed?
    end

    trailticket_deny! unless ticket_policy.access?
  end

  # A handler that renders nothing must not let the action run.
  def trailticket_deny!
    handler = Trailticket.config.access_denied
    instance_exec(&handler) if handler
    render json: { error: 'forbidden' }, status: :forbidden unless performed?
  end

  def send_screenshot(blob)
    response.headers['Cache-Control'] = 'private, max-age=300'
    send_data blob.download, type: blob.content_type, disposition: 'inline',
                             filename: blob.filename.to_s
  end

  def required_object(key)
    value = params.require(key)
    return value if value.is_a?(ActionController::Parameters)

    raise ActionController::BadRequest, "#{key} must be an object"
  end
end
