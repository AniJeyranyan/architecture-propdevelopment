# Requirements for the smart home partner integration

Scope: the **smart intercom** (video calls, opening on a call, face recognition) and the **smart barrier** (manual control, car plate recognition). Both are provided by an external partner and are available through the existing owner mobile app.

Diagrams: [context-diagram.drawio](context-diagram.drawio) and [container-diagram-to-be.drawio](container-diagram-to-be.drawio).

## 1. Key decisions behind the requirements

| # | Decision | Why |
| - | -------- | --- |
| D1 | All server-to-server traffic with the partner goes through one new container, `partner-integration-gateway`. No product talks to the partner directly. | Fixes the main partner API problem from the case for this new integration: there's one place for authentication, data filtering, rate limiting and logging, instead of a separate arrangement per team. |
| D2 | The business logic lives in a new `smart-home-service` with its own DB. `tenant-core-app` is not extended. | Physical access to homes has a different risk level and different data (biometrics) from utility payments. Keeping it separate limits the blast radius and the access to biometric-related data. |
| D3 | **Face images and templates are stored only by the partner.** PropDevelopment keeps only the partner's `face_id`, the consent record and the access rules. The enrolment photo passes through our back end without being saved. | Biometric data is a special category under 152-FZ (Article 11). Keeping it in one certified place reduces the leak surface, and nothing biometric can reach the DWH. |
| D4 | The partner gets **pseudonymous IDs**, not names or phone numbers: `resident_id`, `apartment_id`, `entrance_id`, plates and schedules. | Data minimization (152-FZ Article 5). It also directly fixes the case's problem of partner contracts that openly expose personal data. |
| D5 | Video and audio go **directly** from the partner's media server to the app over WebRTC. Our back end only issues a short-lived token for each call. | Streaming media through our servers adds latency and load, and gives us video we don't need to process or store. |
| D6 | Commands are synchronous REST calls, events come back as signed webhooks, and a nightly reconciliation job compares the full access lists on both sides. | Commands (open the door) need an immediate answer. Events must not be lost. Reconciliation catches any drift, which is the same kind of problem as the wrong-client-data issue in the case. |
| D7 | Owners and household members can always use the intercom and barrier **without biometrics**: by a call, from the app, or with a key or code. | Biometrics must be voluntary, so refusing it can't block access to the home. |

## 2. Security requirements

### 2.1 Legal and contractual

| ID | Requirement |
| -- | ----------- |
| SEC-01 | PropDevelopment is the **personal data operator**, and the partner processes data **on its instructions**. A data-processing agreement under Article 6(3) of 152-FZ lists the data, purposes, protection measures, the ban on using the data for the partner's own purposes, and deletion on termination. |
| SEC-02 | Face recognition is enabled only after a **separate written consent** to processing biometric data (Article 11 of 152-FZ), given in the app and signed with a simple electronic signature (a confirmation code). The consent can be withdrawn in the app at any time. |
| SEC-03 | A **go/no-go legal review** before launch must confirm whether face identification for building access falls under 572-FZ, that is, whether the partner has to be an accredited biometric system or use the Unified Biometric System (EBS). |
| SEC-04 | All personal data, including face templates, video recordings, plates and event logs, is first recorded and stored on servers in **Russia** (Article 18(5) of 152-FZ). This applies to the partner's systems and to any cloud they use. |
| SEC-05 | The **protection level** of the new personal data system is determined under Government Decree No. 1119. The matching measures from FSTEC Order No. 21 are implemented by PropDevelopment and, through the contract, by the partner. |
| SEC-06 | The partner must report any security incident affecting our data **within 4 hours**, so that PropDevelopment can meet its own 24h / 72h deadlines to notify Roskomnadzor. |
| SEC-07 | Before signing, the partner provides proof of its security level (penetration test report, certificates, or results of our security questionnaire). The partner allows an audit once a year. |

### 2.2 Data protection

