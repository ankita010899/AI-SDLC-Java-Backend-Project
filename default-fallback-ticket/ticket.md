# ORD-001: Create Order

> **Default fallback ticket.** The workflow uses this file when a manual run has no ticket key and nothing is pending in `inputs/tickets/`, or when a manual run names `ORD-001`. The coordinator reads it exactly like a queued ticket. Scheduled runs never use it.

**Feature ID:** ORD-001

## User story
As a customer I want to place an order so that it is persisted and downstream systems are notified.

## Functional requirements
1. `POST /api/v1/orders` accepts `customerId` (UUID) and a non-empty list of line items (`sku`, `quantity` > 0).
2. The order is stored with status `NEW` and a server-generated UUID id.
3. An `OrderCreated` event is published to Kafka after the order is committed.
4. Requests carrying the same `Idempotency-Key` with the same payload return the original `201` response and do not create a second order.
5. The same `Idempotency-Key` with a different payload returns `409 Conflict`.
6. `GET /api/v1/orders/{id}` returns the order, or `404` if it does not exist.

## API expectations
- `201 Created` on success with the order in the body.
- `400` on validation failure, RFC 7807 `ProblemDetail` body.

## Events
- Topic `order.order.created.v1`, partition key = order id, dead-letter topic `order.order.created.v1.dlq`.

## Non-functional requirements
- List endpoints, if any, must be paginated with a maximum page size of 100.

## Out of scope
- Payment processing, inventory reservation, order cancellation.
