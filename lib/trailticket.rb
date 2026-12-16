# frozen_string_literal: true

require 'trailticket/version'

module Trailticket
  class Error < StandardError; end
  class InvalidScreenshot < Error; end

  module Generators; end

  # PostgreSQL refuses them, so they would fail the request.
  STRIP_NULL_BYTES = ->(text) { text.scrub.delete("\u0000") }

  class << self
    def config
      @config ||= Configuration.new
    end

    def configure
      yield config
    end

    def reset_config!
      @config = Configuration.new
    end

    def open_ticket(**attributes)
      Trailticket::OpenTicket.call(**attributes)
    end

    def business_calendar(ticket = nil)
      BusinessCalendar.from_config(config, ticket)
    end

    def with_actor(actor, &)
      Current.set(actor: actor, &)
    end

    def run_hook(hook, *args)
      return unless hook

      arity = (hook.respond_to?(:arity) ? hook : hook.method(:call)).arity
      hook.call(*(arity.between?(0, args.size - 1) ? args.first(arity) : args))
    end
  end
end

require 'trailticket/business_calendar'
require 'trailticket/configuration'
require 'trailticket/masking'
require 'trailticket/context_sanitizer'
require 'trailticket/screenshot_decoder'
require 'trailticket/engine'
require 'trailticket/web'