| ID | Requirement |
| -- | ----------- |
| SEC-08 | **Data minimization:** the partner gets only the fields in the data contract (section 4.4). Full names, phone numbers, emails and passport data are never sent. |
| SEC-09 | **Tenant isolation:** every request and every event is tied to PropDevelopment's partner account and to a specific `complex_id`. The partner API must make it impossible to read or change another customer's or complex's data, and our gateway checks this on every response (OWASP API1, BOLA). |
| SEC-10 | **Encryption in transit:** TLS 1.2 or later (1.3 preferred) on every connection, mTLS between the gateway and the partner and between internal services, and DTLS-SRTP for media. Using GOST TLS for the partner channel is decided together with SEC-05. |
| SEC-11 | **Encryption at rest:** `smart-home-db` and its backups are encrypted. The partner encrypts face templates and video archives. Keys are kept in a KMS or HSM, not next to the data. |
| SEC-12 | **Retention:** access events are kept for up to 1 year and guest-pass data for 30 days after expiry. Biometric templates are destroyed within **30 days** of the consent being withdrawn or the residence ending (Article 21 of 152-FZ). The partner confirms each deletion. |
| SEC-13 | No raw CDC from `smart-home-db` goes to the DWH. Only aggregated, anonymized statistics (for example, entries per entrance per hour) may be exported. This avoids repeating the raw-CDC problem from Task 2. |
| SEC-14 | **Secrets** (partner client secrets, private keys, webhook keys) are kept in `secrets-vault`, never in code or configs. They are rotated at least every 90 days, and certificates are renewed before they expire. |

### 2.3 Access to physical premises

| ID | Requirement |
| -- | ----------- |
| SEC-15 | **Anti-spoofing:** face recognition must detect presentation attacks (photo, video, mask) through a liveness check. The partner provides a certified or tested false acceptance rate, and the threshold is agreed in the contract. |
| SEC-16 | **Automatic revocation:** when ownership ends or a household member is removed in the CRM, all access is revoked at the partner **within 5 minutes**, and face templates are deleted under SEC-12. |
| SEC-17 | Guest passes and guest plates have a validity window (up to 24 hours by default) and expire automatically. An owner can issue passes only for their own apartment's entrance and the gates of their own complex. |
| SEC-18 | **Safety:** fire alarms and emergency services must be able to open the doors and barriers regardless of the integration, and people must always be able to exit. If PropDevelopment's systems are down, the devices keep working from the last synced access list. |
| SEC-19 | **Rate limits and anomaly detection:** at most 10 remote opening commands per user per minute. Alerts fire on bulk opening, many failed recognitions on one device, or access-list changes outside normal patterns. |

### 2.4 Logging and monitoring

| ID | Requirement |
| -- | ----------- |
| SEC-20 | Every command, event, access-list change, consent change and admin action is logged with who, what, when, which object and the result. Logs are tamper-evident and sent to central logging or the SIEM recommended in Task 2. |
| SEC-21 | Logs contain IDs, not personal data: no images, and car plates are masked. |
| SEC-22 | The gateway and the partner API pass a security review and a penetration test before go-live and after every major contract change. The partner API contract (OpenAPI) is approved by the security specialist, and the integration cannot launch without that approval. |

## 3. Authentication and authorization protocols

