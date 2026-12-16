# Changelog

## [0.11.0] - 2026-12-16

### Added
- Alerts: `config.on_triage_overdue` runs when a ticket goes over `config.triage_target` without a
  priority, and `config.on_due_soon` when its deadline is within `config.due_soon_notice` (e.g.
  `{ minutes: 60 }`, in business time). Once per ticket, recorded in the history. The hook decides
  where the alert goes (Slack, Discord, e-mail...). Off by default
- `Trailticket::Ticket.run_alerts` and `bin/rails trailticket:run_alerts`, to be called every
  minute by your scheduler
- `ticket.triage_overdue?` and `ticket.due_within_notice?`

### Upgrading
- No new migration
- Off by default: without changing the config, tickets work as in 0.10.0

## [0.10.0] - 2026-12-15

### Added
- Ratings: closing answers can be scored from 1 to 5 with a comment (`rating`, `rating_comment` and
  `rated_at` on messages). With `config.ratings = true` the ticket page shows the score of the last
  closing answer in the details and each one in the history. Labels:
  `trailticket.ratings.<score>`. Off by default
- `message.rating_token` and `Trailticket::Message.from_rating_token`, for the link your app
  sends to ask for the score. Not exposed in the JSON API. The token expires
  `config.rating_expires_in` after the answer (30 days by default)
- A score cannot be changed once given: saving another one fails (`message.rated?`)
- `owner` option in the JS collector: drops the trail another user left in the same tab
- `config.max_body_length` (20,000 characters) for the text of tickets and messages. Rating
  comments take up to 2,000

### Security
- A `config.access_denied` handler that rendered nothing let the denied action run. The 403 JSON
  is now sent in that case
- Sensitive params are also masked in URL fragments and in error messages and stacks, and
  `user:password@` is removed from URLs
- `authorization`, `jwt`, `signature`, `api_key`, `code` and `session_id` are masked by default
- The JSON API returns the app's `metadata` only to managers, not to the ticket's author
- Malformed params in the JSON API get a 400 instead of a 500, and null bytes are removed

### Upgrading
- New migration, required before the app runs with 0.10.0 (rating columns on messages):
  `bin/rails trailticket:install:migrations && bin/rails db:migrate`
- Ratings are off by default
- If your screens read your `metadata` from the JSON API as the ticket's author, send it another way
- Texts over `config.max_body_length` are now invalid (existing ones are left alone)
- Pass `owner` to `Trailticket.start` to separate users who share a tab

## [0.9.0] - 2026-12-15

### Added
- Time spent: `config.time_tracking_statuses` (e.g. `%w[in_progress]`) shows on the ticket page the
  business time spent in those statuses, added up from the history. Needs `config.business_hours`.
  Off by default
- Manual adjustment of the time spent, in hours and minutes, on the ticket page. Stored in the new
  `adjusted_minutes` column and shown next to the automatic time with who set it and when; every
  change is recorded in the history (`time_adjusted`)
- `ticket.time_spent_seconds` and `ticket.adjusted_minutes`, not exposed in the JSON API

### Upgrading
- New migration, required before the app runs with 0.9.0 (`adjusted_minutes` on tickets):
  `bin/rails trailticket:install:migrations && bin/rails db:migrate`
- Off by default: without changing the config, tickets work as in 0.8.0

## [0.8.0] - 2026-12-14

### Added
- SLA: `config.sla` gives each priority a deadline in business time, counted from the triage:
  `{ "high" => { minutes: 180 }, "normal" => { days: 1 } }` (each value is `{ minutes: n }`,
  `{ hours: n }` or `{ days: n }`, the last meaning the same time of day n business days later).
  The deadline is stored in the new `due_at` column when the ticket is triaged, and recomputed
  from the same `triaged_at` if the priority changes later. Priorities left out get no deadline
  (never an error). Needs `config.triage = true` and `config.business_hours`. Off by default
- `config.business_hours` (`{ days:, opens:, closes: }`, in `config.time_zone`) and
  `config.holidays` (a list of dates, or `->(date) { bool }`, optionally `->(date, ticket)`)
- `config.triage_target` (e.g. `{ minutes: 30 }`): the ticket page shows the business time until
  triage, within or over the target. Computed when shown, not stored
- `Trailticket::BusinessCalendar` (`advance`, `business_seconds_between`, `span_seconds`,
  `business_day?`), built from the config with `Trailticket.business_calendar`
