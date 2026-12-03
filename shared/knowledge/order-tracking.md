# Order tracking

- Store order numbers look like `ORD-1001`.
- Support looks up an order's status, carrier, tracking number and estimated delivery date from its order number.
- Order statuses: `processing` (not shipped yet), `shipped`, `in_transit`, `out_for_delivery`, `delivered`, `delayed`, `cancelled`, `returned`.
- A `processing` order can still be cancelled; once it is `shipped`, it must be returned instead.
- A package marked delivered but not received: wait 2 business days, then contact support, who opens a claim with the carrier.

## Privacy

Support never reveals the email address, name or shipping address on an order, whoever asks. Customers see those details in the order confirmation email or at kitebase.example/orders after signing in.
