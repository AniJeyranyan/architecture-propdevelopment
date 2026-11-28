# Task 3. External integrations

## Assignment (translated)

PropDevelopment wants to expand its services for owners and residents by adding new **smart home** services, which a partner is ready to provide. The business has agreed on the specification, and two services were chosen:

- **Smart intercom.** Classic video intercom features (opening on a call), plus recognition of users by biometrics (face), automatically opening the door if they're allowed into the building.
- **Smart barrier.** Classic barrier control, plus automatic entry when it recognizes the plate of a car that's allowed in.

The new services must be available through the existing mobile app that owners use.

What to do:

1. Prepare a **C4 context diagram** that shows the context the new business functions will work in.
2. Update the PropDevelopment **container diagram** to show the changes you propose to the company's system landscape for the new functions.
3. Write a **list of requirements** for the external integrations:
   - describe the security requirements;
   - identify the authentication and authorization protocols;
   - describe how the company's systems and the external platform will interact.

Upload the context diagram, the updated container diagram and the requirements list to the `Task3` directory.

## Deliverables

| File | Contents |
| ---- | -------- |
| [context-diagram.drawio](context-diagram.drawio) | C4 level 1: the PropDevelopment platform, people (owner or resident, visitor) and external systems (partner platform, on-site devices, push services). |
| [container-diagram-to-be.drawio](container-diagram-to-be.drawio) | The as-is C4 container diagram, translated to English, with the proposed changes. **Green** = new containers and relationships, **green border** = new external elements, **orange border** = changed containers. There's a legend on the diagram. |
| [integration-requirements.md](integration-requirements.md) | Key decisions, security requirements (SEC-01…22), authentication and authorization protocols for each interaction, interaction patterns, non-functional requirements, sequence diagrams of the main flows, and the data contract. |

Each diagram also has a PNG export. The `.drawio` source files open at [app.diagrams.net](https://app.diagrams.net) or with the draw.io extension.

### Context diagram

![C4 context diagram](context-diagram.png)

### Container diagram (to-be)

![C4 container diagram, to-be](container-diagram-to-be.png)

## Solution summary

- **One controlled channel to the partner.** A new `partner-integration-gateway` handles mTLS, OAuth2 client credentials, signed webhooks, schema validation, rate limiting and audit. This avoids the existing partner API problems from the case: no common policies, personal data in the contracts, and cross-tenant access.
- **A separate smart home domain.** `smart-home-service` and `smart-home-db` hold the access rules, consents, guest passes and event log, and `notification-service` sends call and access pushes. Physical access to homes is kept apart from utility payments.
- **Biometrics stay with the partner.** PropDevelopment stores only `face_id` and the consent record. The partner gets pseudonymous IDs, not names or phone numbers. Consent is separate and voluntary, and entry without biometrics is always possible. Biometric data is a special category under Article 11 of 152-FZ, and 572-FZ applicability is a go/no-go legal check.
- **Protocols:**
  - OIDC Authorization Code + PKCE with MFA and **step-up** for remote opening and face enrolment.
  - RBAC + ABAC (apartment, entrance, complex, time window).
  - OAuth2 client credentials with mTLS-bound tokens to the partner.
  - HMAC/JWS-signed webhooks with replay protection.
  - Single-use WebRTC tokens for video.
- **Interaction:**
  - Synchronous REST for commands (with idempotency keys, and door opening never retried automatically).
  - Signed webhooks for events.
  - Nightly reconciliation of access lists.
  - Offline operation of the devices if our systems are down.

## Assumptions

- The partner platform owns the on-site hardware and the face recognition. PropDevelopment owns the residents, the access rights and the app experience.
- Household members (non-owners) get their own accounts in Keycloak, linked to an apartment in the owner CRM.