- `Trailticket::Ticket.overdue` (deadline passed, not in a final status) and `.by_due` (by
  deadline, tickets without one last); `ticket.overdue?`, `ticket.due_soon?` (in the last quarter
  of the window), `ticket.due_met?`
- Panel, with `config.sla`: a Deadline panel on the ticket page (deadline, met or missed once
  closed, why there is none, time to triage), Overdue and Due soon badges on board cards, in the
  list and in the ticket header, a deadline column in the list, a "Deadline: overdue" filter
  (`due=overdue`) and sorting by deadline (`sort=due`)
- `due_at` in the JSON API
- `bin/rails trailticket:backfill_due_at`: fills `due_at` on tickets triaged before the SLA was
  turned on. Only touches tickets without one and keeps `updated_at`, so it is safe to run again

### Changed
- `config.time_zone` is also the zone business hours are counted in; the panel resolves it with
  the new `config.zone` (falls back to `Time.zone`, as before)

### Upgrading
- New migration, required before the app runs with 0.8.0 (`due_at` on tickets):
  `bin/rails trailticket:install:migrations && bin/rails db:migrate`
- After turning `config.sla` on, give a deadline to tickets that were already triaged:
  `bin/rails trailticket:backfill_due_at`
- Everything new is off by default: without changing the config, tickets work as in 0.7.0
- JSON responses have a new field, `due_at` on tickets. Nothing was removed or renamed

## [0.7.0] - 2026-12-08

### Added
- `config.categories`: a list of ticket categories, e.g. `%w[incident service_request]`. The
  category is set when the ticket is opened (`Trailticket.open_ticket(category:)` or `category`
  in `POST /tickets`), shows on the ticket page and filters the board, the list and
  `GET /tickets?category=`. `GET /me` lists them (`null` when off). Labels come from
  `trailticket.categories.<key>`. Off by default (`nil`): then a `category` sent is ignored, and
  tickets keep their category when it is later removed from the list
- `urgency` (`low`, `medium` or `high`): how urgent the problem is for whoever opens the ticket,
  given to `Trailticket.open_ticket(urgency:)` or in `POST /tickets`. Read-only on the ticket
  page, never changes the priority. Labels: `trailticket.urgencies.*`
- Triage by matrix: `config.priority_matrix` (`{ impact => { urgency => priority } }`, the 9
  combinations of `low`/`medium`/`high`) replaces the priority select on the ticket page with an
  impact select, the impact criteria (`trailticket.web.details.impact_hints.*`), the computed
  priority and the urgency. The priority is computed on save and never set by hand (the panel,
  the JSON API and your code get a validation error). `config.default_urgency` is used for
  tickets without urgency. Needs `config.triage = true`. Off by default. In the JSON API,
  `PATCH /tickets/:id` takes `impact` instead of `priority`. Impact changes show in the history
- `triaged_at` and `triaged_by`, recorded once, when a ticket gets its first priority with
  triage on, and shown on the ticket page and in the JSON API (with `impact`)
- `config.on_triaged`: hook `->(ticket, actor)`, run after commit, once per ticket
- `config.priorities`: the priorities the interface offers and saving accepts, e.g.
  `%w[high normal low]`. Always shown in the default order. Without triage it must include
  `normal`, the default priority. `GET /me` returns these. Tickets that already have a priority
  left out of the list keep it when other details are saved, and can still be filtered by it
- `config.time_zone`: the zone the panel shows times in, as a name or a callable
- Closing answer: `config.require_closing_message = true` makes entering a final status need an
  answer (`ticket.closing_message = "..."`, `close!(by:, message:)`, the `message` param of
  `POST /tickets/:id/close` or `closing_message` in `PATCH /tickets/:id`). It is saved as a
  public message with `closing: true`, in the same transaction as the status, and
  `on_message_created` runs for it. On the ticket page each final status button opens a field for
  the answer; dragging a card to a final column is refused with a message. Off by default, and
  then the answer is optional. The answer needs an author (`close!(by:)` or the current actor):
  without `config.current_actor`, the panel explains it instead of closing

### Changed
- `POST /tickets/:id/close` returns `422` with `errors` when the ticket cannot be closed, instead
  of an error page
- With triage on, tickets without a priority come first in the initial column of the board (they
  came last, and a column only shows 50 cards)

### Fixed
- Hooks (`on_status_changed`, `on_triaged`) can be any object that responds to `call`, such as a
  class with `def self.call`; they used to raise `NoMethodError` (undefined method `arity`)

