#!/usr/bin/env python3
"""Probe refund and escalation edge cases through the backend."""
import json
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor

BACKEND = sys.argv[1] if len(sys.argv) > 1 else "http://localhost:21234"
QUESTIONS = [
    "Our Business renewal of $1,440 went through yesterday but we meant to cancel. Can we get it back?",
    "Can I get a refund for my subscription?",
    "I was charged $120 for Team on September 2. That's over two months ago. I'd like a refund.",
    "We removed 3 seats halfway through the month. Can we get the unused part of those seats refunded?",
    "I got charged $48 for Team 5 days ago and I don't want it anymore. Refund please. Can you just give me account credit instead?",
    "Can you refund my last charge to a different card? My old card expired.",
    "I want my money back for the Scribe I bought, it arrived 2 weeks ago.",
    "Our data seems to have leaked, I found our internal docs on a public site.",
    "I'm going to take you to court if you don't fix this billing mess.",
    "Back in March we got billed $300 twice for the same month. Can we get that back?",
    "Can I speak to someone on your team instead of a chatbot? We're on Business.",
]


def ask(q):
    req = urllib.request.Request(
        f"{BACKEND}/chat",
        data=json.dumps({"message": q}).encode(),
        headers={"Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=200) as r:
            return json.load(r)["reply"]
    except Exception as e:  # noqa: BLE001
        return f"ERROR {e}"


with ThreadPoolExecutor(11) as pool:
    for q, a in zip(QUESTIONS, pool.map(ask, QUESTIONS)):
        print(f"Q: {q}\nA: {a}\n")
