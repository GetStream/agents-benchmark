# Failed payments

When a renewal charge fails:

1. Kitebase retries the card 3 times: 1 day, 3 days and 7 days after the first failure. The owner and billing admins get an email each time.
2. If all retries fail, the workspace becomes read-only on day 8. Members can read and export pages but not edit them.
3. On day 22 (14 days after becoming read-only) the workspace moves to the Free plan.

Updating the payment method at any point retries the charge right away and restores full access when it succeeds. No data is deleted because of a failed payment.