### Upgrading
- New migrations, required before the app runs with 0.7.0 (new columns on tickets and messages):
  `bin/rails trailticket:install:migrations && bin/rails db:migrate`
- Everything new is off by default: without changing the config, tickets work as in 0.6.6
- The JSON API now validates `urgency` in `POST /tickets` (`low`, `medium` or `high`, else `422`);
  it used to be ignored
- JSON responses have new fields (`category`, `urgency`, `impact`, `triaged_at`, `triaged_by` on
  tickets, `closing` on messages, `categories` in `GET /me`, `category` in the list `meta`).
  Nothing was removed or renamed

## [0.6.6] - 2026-11-18

### Changed
- Removed the "Tickets" title next to the Board/List tabs: inside the host app's layout, which
  usually has its own title, it showed the name twice

## [0.6.5] - 2026-11-18

### Changed
- The design system page and its footer link are off by default: they are a reference for
  developing the panel, not for the people handling tickets. Turn them on with
  `config.web_design_system = true`

## [0.6.4] - 2026-11-18

### Fixed
- Board columns all have the same height (the closed column used to be taller than the others)
- The "No priority (suggested: …)" badge wraps inside the card instead of overflowing it
- Filter selects are as wide as their longest option, so "Anyone" and the others are not cut off
- In the list, avatars and names stay on one line
- The filters' "Clear" button looks like a button (bordered, same size as "Filter")

### Changed
- The list's "List" heading is only for screen readers, like the board's

## [0.6.3] - 2026-11-18

### Changed
- Removed explanatory comments from the code and specs. The configuration docs
  (`lib/trailticket/configuration.rb` and the install generator's initializer) are kept. No
  behavior change

## [0.6.2] - 2026-11-18

### Fixed
- Release dates in this changelog: 0.4.0 to 0.6.1 were all released on 2026-11-18

## [0.6.1] - 2026-11-18

### Added
- The board has the list's filters: search, priority and assignee (anyone, assigned to me,
  unassigned or a person). Counters follow the filters, the "see all" link keeps them, and they
  live in the URL (e.g. `/admin/tickets?assignee=me`). Status and archived stay list-only: each
  column is a status and the board never shows archived tickets

## [0.6.0] - 2026-11-18

### Added
- Assignee column in the ticket list
- Assignee filter in the list: anyone, assigned to me, unassigned or a specific person
- The ticket page shows who set the current assignee and when ("set by Sergio · …")

## [0.5.3] - 2026-11-18

### Changed
- The web interface's views are HAML (`.html.haml`) instead of ERB; the rendered HTML is the
  same. trailticket now depends on the `haml` gem, which it loads itself, so host apps don't
  need to use HAML. Views overridden by the app can be ERB or HAML

## [0.5.2] - 2026-11-18

### Added
- Light and dark themes for the web interface: `config.web_theme` (`"auto"`, the default, follows
  the browser; `"light"`; `"dark"`)
- `config.web_stylesheet`: a stylesheet of the host app loaded after the panel's CSS to override
  its `--tt-*` tokens (accent color, font...)
- Design system page in the panel (`/design-system`, linked in the footer) with tokens and every
  component in both themes

### Changed
- New visual design for the board, list and ticket page: priority badges with icons, status dots,
  avatars, a timeline for the navigation trail, dashed internal notes and 44 px touch targets
- All CSS is scoped to `.tt` and all tokens are `--tt-*` custom properties, so the panel does not
  leak styles into (or inherit them from) the host app. Custom views that relied on the old token
  names (`--tt-low`, `--tt-high`...) need the new ones

## [0.5.1] - 2026-11-18

### Changed
- Code follows the project's RuboCop config (compact `class Trailticket::X` style, single
  quotes, `frozen_string_literal`); CI lint passes. No behavior change
- `.rubocop.yml` targets Rails 7.1, the oldest supported version

### Fixed
- Engine classes inherit explicitly from `Trailticket::ApplicationRecord` and
  `Trailticket::ApplicationController`

## [0.5.0] - 2026-11-18

### Added
- Triage (`config.triage`, off by default): tickets start in `initial_status` without a
  priority, the priority the user picked is kept as `suggested_priority`, and a ticket can only
  move from the initial status to a non-final one after it has a priority (board, buttons, JSON
  API and Ruby). Going straight to a final status is allowed
