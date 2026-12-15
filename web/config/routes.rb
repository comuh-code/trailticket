# frozen_string_literal: true

Trailticket::Web.routes.draw do
  root to: 'tickets#board'
  get 'list', to: 'tickets#index', as: :list
  get 'tickets/:id', to: 'tickets#show', as: :ticket
  patch 'tickets/:id/status', to: 'tickets#status', as: :ticket_status
  patch 'tickets/:id/details', to: 'details#update', as: :ticket_details
  patch 'tickets/:id/time', to: 'time_adjustments#update', as: :ticket_time
  post 'tickets/:ticket_id/messages', to: 'messages#create', as: :ticket_messages
  post 'tickets/:id/archive', to: 'archives#create', as: :ticket_archive
  delete 'tickets/:id/archive', to: 'archives#destroy'
  get 'design-system', to: 'design_system#show', as: :design_system
  get 'tickets/:id/screenshot', to: 'tickets#screenshot', as: :ticket_screenshot
  get 'assets/:file', to: 'assets#show', as: :web_asset, format: false,
                      constraints: { file: /[a-z_-]+\.(css|js)/ }
end