| Interaction | Authentication | Authorization |
| ----------- | -------------- | ------------- |
| **Owner or resident → mobile app → our back end** | **OpenID Connect / OAuth 2.0 Authorization Code + PKCE** through `auth-service-1` (Keycloak). Access tokens (JWT) live 5 minutes, and refresh tokens rotate on every use. **MFA** (one-time code) on first sign-in from a new device. | **RBAC** roles: `owner`, `household_member`, `guest_manager`. Plus **ABAC** on `complex_id`, `building_id`, `entrance_id`, `apartment_id` and a time window, evaluated in `smart-home-service`. Example: a household member can open only their own entrance and gate. |
| **Sensitive actions:** remote door or barrier opening, face enrolment, adding a household member, issuing a guest pass | **Step-up authentication:** Keycloak requires recent authentication with device biometrics or a PIN (checked through the `acr` and `auth_time` claims, for example at most 5 minutes old). | The action is allowed only if the step-up claim is present and the ABAC check passes. |
| **Our back end → partner API** | **OAuth 2.0 Client Credentials** issued by the partner's authorization server, with **mTLS-bound tokens** (RFC 8705). A token is useless without our client certificate. | **Scopes** per operation (`access-list:write`, `device:open`, `face:enroll`, `face:delete`, `call:session`). The partner limits our client to our own sites, and the gateway adds `complex_id` to every request. |
| **Partner → our webhooks** | **mTLS** with a certificate pinned to the partner. Every webhook is **signed** (HMAC-SHA256 or JWS) and carries a timestamp and a unique `event_id`. Anything older than 5 minutes or repeated is rejected, which blocks replay. | The gateway accepts only the event types in the contract and only for `complex_id`s registered for this partner. |
| **Owner app → partner media server (video)** | A **short-lived token** (60 seconds or less, single use), requested by `smart-home-service` for one specific call and user. | The token is valid only for one call and one device stream. Video calls go over WebRTC with DTLS-SRTP. |
| **`smart-home-service` → `CRM` and other internal services** | **Client Credentials** from Keycloak, so each service has its own identity, and **mTLS** between services. | Each service gets only the scopes it needs. For example, `smart-home-service` can read ownership and household data but can't change the CRM. |
| **Gateway and services → `secrets-vault`** | Vault authentication with the service's platform identity (Kubernetes service account or AppRole). | Least-privilege Vault policy: each service reads only its own secrets. |
| **Partner platform ↔ devices** | The partner's responsibility, but required by contract: mutual certificate authentication, an encrypted channel, signed firmware and timely security updates. | Devices receive only the access lists for their own entrance or gate. |

## 4. How the systems interact

### 4.1 Integration patterns

| Pattern | Used for | Requirements |
| ------- | -------- | ------------ |
| **Synchronous REST** (our back end → partner) | Commands: open the door or barrier, start a call session, enrol or delete a face, update an access list | Versioned OpenAPI contract (`/v1/...`). An **idempotency key** on every command. A 2-second timeout, and up to 3 retries with exponential backoff for safe operations only. Opening a door is **never** retried automatically, because a late retry could open it when nobody is there. A circuit breaker at the gateway. |
| **Asynchronous webhooks** (partner → our back end) | Events: incoming call, door or barrier opened, recognition result, device offline | At-least-once delivery, with deduplication by `event_id`. The partner retries for up to 24 hours. Inside our system, events go from the gateway to `smart-home-service`, and then through Kafka to `notification-service`. |
| **Reconciliation** | Access lists (residents, faces, plates, passes) | Every night, plus on demand, the service compares a checksum of each complex's list with the partner's list and corrects any differences. Differences are logged and alerted on. |
| **Offline operation** | Devices when PropDevelopment's systems or the network are down | The devices keep working on the last synced list. Calls still reach the apartment, and opening by key or code still works. |

### 4.2 Non-functional requirements

| ID | Requirement |
| -- | ----------- |
| INT-01 | A remote opening command from the app to the device takes **1.5 seconds or less** at the 95th percentile. Push for an incoming call arrives within **3 seconds**. |
| INT-02 | The integration is available **99.9%** of the time. During outages the devices keep working offline (section 4.1). |
| INT-03 | Contract changes are backward compatible within a major version. Breaking changes require a new version and a 3-month parallel run. |
| INT-04 | The partner provides a test (sandbox) environment with **synthetic data only**. Real personal or biometric data is never used in development or testing, including the rented cloud environments mentioned in the case. |
| INT-05 | Every request and event carries a `correlation_id`, which ties the app call, the gateway, the service and the partner together for investigations. |

### 4.3 Main flows

**Biometric enrolment**

```mermaid
sequenceDiagram
    actor O as Owner / resident
    participant App as Owner app
    participant KC as auth-service-1 (Keycloak)
    participant S as smart-home-service
    participant GW as partner-integration-gateway
    participant P as Partner platform
    O->>App: Turn on "Enter by face"
    App->>KC: Step-up authentication (device biometrics / PIN)
    App->>S: Sign biometric consent (one-time code)
    S->>S: Save the consent record (text version, time, signature)
    O->>App: Take a selfie with a liveness check
    App->>S: Photo over TLS (not stored)
    S->>GW: POST /v1/faces {resident_id, entrance_ids}
    GW->>P: mTLS + OAuth2, photo + pseudonymous IDs
    P-->>GW: face_id
    GW-->>S: face_id
    S->>S: Save face_id, delete the photo from memory
    S-->>App: Done
```