- Priority and assignee can be set on the ticket page (recorded in the history)
- Board work columns ordered by priority (most urgent first, no priority last), then oldest
  first; final columns by most recently closed
- "No priority" filter in the list; `suggested_priority` in the JSON API

### Changed
- `priority` may be `nil` (only with triage on); without triage new tickets still default to
  `normal`

### Upgrading
- New migration: `bin/rails trailticket:install:migrations && bin/rails db:migrate`

## [0.4.0] - 2026-11-18

### Added
- `initial_status` and `final_statuses` config. Several final statuses are supported
  (e.g. resolved and cancelled): entering any of them fills `closed_at`/`closed_by`, moving
  between them keeps both. The config is validated when the app boots
- Archiving: tickets in a final status can be archived from the card or the ticket page, which
  hides them from the board and the default list. "Archived" filter in the list, unarchive
  button, entries in the history; reopening unarchives. `Ticket#archive!`/`#unarchive!`,
  `archived`/`unarchived` scopes and `archived_at` in the JSON API
- `board_closed_days` (default 7): final columns of the board only show recently closed tickets
- `on_status_changed` receives who made the change as a 4th argument; hooks with three
  arguments keep working

### Changed
- No more silent fallback when a migration is missing: without `trailticket_events`, updating
  a ticket raises instead of skipping the history (0.3.0 skipped it without warning)

### Upgrading
- New migration: `bin/rails trailticket:install:migrations && bin/rails db:migrate`.
  Updating the gem does not copy migrations: without `install:migrations` the app does not see
  them as pending, and the board, the list and ticket updates fail

## [0.3.0] - 2026-11-18

### Added
- Web interface, mounted separately from the API: `mount Trailticket::Web => "/admin/tickets"`.
  Kanban with drag and drop between status columns, list with search/filters/pagination and
  ticket page with origin URL, navigation trail and the rest of the context.
  Own layout, CSS and JS served by the engine (no dependency on the host's assets or frameworks);
  English and Brazilian Portuguese translations; overridable views
- Ticket history: status moves, close/reopen, priority and assignee changes are recorded in a
  new `trailticket_events` table with who made them, and shown on the ticket page in one
  timeline with replies and internal notes
- Replies and internal notes from the ticket page, written by `current_actor`
- `Trailticket.with_actor(user) { ... }` to record who made changes from the app's own code;
  the web interface and the JSON API set it for each request
- Config: `authorize` (denies by default), `current_actor`, `author_label`, `subject_label`,
  `context_partial`, `statuses`
- `spec/dummy` runs as a local app with sample data: `bin/dummy`

### Upgrading
- New migration: `bin/rails trailticket:install:migrations && bin/rails db:migrate`.
  Until it runs, tickets keep working but no history is recorded

### Changed
- `status` is no longer an Active Record enum: it is validated against `config.statuses`.
  `status_open?`, `status_closed?` etc. still work; `Ticket.status_open` scopes and
  `Ticket.statuses` (the enum hash) are gone. The last status is final (`closed` by default)
- The JSON API (`/me`, `GET /tickets?status=`) uses `config.statuses`

## [0.2.0] - 2026-11-18

### Added
- `Trailticket.open_ticket` / `OpenTicket`: `metadata:` to store the app's own data in the
  ticket context (trusted, not sanitized; reserved keys `page`, `trail`, `fields`, `errors`
  raise `ArgumentError`) and `page_url:` to set the ticket URL (cleaned) instead of `context.page.url`
- `Trailticket::ContextSanitizer.clean_url(url)` class method

### Fixed
- JS: `capture(options)` accepts options; when it runs before `start()` the collector now starts
  with them instead of the defaults (e.g. honouring `captureValues: false`)

### Changed
- Removed comments from the migrations copied into the app

## [0.1.0] - 2026-11-05

### Added
- Tickets with title, body, status, priority, assignee and optional polymorphic subject
- Replies, with internal notes visible only to managers
- Close and reopen, tracking `closed_at` and `closed_by`
- Per-app permissions: `can_open` and `can_manage`
- JSON API: `/me`, tickets, messages, close/reopen, screenshot
- Ruby API: `Trailticket.open_ticket`
- Context capture: page, navigation trail, filled-in fields, JS errors, DOM screenshot
- Sensitive data masked in the browser and again on the server (`filter_parameters` + `sensitive_fields`)
- Dependency-free JavaScript collector and API client
- Hooks: `on_ticket_created`, `on_message_created`, `on_status_changed`
- `trailticket:install` generator
