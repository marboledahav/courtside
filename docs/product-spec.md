# Product State One-Pager — Tennis Marketplace MVP

## Product purpose

Build the fastest way for tennis players to find, schedule, and book local tennis sessions.

The platform supports three core use cases:

1. **Free Hit** — two players connect for unpaid practice or match play.
2. **Paid Hit** — a player books a stronger or specialized hitting partner.
3. **Lesson** — a local coach offers and manages private instruction.

The product opens to a live local map. The map displays active availability, not every registered user. A person appears only when they have posted something others can request or book.

The core product loop is:

> Post availability → appear on the map → receive a request → confirm a session → complete the session → reconnect or rebook.

## User model

Every person has one account and one profile. There are no separate "player" and "coach" account types.

A profile may:

* Look for free hits
* Offer free hits
* Offer paid hits
* Offer lessons
* Use several of these capabilities simultaneously

A profile includes:

* Name and photo
* Tennis level
* Home region and travel radius
* Playing background
* Services offered
* Pricing, when applicable
* Preferred courts
* Connections and completed-session history

Exact home and live locations are never publicly displayed.

## Core product objects

### 1. Listing

A listing represents a temporary window in which someone is available to play or teach. Listings appear on the Explore map while active.

**Listing types:** `freeHit`, `paidHit`, `lesson`

**Location modes:**

* Fixed court — the session must occur at one selected court.
* Court options — the owner selects multiple acceptable courts.
* Flexible area — no court is selected yet; the owner specifies a general area and travel radius.

"Flexible area" is used internally instead of "open" so it is not confused with an active or open listing.

**Required listing information:** owner, listing type, date, availability start and end time, session duration, location mode, court or approximate area, desired player level, price (when applicable), optional description.

**Listing states:** Draft, Active, Booked, Closed, Expired. Only `active` listings appear on the map.

For the first version, one listing creates one confirmed session. Recurring availability and multiple bookings within one coach availability window can be added later.

### 2. Request

A request represents one user responding to another user's listing.

Includes: requester, listing, proposed start time, proposed court (when the listing has several options or a flexible location), optional message, created date.

**Request states:** Pending, Accepted, Declined, Withdrawn, Expired.

The listing owner can accept, decline, or suggest another time or court. A revised proposal remains pending until accepted or declined. When one request is accepted, the listing becomes booked and all other pending requests automatically expire.

### 3. Session

A session represents a confirmed hit or lesson, created only after a listing owner accepts a request.

Includes: listing, participants, session type, exact date and time, confirmed court, duration, price, payment state, session state.

**Session states:** Confirmed, Completed, Cancelled, No-show. Today/Upcoming/Past are interface groupings derived from time, not database states.

**Payment states:** Not required, Pending, Authorized, Paid, Refunded, Failed. Payments are not active in the first free-hit TestFlight release, but the model supports them from the beginning.

### 4. Court

A stable location that listings and sessions reference.

Includes: name, address, coordinates, public/private/restricted access, indoor/outdoor, surface, number of courts, verification status.

In Courts view, map markers represent courts rather than people; each may show its number of active listings. Selecting a court opens a bottom sheet with court info, available hits and lessons, directions, and "Post availability here."

### 5. Connection

Someone the user has actually played with, taught, or booked — created after a completed session, not through a follower system.

Includes: other person, relationship type, last session date, number of completed sessions, rebook action, message action. Primary action: **Hit again** — creates a new request or prefilled listing from previous session information.

## Primary application structure

* **Explore** — default screen. Local map, `Available`/`Courts` toggle, active listing annotations, court annotations, search-this-area, expandable native bottom dashboard, detail sheets. The map displays listings, not live user locations.
* **My Hits** — pending requests, Today, Upcoming, Past.
* **Connections** — people previously played with; message, view, or rebook.
* **Create** — Free Hit / Paid Hit / Lesson → availability window → fixed court / court options / flexible area → level and preferences → price when applicable → publish. Under 30 seconds.
* **Profile** — personal info, level, travel radius, availability, services, pricing, preferred courts, provider settings, earnings/payout settings later.

## Core product rules

* Users appear on the map only when they have an active listing.
* Listings automatically expire when their availability window ends.
* A user cannot request their own listing.
* A user cannot accept sessions that overlap with another confirmed session.
* Exact time and court must be agreed upon before a session is confirmed.
* Flexible-area listings show an approximate service area, never a home address.
* Paid hits and lessons require provider approval before public launch.
* Free hits do not require payment information.
* Player and provider functionality lives under one profile.
* The first release supports tennis only.
* No social feed, followers, club software, recurring packages, or multi-sport onboarding in the MVP.

## MVP success condition

Two users can complete this loop without manual intervention:

> Sign up → post availability → discover listing → send request → accept request → see confirmed session in My Hits → complete session → appear in Connections → schedule another hit.

**Primary metric:** completed sessions per active user per month.

**Immediate UX goal:** post availability in under 30 seconds; reach a confirmed session with as little unstructured messaging as possible.
