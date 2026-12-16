# Trailticket

Headless support tickets for Rails that carry the user's context.

When a user reports a problem, the ticket arrives with **where they were and what they did**:
the page URL, a screenshot, the path they took through the app, the fields they filled in and
any JavaScript errors — with passwords, tokens, card numbers and other sensitive data masked
in the browser *and again* on the server.

It gives you:

- a mountable **JSON API** (tickets, replies, internal notes, status, assignee, close/reopen),
- a **Ruby API** (`Trailticket.open_ticket`) and plain Active Record models,
- a dependency-free **JavaScript collector** that records context and talks to the API,
- an optional **web interface** for your team (kanban, list, ticket page), mounted like
  Sidekiq Web — see [Web interface](#web-interface).

The screens your users see (the "report a problem" form) you build with whatever your app
already uses — Bootstrap, Tailwind, Hotwire, React.

Requires Rails 7.1+ and Ruby 3.1+. Screenshots need Active Storage.

## Installation

```ruby
# Gemfile — pin a tag so updates are deliberate
gem "trailticket", git: "https://github.com/comuh-code/trailticket.git", tag: "v0.3.0"
```

```bash
bundle install
bin/rails g trailticket:install          # initializer, route and migrations
bin/rails active_storage:install         # only if you don't have it yet
bin/rails db:migrate
```

The engine is mounted at `/trailticket` (change it with `--path=/support`).

## Configuration

`config/initializers/trailticket.rb`. Example where users with role `member` or `agent`
open tickets, and only `agent`s handle them:

```ruby
Trailticket.configure do |c|
  c.user_class = "Admin"
  c.current_user_method = :current_admin
  c.authenticate = -> { authenticate_admin! }

  c.can_open   = ->(admin) { admin.role.in?(%w[member agent]) }
  c.can_manage = ->(admin) { admin.role == "agent" }

  c.assignees = -> { Admin.where(role: "agent").order(:name) }
  c.user_json = ->(admin) { { id: admin.id, name: admin.name } }

  c.on_ticket_created = ->(ticket) { SupportMailer.new_ticket(ticket).deliver_later }
end
```

| Option | Default | |
| --- | --- | --- |
| `user_class` | `"User"` | Class of the people who open and handle tickets |
| `current_user_method` | `:current_user` | Controller method returning the signed-in user |
| `authenticate` | `nil` | Block run in the controller before every action |
| `can_open` | denies all | `->(user)` may open tickets and see their own |
| `can_manage` | denies all | `->(user)` sees all, replies, internal notes, status, assignee, close/reopen |
| `assignees` | `nil` | `-> { relation }` who can be assigned; without it, only yourself |
| `user_json` | id + name | `->(user)` how users appear in the API — keep it minimal |
| `parent_controller` | `"ApplicationController"` | Use `"ActionController::API"` in API-only apps |
| `access_denied` | 403 JSON | Block run when access is denied. If it renders nothing, the 403 JSON is sent |
| `statuses` | `open in_progress waiting closed` | Ordered statuses (and board columns) |
| `initial_status` | first of `statuses` | Status of new tickets |
| `final_statuses` | last of `statuses` | One or more "done" statuses: entering one fills `closed_at`/`closed_by` |
| `triage` | `false` | Tickets start without priority (the user's pick is a suggestion) and must be prioritized before leaving `initial_status` |
| `categories` | `nil` (off) | Ticket categories, set when the ticket is opened (`category:`), shown on the ticket page and filterable. Labels: `trailticket.categories.<key>` |
| `priorities` | all of `low normal high urgent` | Priorities the interface offers and saving accepts, always in that order. Without triage it must include `normal` |
| `priority_matrix` | `nil` (off) | `{ impact => { urgency => priority } }` with the 9 `low`/`medium`/`high` combinations. Managers set the impact, the priority is computed. Needs `triage` |
| `default_urgency` | `nil` | Urgency the matrix uses for tickets without one; without it they cannot be triaged |
| `time_zone` | `nil` | Zone the panel shows times in and business hours are counted in: `"America/Sao_Paulo"` or `-> { ... }` |
| `business_hours` | `nil` (off) | `{ days: %i[mon tue wed thu fri], opens: "09:00", closes: "18:00" }`, in `time_zone`. Needed by `sla`, `triage_target` and `time_tracking_statuses` |
| `holidays` | `nil` | Days off: a list of dates (`Date` or `"YYYY-MM-DD"`) or `->(date) { bool }` / `->(date, ticket) { bool }` |
| `sla` | `nil` (off) | `{ priority => { minutes: n } \| { hours: n } \| { days: n } }`, business time from triage, stored in `due_at`. Needs `triage` and `business_hours` |
| `triage_target` | `nil` | `{ minutes: n }` (or `hours`/`days`): goal for the business time until triage |
| `time_tracking_statuses` | `nil` (off) | Statuses where the team works on the ticket, e.g. `%w[in_progress]`: the panel shows the business time spent in them and a manual adjustment. Needs `business_hours` |
| `require_closing_message` | `false` | Entering a final status needs a closing answer, saved as a public message with `closing: true` |
| `ratings` | `nil` (off) | Shows on the ticket page the 1 to 5 score given to each closing answer. See *Ratings* below |
| `rating_expires_in` | `30.days` | How long after the closing answer its rating token works |
| `on_ticket_created`, `on_message_created`, `on_status_changed`, `on_triaged` | `nil` | Hooks, run after commit. `on_triaged` gets `(ticket, actor)`, once per ticket |
| `on_triage_overdue`, `on_due_soon` | `nil` (off) | Alert hooks, `->(ticket)`, once per ticket. See *Alerts* below |
| `due_soon_notice` | `nil` | `{ minutes: n }` (or `hours`/`days`): business time before the deadline when `on_due_soon` runs |
| `sensitive_fields` | pass, secret, token, card, cvv, cvc, cpf, cnpj, ssn, iban, authorization, jwt, signature, api_key, and exactly otp, pin, code or session_id | Extra names to mask, on top of `filter_parameters` |
| `capture_field_values` | `true` | `false` keeps only *which* fields were filled |
| `max_trail_entries` / `max_fields` / `max_errors` / `max_value_length` | 50 / 100 / 20 / 500 | Limits applied on the server |
| `max_body_length` | 20,000 | Characters in a ticket's or message's text; longer ones are invalid |
| `max_screenshot_bytes` | 5 MB | |
| `screenshot_content_types` | png, jpeg, webp | Content is checked against the type |

### Permissions

| Action | `can_open` | `can_manage` |
| --- | --- | --- |
| Open a ticket | ✅ | only if also `can_open` |
| See tickets | own | all |
| Reply | own, while not closed | any |
| Internal notes | ❌ (never sees them) | ✅ |
| Status, priority, assignee | ❌ | ✅ |
| Close / reopen | ❌ | ✅ |

## Capturing context

Load `trailticket.js` (served from the gem). With importmap:

```ruby
# config/importmap.rb
pin "trailticket", to: "trailticket.js"
pin "modern-screenshot" # optional, for screenshots: bin/importmap pin modern-screenshot
```

With a bundler (esbuild, Vite...), copy the file from the gem's `app/assets/javascripts`
into your app for now.

```js
import * as Trailticket from "trailticket"
import { domToJpeg } from "modern-screenshot"

// Once, on every page — starts recording the trail and JS errors.
Trailticket.start({
  endpoint: "/trailticket",
  screenshot: Trailticket.domScreenshot(domToJpeg),
  owner: currentUserId, // drops the trail another user left in the same tab
})

// When the user clicks "Report a problem" — BEFORE opening your form,
// so the screenshot and fields show the page, not the form.
const snapshot = await Trailticket.capture()
// If capture() may run before start() (e.g. start() lives in another bundle),
// pass the same options, otherwise the collector starts with the defaults:
//   await Trailticket.capture({ captureValues: false })

// ...after the user writes the description in your own form:
const ticket = await Trailticket.submit({ title, body, priority: "high" }, snapshot)
```

What is captured:

| | |
| --- | --- |
| `page` | URL, referrer, title, user agent, language, timezone, viewport, screen size |
| `trail` | Last 50 visits, clicks and form submits (kept in `sessionStorage`, so it survives full page loads in the tab) |
| `fields` | Filled-in inputs, selects and textareas, with name, label and value |
| `errors` | Last 20 uncaught errors and unhandled promise rejections |
| screenshot | Rendered from the DOM; masked and ignored elements are left out |

**Privacy.** Values are masked when the field is a password, its name/id/label/autocomplete
matches `sensitive` (client) or `sensitive_fields` + `filter_parameters` (server), or it sits
inside `[data-trailticket-mask]`. Sensitive params are masked in
every URL (query and fragment) and in error messages, and `user:password@` is removed.
Other text, such as the label of what was clicked, is kept: mask what is private.
Mark your report form with `data-trailticket-ignore` so it isn't recorded at all.

```html
<div data-trailticket-mask>Card ending in 4242</div>
<div id="report-modal" data-trailticket-ignore>...</div>
```

You are responsible for telling your users what is collected.

**Screenshots** are rendered from the DOM, so no browser permission prompt appears, but
cross-origin iframes, `<canvas>` and some external fonts may not render exactly.

### JS client

`Trailticket.api` wraps the endpoints for building your own screens:

```js
await Trailticket.api.me()                     // permissions, statuses, assignees
await Trailticket.api.list({ status: "all", page: 1 })
await Trailticket.api.get(id)
await Trailticket.api.reply(id, "On it", { internal: true })
await Trailticket.api.update(id, { status: "in_progress", assignee_id: 3 })
await Trailticket.api.close(id)
Trailticket.api.screenshotUrl(id)              // use in <img src>
```

Requests send the `csrf-token` meta tag and cookies, so they work with a normal Rails session.

## JSON API

All responses are JSON. Errors: `403 {"error":"forbidden"}`, `404 {"error":"not_found"}`,
`422 {"errors":{"title":["can't be blank"]}}`, `400 {"error":"bad_request"}`.

| Method | Path | |
| --- | --- | --- |
| GET | `/me` | Current user, permissions, statuses, priorities (the ones in `config.priorities`), categories (`null` when off), assignees (managers) |
| GET | `/tickets?status=active\|all\|open\|...&category=&page=&per=` | List (`active` by default, max 100 per page; `category` only with `config.categories`) |
| POST | `/tickets` | `{ ticket: { title, body, priority, category, urgency, context, screenshot } }` — screenshot as data URL or multipart file |
| GET | `/tickets/:id` | Ticket with context and messages. Your `metadata` is only in the context managers get |
| PATCH | `/tickets/:id` | `{ ticket: { status, priority, impact, assignee_id, closing_message } }` — managers (`impact` only with `priority_matrix`, which replaces `priority`) |
| POST | `/tickets/:id/close`, `/tickets/:id/reopen` | Managers. `close` takes `{ message }`, the closing answer |
| POST | `/tickets/:id/messages` | `{ message: { body, internal } }` |
| GET | `/tickets/:id/screenshot` | The image, with the same permissions as the ticket |

## Ruby API

```ruby
ticket = Trailticket.open_ticket(
  author: current_user,
  title: "Import failed",
  body: "The CSV import stopped at row 120",
  context: { page: { url: request.url } },  # same shape as the collector's
  screenshot: params[:screenshot],          # data URL or uploaded file, optional
  subject: current_account,                 # optional polymorphic link
  page_url: request.referer,                # optional, cleaned; overrides context.page.url
  metadata: { myapp: { plan: "pro" } },     # optional, stored as-is in context
  category: "incident",                     # optional, one of config.categories
  urgency: "high"                           # optional: low, medium or high
)
ticket.persisted? # => true / false with ticket.errors

Trailticket::Ticket.active.where(assignee: current_admin)
Trailticket::TicketPolicy.new(current_admin, ticket).manage?
```

`metadata` is trusted server data: it skips the sanitizer and is merged into `ticket.context`
with string keys. It cannot use the reserved keys `page`, `trail`, `fields` or `errors`
(raises `ArgumentError`). In the JSON API only managers see it.

To clean a URL the same way the server does:

```ruby
Trailticket::ContextSanitizer.clean_url("https://app.test/r?token=abc")
# => "https://app.test/r?token=%5BFILTERED%5D"
```

## Web interface

A ready-made interface for whoever handles tickets: a **kanban** (drag cards between status
columns, filter by text, priority and assignee), a **list** with search, filters and pagination, and a **ticket page** with the
description, origin URL, navigation trail, the rest of the captured context and the ticket's
**history**, where the team can also **reply** or add **internal notes**.

It is a separate engine, so it can sit behind its own authentication while the API stays
available to every user:

```ruby
# config/routes.rb
mount Trailticket::Engine => "/trailticket"            # API used by the collector (all users)

authenticate :user, ->(user) { user.staff? } do         # Devise
  mount Trailticket::Web => "/admin/tickets"            # web interface (staff only)
end
```

```ruby
# config/initializers/trailticket.rb
Trailticket.configure do |c|
  # Required: the interface denies everyone until this returns true.
  c.authorize = ->(request) { request.env["warden"].user&.staff? }

  # Who is acting; stored as closed_by when a ticket reaches the final status.
  c.current_actor = ->(request) { request.env["warden"].user }

  # How authors and subjects (polymorphic) are shown.
  c.author_label  = ->(user) { user.name }
  c.subject_label = ->(record) { record.try(:name) || "#{record.class.name} ##{record.id}" }

  # Board columns, in order; where new tickets start; which ones mean "done".
  c.statuses       = %w[novo em_andamento aguardando resolvido cancelado]
  c.initial_status = "novo"
  c.final_statuses = %w[resolvido cancelado]

  # Final columns only show tickets closed in the last N days (nil: all).
  c.board_closed_days = 7

  # Triage: new tickets wait in initial_status without a priority until the team sets one.
  c.triage = true

  # Called on every status change, from the board, the ticket page, the API or your code.
  # actor is who made it (nil when unknown); (ticket, from, to) also works.
  c.on_status_changed = lambda do |ticket, from, to, actor|
    TicketMailer.status(ticket, from, to, actor).deliver_later
  end

  # Optional: a partial of yours, rendered on the ticket page with a `ticket` local.
  c.context_partial = "admin/tickets/context"
end
```

| Option | Default | |
| --- | --- | --- |
| `authorize` | denies all | `->(request) { bool }` who may use the interface |
| `current_actor` | `nil` | `->(request) { record }` stored as `closed_by` when closing |
| `author_label` | `"Class #id"` | `->(record) { String }` |
| `subject_label` | `"Class #id"` | `->(record) { String }` |
| `statuses` | `open in_progress waiting closed` | Columns, in order |
| `initial_status` | first of `statuses` | Where new tickets start |
| `final_statuses` | last of `statuses` | "Done" statuses; only these can be archived |
| `board_closed_days` | `7` | Final columns show tickets closed in the last N days; `nil` shows all |
| `triage` | `false` | See *Triage* below |
| `on_status_changed` | `nil` | `->(ticket, from, to, actor)`, after commit |
| `context_partial` | `nil` | Partial rendered on the ticket page with `ticket` |

The interface does not use `can_open`/`can_manage`, `current_user_method` or
`parent_controller`: those are for the JSON API. Its controllers inherit from
`ActionController::Base`, with their own layout, CSS and JS served by the engine — nothing
from your app's layout, asset pipeline, importmap, Hotwire or CSS framework is needed, and it
works under a CSP without `unsafe-inline`.

- **Status changes** are `PATCH` requests with the CSRF token. Moving into a final status
  fills `closed_at` and `closed_by`; moving back to a non-final one clears both (moving between
  final statuses keeps them). An invalid status returns 422 and
  nothing is saved. On the ticket page there are buttons for each status, so it also works
  without drag and drop (keyboard, touch screens).
- **Triage** (`c.triage = true`): tickets open in `initial_status` (e.g. "em_analise")
  **without a priority**; what the user picked when opening is kept as `suggested_priority` and
  shown as "No priority (suggested: High)". Someone sets the priority (and assignee) on the
  ticket page, and only then can it move to a non-final status — from the board, the buttons,
  the JSON API or your code (it fails with a clear message otherwise). Going straight to a final
  status, e.g. cancelled, is allowed. Work columns are ordered by priority, then oldest first.
  ```ruby
  c.statuses       = %w[em_analise a_fazer em_execucao aguardando resolvido cancelado]
  c.initial_status = "em_analise"
  c.final_statuses = %w[resolvido cancelado]
  c.triage         = true
  ```
  Name your statuses in your locale: `pt-BR.trailticket.statuses.em_analise: "Em análise"`.
  Tickets without a priority come first in the initial column. The first priority records
  `triaged_at` and `triaged_by` and runs `on_triaged`.
- **Triage by matrix** (`c.priority_matrix`): instead of picking the priority, managers pick the
  impact, with the criteria shown next to it, and the priority comes from the impact and the
  urgency the user gave (`open_ticket(urgency:)`). Setting the priority by hand fails.
  ```ruby
  c.triage          = true
  c.priorities      = %w[high normal low]
  c.priority_matrix = {
    "high"   => { "high" => "high",   "medium" => "high",   "low" => "normal" },
    "medium" => { "high" => "high",   "medium" => "normal", "low" => "low" },
    "low"    => { "high" => "normal", "medium" => "low",    "low" => "low" }
  }
  c.default_urgency = "medium" # for tickets opened without one
  ```
  Write your own criteria in `trailticket.web.details.impact_hints.{high,medium,low}`.
- **SLA** (`c.sla`): each priority gets a deadline counted in business time from the triage,
  stored in `due_at` when the ticket is triaged (and recomputed from the same `triaged_at` if the
  priority changes later). The ticket page shows the deadline, whether a closed ticket met it and,
  with `c.triage_target`, the business time until triage; cards and the list flag overdue and
  soon-due tickets (in the last quarter of the window); the list has a deadline column, an
  "overdue" filter and sorting by deadline.
  ```ruby
  c.time_zone      = "America/Sao_Paulo"
  c.business_hours = { days: %i[mon tue wed thu fri], opens: "09:00", closes: "18:00" }
  c.holidays       = ->(date) { Holidays.on(date, :br).any? } # holidays gem, or a list of dates
  c.sla            = { "high" => { minutes: 180 }, "normal" => { days: 1 }, "low" => { days: 2 } }
  c.triage_target  = { minutes: 30 }
  ```
  `{ days: n }` is the same time of day, n business days later. Priorities left out of `sla` get
  no deadline. In your code: `Trailticket::Ticket.overdue`, `.by_due`, `ticket.overdue?`,
  `ticket.due_soon?`, and `Trailticket.business_calendar` (`advance`,
  `business_seconds_between`) for your own reports. Tickets triaged before the SLA was turned on
  get a deadline with `bin/rails trailticket:backfill_due_at` (safe to run again). Not covered:
  breaks inside the day (lunch), shifts that cross midnight, different hours per weekday, and
  pausing the clock while a ticket waits on the user.
- **Alerts** (`c.on_triage_overdue`, `c.on_due_soon`): the gem finds the tickets that went over
  `c.triage_target` without a priority and the ones that reach their deadline within
  `c.due_soon_notice`, and runs your hook once per ticket. The hook chooses the channel: Slack,
  Discord, e-mail or several.
  ```ruby
  c.due_soon_notice   = { minutes: 60 }
  c.on_triage_overdue = ->(ticket) { TriageAlertJob.perform_later(ticket.id) }
  c.on_due_soon       = ->(ticket) { DeadlineAlertJob.perform_later(ticket.id) }
  ```
  Nothing runs by itself: call `Trailticket::Ticket.run_alerts` (or
  `bin/rails trailticket:run_alerts`) every minute from your scheduler. Each alert goes to the
  ticket's history. If the hook raises, the alert is not recorded and is tried again on the next
  run, so enqueue a job in it instead of calling the service directly. A deadline that has already
  passed is not alerted, and a new deadline does not alert again.
- **Time spent** (`c.time_tracking_statuses`): the ticket page shows the business time the ticket
  spent in those statuses, added up from the history (a reopened ticket keeps adding; one still
  there counts until now), and a form to enter the time by hand. The adjustment never replaces the
  automatic time: both are shown, with who adjusted it and when, and every change goes to the
  history. Needs `c.business_hours`, but not the SLA.
  ```ruby
  c.time_tracking_statuses = %w[in_progress]
  ```
  In your code: `ticket.time_spent_seconds` and `ticket.adjusted_minutes`. Neither is in the JSON
  API, which the ticket's author can read. Status moves made before 0.3.0 (no history) don't count.
- **Priority and assignee** can be set on the ticket page (assignees come from
  `config.assignees`, or just yourself). Both go to the history, and the ticket page shows who
  set the current assignee. The list has an assignee column and filter (anyone, assigned to me,
  unassigned or a person).
- **Keeping the board short**: final columns only show tickets closed in the last
  `board_closed_days` days, and tickets in a final status can be **archived** (button on the
  card and on the ticket page) to take them off the board and the default list. The list has an
  "Archived" filter to find them, and they can be unarchived; reopening an archived ticket
  unarchives it. Archiving is recorded in the history.
- **History**: the ticket page shows, in order, when it was opened, every status move
  (including close/reopen), priority and assignee change with who did it, and every reply and
  internal note. Changes are recorded in `trailticket_events` in the same transaction as the
  change, whether they come from the interface (`current_actor`), the JSON API (the signed-in
  user) or your own code — wrap it to record who did it:
  ```ruby
  Trailticket.with_actor(current_user) { ticket.update!(priority: "urgent") }
  ```
  Without an actor the entry shows "Someone".
- **Replies and internal notes** are written by `current_actor` (required; without it the form
  shows an error). Internal notes are never shown to the ticket's author through the API.
  `on_message_created` runs for both.
- **Closing answer** (`c.require_closing_message = true`): the final status buttons open a field
  for how the ticket was solved, and closing without it is refused, from the board too. The
  answer is a public message with `closing: true`, shown in the history with a badge, and
  `on_message_created` runs for it after commit, with the ticket already closed:
  ```ruby
  c.on_message_created = ->(message) { ClosedMailer.answer(message).deliver_later if message.closing? }
  ```
- **Ratings** (`c.ratings = true`): whoever opened the ticket can score each closing answer, from 1
  to 5, with a comment. The ticket page shows the score of the last closing answer in the details,
  and every score in the history, next to the answer it is about. Asking for the score is up to
  your app: the gem gives a signed token for a link. It expires `c.rating_expires_in` after the
  answer (30 days by default), and a score cannot be changed once given (`message.rated?`).
  ```ruby
  token = message.rating_token                              # in the closing e-mail
  message = Trailticket::Message.from_rating_token(token) # nil when not valid or expired
  message.update(rating: 4, rating_comment: "Quick answer")  # false outside 1..5, if rated, or with a comment over 2,000 characters
  ```
  Don't save on the link's `GET`: e-mail scanners open links. Name the scores in
  `trailticket.ratings.1` to `.5` (default: the number). Not in the JSON API.
- **Safety**: all text is escaped; URLs only become links when they are `http`/`https`
  (`javascript:` and others are shown as text); field values are shown exactly as the
  sanitizer stored them.
- **Translations**: English and Brazilian Portuguese are included (`trailticket.web.*`,
  `trailticket.statuses.*`, `trailticket.priorities.*`, `trailticket.urgencies.*`,
  `trailticket.impacts.*`). Add your own locale file to translate further or to name custom
  statuses and categories (`trailticket.categories.*`).
- **Customizing views**: the panel's templates are HAML (the gem brings and loads `haml`
  itself). Copy any of them from `web/app/views/trailticket/panel/` to the same path in your
  app's `app/views/` to override it, in HAML or ERB (`show.html.erb` works too).

### Theme and design system

The panel ships with a light and a dark theme and a small design system. Everything is scoped
to `.tt` and every value is a `--tt-*` custom property, so it never touches your app's CSS and
your CSS never breaks it.

```ruby
Trailticket.configure do |c|
  c.web_theme      = "auto"                    # "auto" (follows the browser), "light" or "dark"
  c.web_stylesheet = "/trailticket-theme.css"  # optional; String or ->(request) { String }
end
```

```css
/* public/trailticket-theme.css: loaded after the panel's CSS */
.tt {
  --tt-accent: #0a7d55;      /* primary action, selection and focus */
  --tt-accent-text: #ffffff; /* keep 4.5:1 against --tt-accent */
  --tt-font: inherit;        /* use your app's font */
}
```

| Token | Light | Dark | Usage |
| --- | --- | --- | --- |
| `--tt-bg` | `#f6f7f9` | `#0f1115` | Page background |
| `--tt-surface` | `#ffffff` | `#171a20` | Cards, panels, fields |
| `--tt-surface-2` | `#f0f2f5` | `#222631` | Supporting areas, messages, tabs |
| `--tt-column` | `#eceff3` | `#13161b` | Board columns |
| `--tt-text` | `#1f2328` | `#e6e9ef` | Main text |
| `--tt-muted` | `#59636e` | `#9aa4b2` | Secondary text (4.5:1) |
| `--tt-border` | `#8c959f` | `#6b7585` | Control borders (3:1) |
| `--tt-line` | `#1f23281a` | `#ffffff1a` | Decorative dividers |
| `--tt-accent` / `--tt-accent-text` | `#2f5fd0` / `#fff` | `#7aa5ff` / `#0f1115` | Primary action, selection, focus |
| `--tt-danger`, `--tt-danger-soft` | `#c4312b`, `#fdecea` | `#ff7a72`, `#3a1a19` | Urgent priority, errors |
| `--tt-warning-soft` | `#fff1dc` | `#3a2710` | High priority, warnings |
| `--tt-success` | `#2e8540` | `#5cc36f` | Done status |
| `--tt-radius-sm` / `--tt-radius` / `--tt-radius-lg` | 8 / 12 / 16 px | | Buttons / cards, fields / panels |
| `--tt-font`, `--tt-font-mono` | system fonts | | Text and code |

Priorities and statuses never rely on color alone: badges carry an icon and a word, and status
dots follow the status role (initial outlined, work filled, done green). The full reference, with
every component in both themes, is the **Design system** page of the panel itself
(`/design-system` under the mount path). It is meant for whoever develops the panel's look, so
it is off by default: turn it on with `c.web_design_system = true` and it gets a link in the
footer (the dummy app in `spec/dummy` has it on).

### Seeing it locally

The dummy app in `spec/dummy` mounts the interface at `/chamados` with ~15 sample tickets:

```bash
docker compose run --rm -p 3000:3000 devcontainer bin/dummy
# open http://localhost:3000/chamados
```

Data lives in `spec/dummy/db/development.sqlite3`; delete it to start over.

## Versioning

[SemVer](https://semver.org). Point your apps at a tag; an app only gets changes when you
bump its tag. To release:

1. Bump `lib/trailticket/version.rb` and add an entry to `CHANGELOG.md`
2. Commit, then `git tag -a v0.3.0 -m "v0.3.0" && git push --follow-tags`
   (annotated tag: `--follow-tags` does not push lightweight ones)
3. In each app: update the tag, `bundle update trailticket`, then
   `bin/rails trailticket:install:migrations && bin/rails db:migrate` if there are new migrations
   (0.3.0 adds `trailticket_events`, for the ticket history; 0.4.0 adds `archived_at`;
   0.5.0 makes `priority` nullable and adds `suggested_priority`; 0.7.0 adds `category`,
   `urgency`, `impact`, `triaged_at` and `triaged_by` to tickets and `closing` to messages;
   0.8.0 adds `due_at`; 0.9.0 adds `adjusted_minutes`;
   0.10.0 adds `rating`, `rating_comment` and `rated_at` to messages).
   **Don't skip `install:migrations`**: updating the gem does not copy its migrations, so the app
   does not even see them as pending — and the board, the list and ticket updates fail until
   they run. Commit the copied migrations with the tag bump.

## Development

Everything runs in Docker; nothing needs to be installed on the host.

```bash
docker compose up -d                 # builds the image and installs gems
docker compose exec devcontainer bash
rspec                                # or: bundle exec rspec
rubocop                              # or: bundle exec rubocop
```

You can also use VS Code/Cursor: "Dev Containers: Reopen in Container".

Specs run against a dummy app in `spec/dummy`. To browse the web interface with sample data,
see [Seeing it locally](#seeing-it-locally).

## License

MIT.
