# frozen_string_literal: true

class Trailticket::Panel::TimeAdjustmentsController < Trailticket::Panel::ApplicationController
  before_action :require_time_tracking

  def update
    @ticket = Trailticket::Ticket.find(params.fetch(:id))
    @time_adjustment = Trailticket::Panel::TimeAdjustment.new(params[:hours], params[:minutes])
    minutes = @time_adjustment.total_minutes
    return adjustment_failed unless minutes && @ticket.update(adjusted_minutes: minutes)

    redirect_to ticket_path(@ticket), status: :see_other
  end

  private

  def require_time_tracking
    render_error(:not_found, 'not_found') unless Trailticket.config.time_tracking_statuses
  end

  def adjustment_failed
    @error = @ticket.errors.full_messages.to_sentence.presence ||
             I18n.t('trailticket.web.time_spent.invalid',
                    hours: Trailticket::Panel::TimeAdjustment::MAX_HOURS)
    @ticket.restore_attributes
    render_ticket_page(status: :unprocessable_content)
  end
end
