# Temporary phone access

Design for [#258](https://github.com/HenriqueMorato/caramelo/issues/258).
The first release will support viewing a portfolio from a phone.

Keep the desktop on loopback. A clean install needs neither Tailscale nor a
phone certificate. Run a separate phone process only in production with
single-owner password authentication. Refuse activation if the owner has no
password, the desktop is exposed beyond loopback or a check is inconclusive.

The [optional Docker node](phone-node.md) can enroll one device and keep its
identity between visits. Enrollment alone does not share the portfolio.

## Who can reach the phone process?

Ship [Funnel](https://tailscale.com/docs/features/tailscale-funnel) first.
Anyone on the internet with the address can reach the sign-in page, including
a phone on cellular without a VPN. Add
[Serve](https://tailscale.com/docs/features/tailscale-serve) after validating
Funnel. Serve requires an authorized device on the owner's tailnet. Both
require the same application checks. Stop and verify removal of the old route
before switching. Never fall back to public access.

The owner approves each visit on the computer. A host process checks that
grant and routes traffic only to the isolated listener. Rails gets no Docker
socket, host command access or Tailscale keys. Show the link only after the
host confirms both the listener and the intended audience.

Use the dedicated node's verified HTTPS name as the sole origin and its
exact hostname as the WebAuthn relying party ID. Pick a non-identifying name
because [certificate logs](https://tailscale.com/docs/how-to/set-up-https-certificates)
are public. Trust only the configured proxy hop. Reject unexpected hosts,
ports and schemes, discard client forwarding and identity headers, check
Origin on writes and WebSocket upgrades, and require CSRF protection on writes.

## What can each visitor do?

Desktop means the current local policy. New host controls require a signed-in
local owner. Enrolling means a browser that claimed an invitation. Signed in
means a verified phone session for this visit. Routes under `/phone` are proposed.

| Surface | Desktop | Anonymous phone | Enrolling phone | Signed-in phone |
| --- | --- | --- | --- | --- |
| Required fingerprinted `/assets/` files | Local assets | Entry assets | Pairing assets | View assets |
| `GET /phone` | No | Entry | Resume pairing | Open portfolio |
| `POST /phone/sign-in/{options,verify}` | No | Yes | Cancel pairing first | No |
| `POST /phone/pair` | No | Redeem once | No | No |
| `GET /phone/pair`, `POST /phone/passkeys/{options,verify}` | No | No | Own status, registration after approval | No |
| `POST /phone/activity`, `DELETE /phone/session` | No | No | No | Own visit |
| `GET /`, `/positions`, `/transactions`, `/performance`, `/performance/methodology` | Yes | No | No | View only |
| `PATCH /money_visibility` and its Turbo refresh | Yes | No | No | Own session |
| `/cable` and Turbo subscriptions | Local policy | No | No | Authorized position prices only |
| `/session`, `/passwords`, `/settings`, access controls, `/backups`, `/trade_export` | Local only | No | No | No |
| `/goals`, `/trades`, `/instruments`, `/institutions`, `/asset_types` | Local only | No | No | No |
| `/corporate_actions`, `/quantity-actions`, `/corporate-action-imports`, `/market-data`, `/current_market_price_refresh` | Local only | No | No | No |

Keep first password setup in the host terminal. Local-only paths include
nested routes. **Deny all other remote requests**, including `/up`, Rails
engines, alternate formats and unlisted verbs. Check the effective method,
route and format before callbacks, including for Turbo Frames and streams.
Omit desktop controls. Phone views must skip `schedule_daily_backup` and the
dashboard's `InvestmentGoals::Evaluator`, which can mark a goal as achieved.

Resolve data through `User.owner`. Neither HTTP nor Cable may fall back to
desktop public mode. Rotate an isolated Secure, HttpOnly, SameSite host-only
cookie on sign-in. Reject desktop cookies on the phone and vice versa.
Check the session, passkey and visit for protected requests, connections
and subscriptions. A signed stream name alone is insufficient.
Restrict `current_market_price` to instruments in the owner's positions.
Exclude refresh status, health and import streams. Disconnect on invalidation.

## Pair once, sign in again

1. Reauthenticate on the computer and choose **Link phone**. The local QR
   carries a two-minute invitation in the [URL fragment](https://developer.mozilla.org/en-US/docs/Web/URI/Reference/Fragment).
   Clear the fragment immediately after scanning. Both scanning and manual
   entry use a POST to bind the invitation to exactly one browser.
   Limit attempts and keep enrollment data out of logs and caches.
2. Compare the two screens and approve on the computer. A copied QR can
   claim the invitation first, but cannot approve itself. On mismatch,
   cancel and issue a fresh invitation.
3. [Register a passkey](https://developers.google.com/identity/passkeys/developer-guides/server-registration)
   after approval, then [sign in](https://developers.google.com/identity/passkeys/developer-guides/server-authentication).
   For each operation the server checks a fresh single-use challenge, origin,
   relying party and user verification. On later visits, open the saved
   address and use the passkey without another QR.

## When access ends

Start a ten-minute idle timer at activation. Only foreground interaction
from an authenticated phone before expiry resets it. At 9:59 an interaction
moves expiry to 19:59. Polls, refreshes, streams, failed sign-ins and desktop
use never count. Enforce expiry on the host even if the browser disappears.

| Event | Required outcome |
| --- | --- |
| Deadline or manual stop | Reject requests and late renewals, cancel pending approvals, end sessions and streams, close the listener and withdraw the route. Keep passkeys for the next explicit start. |
| Lost phone | An unlocked active session can reveal portfolio data. Revoke the passkey locally to end its sessions and reject future use of synced copies. Stop the visit. Pair again from the desktop. |
| Hostname changes | Stop access. Verify the new host locally and pair again. Never silently broaden the relying party. |
| Crash, stale grant, sleep past expiry or restart | Fail closed. Treat unverified removal as unknown, block new starts and verify cleanup from the host. Never publish on boot. |

To roll back, stop sharing, verify the owned route is absent and disable the
optional profile. Leave desktop access, jobs and portfolio storage intact.

## Reuse and verification

Adapt `PhoneAccess::Window`, server shutdown and boundary tests from
[#253](https://github.com/HenriqueMorato/caramelo/issues/253). Reuse
`PhoneAccess::Sharing` grants, short-lived status and foreground activity
checks from [#254](https://github.com/HenriqueMorato/caramelo/issues/254).
Leave the LAN relay, private CA and password-plus-code flow in the Wi-Fi
prototype for [#207](https://github.com/HenriqueMorato/caramelo/issues/207)
and [#252](https://github.com/HenriqueMorato/caramelo/issues/252).

Compare the table with `bin/rails routes` when adding routes. Test each
phone state against direct requests to `/settings`, `/trade_export` and
`POST /backups/creation`, a forged Turbo request and a replayed Cable
subscription. Verify first pairing, a new visit days later on cellular and
each shutdown case above with disposable data.
