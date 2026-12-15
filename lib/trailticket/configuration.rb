# frozen_string_literal: true

require 'trailticket/configuration_validation'
require 'trailticket/service_level_configuration'

class Trailticket::Configuration
  include Trailticket::ConfigurationValidation
  include Trailticket::ServiceLevelConfiguration

  DEFAULT_STATUSES = %w[open in_progress waiting closed].freeze
  PRIORITIES = %w[low normal high urgent].freeze
  LEVELS = %w[low medium high].freeze

  # --- Who is the user ---------------------------------------------------

  # Class of the user who opens and handles tickets ("User", "Admin"...).
  attr_accessor :user_class

  # Controller method that returns the signed-in user.
  attr_accessor :current_user_method

  # Optional block run in the controller before every action,
  # e.g. -> { authenticate_user! }.
  attr_accessor :authenticate

  # ->(user) { bool }: may open tickets and see their own.
  attr_accessor :can_open

  # ->(user) { bool }: may see all tickets, reply, add internal notes,
  # change status/priority/assignee, close and reopen.
  attr_accessor :can_manage

  # -> { relation }: who can be assigned. Without it, only "myself".
  attr_accessor :assignees

  # ->(user) { hash }: how a user is exposed in the JSON API.
  # Keep it minimal: authors and assignees see each other through it.
  attr_accessor :user_json

  # Controller the engine inherits from. Use "ActionController::API"
  # for API-only apps.
  attr_accessor :parent_controller

  # Optional block run in the controller when access is denied. Default: 403 JSON.
  attr_accessor :access_denied

  # --- Hooks (run after commit) -------------------------------------------

  # ->(ticket) {}
  attr_accessor :on_ticket_created

  # ->(message) {}; runs for replies and internal notes (check message.internal).
  attr_accessor :on_message_created

  # ->(ticket, from, to, actor) {}; actor is who made the change (may be nil).
  # Lambdas with only (ticket, from, to) keep working.
  attr_accessor :on_status_changed

  # ->(ticket, actor) {}; runs once, when a ticket gets its first priority with
  # triage on. actor is who triaged it (may be nil). Lambdas with only (ticket) work.
  attr_accessor :on_triaged

  # --- Tickets ---------------------------------------------------------------

  # Ordered statuses, also the board columns.
  attr_reader :statuses

  # Status of new tickets. Default: the first of `statuses`.
  attr_writer :initial_status

  # Statuses where a ticket is done (e.g. resolved and cancelled). Entering one
  # fills closed_at/closed_by, leaving them clears both. Only these tickets can be
  # archived. Default: the last of `statuses`.
  attr_writer :final_statuses

  # Triage: tickets start in initial_status without a priority (what the user
  # picked is kept as suggested_priority) and cannot move on to a non-final
  # status until someone sets one. Default: off (priority comes with the ticket).
  attr_accessor :triage

  # Entering a final status needs a closing answer: ticket.closing_message = "..." or
  # close!(by:, message:), saved as a public message with closing: true in the same
  # transaction (on_message_created runs for it). Default: false (the answer is optional).
  #
  # Ratings: whoever opened the ticket scores each closing answer from 1 to 5, with a comment.
  # The gem stores and shows them; the page or e-mail that asks for the score is yours, with
  # message.rating_token and Message.from_rating_token. Labels: trailticket.ratings.<score>.
  # Default: nil (nothing about ratings is shown). A score cannot be changed once given, and
  # the token expires rating_expires_in after the answer (default: 30.days).
  attr_accessor :require_closing_message, :ratings, :rating_expires_in

  # Final columns of the board only show tickets closed in the last N days
  # (older ones stay in the list and search). nil shows them all.
  attr_accessor :board_closed_days

  # Ticket categories, e.g. %w[incident service_request]: set when the ticket is
  # opened (open_ticket(category:)), shown on the ticket page and filterable on the
  # board and the list. Labels come from trailticket.categories.<key>. Default: nil (off).
  attr_reader :categories

  # Priorities offered by the interface and accepted on save, e.g. %w[high normal low].
  # Always shown in Ticket::PRIORITIES order. Default: all of Ticket::PRIORITIES.
  attr_reader :priorities

  # Triage by matrix: priority_matrix is { impact => { urgency => priority } } with the
  # 9 combinations of low/medium/high. Managers set the impact, the urgency comes from the
  # user (open_ticket(urgency:)) and the priority is computed, never set by hand. Needs
  # triage = true. default_urgency is used for tickets without one (e.g. opened before
  # urgency existed); without it, triaging those fails. Default: nil for both (off).
  attr_accessor :priority_matrix, :default_urgency

  # --- Time and service level (SLA) -----------------------------------------
  # time_zone, business_hours, holidays, sla, triage_target and time_tracking_statuses live in
  # lib/trailticket/service_level_configuration.rb.

  # --- Web interface (Trailticket::Web) --------------------------------------
  # Independent from can_open/can_manage, which only apply to the JSON API.

  # ->(request) { bool }: who may use the web interface. Default: nobody.
  attr_accessor :authorize

  # ->(request) { record or nil }: who is acting, stored as closed_by.
  attr_accessor :current_actor

  # ->(record) { String }: how authors and subjects are shown.
  attr_accessor :author_label, :subject_label

  # Partial rendered on the ticket page with a `ticket` local, for the app's own
  # context (e.g. "admin/tickets/context"). Optional.
  attr_accessor :context_partial

  # "auto" (follows the browser's light/dark preference), "light" or "dark".
  attr_accessor :web_theme

  # URL of a stylesheet of yours, loaded after the panel's CSS to override its
  # --tt-* tokens (accent color, font...). String or ->(request) { String }. Optional.
  attr_accessor :web_stylesheet

  # Design system page (/design-system) and its link in the footer: a reference for
  # whoever develops the panel's look, not for the people handling tickets. Default: off.
  attr_accessor :web_design_system

  # --- Context capture -----------------------------------------------------

  # Extra field/param names to mask, on top of Rails' filter_parameters.
  # Strings match as substrings, like filter_parameters.
  attr_accessor :sensitive_fields

  # Store the values of filled-in fields (sensitive ones are always masked).
  # When false, only which fields were filled is kept.
  attr_accessor :capture_field_values

  # Limits applied on the server.
  attr_accessor :max_trail_entries, :max_fields, :max_errors, :max_value_length

  # Screenshot limits.
  attr_accessor :max_screenshot_bytes, :screenshot_content_types

  def initialize
    user_defaults
    ticket_defaults
    web_defaults
    capture_defaults
  end

  def statuses=(list)
    list = Array(list).map(&:to_s).uniq
    raise ArgumentError, 'statuses needs at least two entries (initial and final)' unless list[1]

    @statuses = list.freeze
  end

  def initial_status
    (@initial_status || statuses.first).to_s
  end

  def final_statuses
    Array(@final_statuses || statuses.last).map(&:to_s)
  end

  def categories=(list)
    @categories = list.nil? ? nil : Array(list).map(&:to_s).uniq.freeze
  end

  def priorities=(list)
    @priorities = Array(list).map(&:to_s).uniq.freeze
  end

  def user_klass
    user_class.to_s.constantize
  end

  private

  def user_defaults
    @user_class = 'User'
    @current_user_method = :current_user
    @can_open = ->(_user) { false }
    @can_manage = ->(_user) { false }
    @user_json = ->(user) { { id: user.id, name: user.try(:name).presence || "User ##{user.id}" } }
    @parent_controller = 'ApplicationController'
  end

  def ticket_defaults
    @statuses = DEFAULT_STATUSES
    @board_closed_days = 7
    @triage = false
    @priorities = PRIORITIES
    @require_closing_message = false
  end

  def web_defaults
    @authorize = ->(_request) { false }
    @current_actor = ->(_request) {}
    @author_label = ->(record) { "#{record.class.name} ##{record.id}" }
    @subject_label = ->(record) { "#{record.class.name} ##{record.id}" }
    @web_theme = 'auto'
    @web_stylesheet = nil
    @web_design_system = false
  end

  def capture_defaults
    @sensitive_fields = %w[pass secret token card cvv cvc cpf cnpj ssn iban] +
                        [/\Aotp\z/i, /\Apin\z/i]
    @capture_field_values = true
    @max_trail_entries = 50
    @max_fields = 100
    @max_errors = 20
    @max_value_length = 500
    @max_screenshot_bytes = 5 * 1024 * 1024
    @screenshot_content_types = %w[image/png image/jpeg image/webp]
  end
end