**Intercom call and remote opening**

```mermaid
sequenceDiagram
    actor V as Visitor
    participant D as Intercom panel
    participant P as Partner platform
    participant GW as partner-integration-gateway
    participant S as smart-home-service
    participant N as notification-service
    participant App as Owner app
    V->>D: Calls apartment 42
    D->>P: Call request
    P->>GW: Webhook call.started {apartment_id, call_id} (signed)
    GW->>S: Verified event
    S->>N: Notify the residents of apartment 42 (Kafka)
    N->>App: Push (APNs / FCM / RuStore)
    App->>S: Accept call
    S->>GW: POST /v1/calls/{call_id}/session
    GW->>P: Request a short-lived media token
    P-->>GW: Token valid for 60 s, single use
    GW-->>S: Token
    S-->>App: Token + media server address
    App->>P: WebRTC video and audio (DTLS-SRTP)
    App->>S: Open the door (step-up checked, ABAC: own entrance)
    S->>GW: POST /v1/devices/{id}/open (idempotency key)
    GW->>P: Command
    P->>D: Open
    P->>GW: Webhook door.opened
    GW->>S: Event saved to the access log
```

**Entry by face or car plate.** The device recognizes a face or a plate and checks the partner's local access list. If access is allowed, it opens. The partner then sends a `door.opened` or `barrier.opened` webhook, and the event is logged in `smart-home-db`. If the owner turned this on, they get a push such as "guest car arrived". PropDevelopment isn't involved in the opening itself, so entry works even when our systems are down.

**Revocation.** When the CRM records that ownership ended or a household member was removed, `smart-home-service` removes the person from the access lists and asks the partner to delete their faces and plates, all within 5 minutes (SEC-16). It records the partner's deletion confirmation. If there's no confirmation within 24 hours, it raises an alert.

### 4.4 Data contract (what is sent to the partner)

| Data | Direction | Purpose | Note |
| ---- | --------- | ------- | ---- |
| `resident_id`, `apartment_id`, `entrance_id`, `gate_id`, `complex_id` | Ours → partner | Access lists | Pseudonymous IDs, with no names or contacts |
| Enrolment photo | App → ours → partner | Creating the face template | Biometric. Passed through without being stored, and only with consent (SEC-02) |
| `face_id` | Partner → ours | Linking a template to a resident, and deleting it | Not biometric data in itself |
| Car plates and their validity windows | Ours → partner | Barrier access | Personal data when linked to a resident. Masked in logs |
| Guest pass (time window, entrance or gate) | Ours → partner | Temporary access | Expires automatically |
| Events: `call_id`, `device_id`, type, time, result, `resident_id` or `face_id` | Partner → ours | Access log, notifications | No images, except an optional snapshot for the owner that expires within 24 hours |
| Video and audio of a call | Partner → app | Video call | Not routed through or stored by PropDevelopment |

## 5. Changes to the container diagram

**New containers** (green):

- `smart-home-service` (Kotlin, Spring Boot): access rules, consents, guest passes, remote opening, and the event log.
- `smart-home-db` (PostgreSQL, encrypted): rules, plates, passes, consents, partner IDs and events. Stores no biometric data.
- `partner-integration-gateway` (API gateway): mTLS, OAuth2, webhook signature checks, schema validation, rate limiting and audit. It can later be reused for the existing management company APIs.
- `notification-service` (Kotlin, Spring Boot): push notifications for calls and access events.
- `secrets-vault` (HashiCorp Vault): partner credentials, certificates and webhook keys.

**New external elements** (green border):

- Smart home partner platform.
- Intercom panels and barrier cameras.
- Push notification services.
- The **Visitor** person.

A firewall / WAF sits on the partner channel.

**Changed containers** (orange border):

- **Owner services app**: intercom and barrier screens, video calls, remote opening, household members, guest passes and the consent flow.
- **auth-service-1 (Keycloak)**: MFA and step-up, accounts for household members, and a "partners" realm for webhook clients.
- **CRM** (owner CRM): a household member registry, an API for apartment ownership, and ownership-change events that trigger revocation.

**Unchanged on purpose:**

- `tenant-core-app` (see D2).
- The DWH: no CDC from `smart-home-db` (see SEC-13).
