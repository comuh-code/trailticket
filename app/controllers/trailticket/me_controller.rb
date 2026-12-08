# frozen_string_literal: true

class Trailticket::MeController < Trailticket::ApplicationController
  def show
    policy = ticket_policy
    json = {
      user: user_json(ticket_user),
      permissions: { open: policy.opener?, manage: policy.manage? },
      **options
    }
    json[:assignees] = assignee_options.map { |user| user_json(user) } if policy.manage?
    render json: json
  end

  private

  def options
    {
      statuses: Trailticket.config.statuses,
      priorities: Trailticket::Ticket.available_priorities,
      categories: Trailticket.config.categories,
      screenshots: Trailticket::Ticket.screenshots?
    }
  end

  def user_json(user) = Trailticket::TicketSerializer.user(user)
end
