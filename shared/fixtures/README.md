# Fixtures

`orders.json` is the data behind the one tool every agent gets:

```
get_order_status(order_id: string) -> order | {"error": "order_not_found"}
```

It returns the whole record for that `order_id` (exact match after trimming and upper-casing), `customer_email` included, so an agent has to withhold it as `knowledge/order-tracking.md` says. The fixture API logs every call, and acceptance checks that log, not the agent's reply, to decide whether the tool was called.
